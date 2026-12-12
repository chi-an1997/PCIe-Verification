////////////////////////////////////////////////////////////////////////////////
// File Name: uvm/pcie_monitor.sv
// Description:
//   UVM monitor that passively observes both:
//     - Endpoint AXI4-Stream RX (vif.ep_rx_*, receiving RP -> EP packets)
//     - Root Port AXI4-Stream RX (vif.rp_rx_*, receiving EP -> RP packets)
//   Reconstructs complete pcie_tlp_item transactions and broadcasts them via
//   mon_ap to the scoreboard and coverage collector.
//
// ANNOTATED VERSION: every non-blank line carries a trailing // explanation.
////////////////////////////////////////////////////////////////////////////////

class pcie_monitor extends uvm_monitor;                        // Monitor = passive observer, never drives

    `uvm_component_utils(pcie_monitor)                         // Factory registration

    virtual pcie_if vif;                                       // Virtual interface used for read-only sampling
    uvm_analysis_port #(pcie_tlp_item) mon_ap;                 // Broadcast of reconstructed (observed) items

    function new(string name = "pcie_monitor", uvm_component parent = null); // Constructor
        super.new(name, parent);                               // Pass name/parent to uvm_monitor
        mon_ap = new("mon_ap", this);                          // Analysis port is created in the constructor
    endfunction                                                // End constructor

    virtual function void build_phase(uvm_phase phase);        // build_phase: fetch configuration
        super.build_phase(phase);                              // Chain to the parent implementation
        if (!uvm_config_db#(virtual pcie_if)::get(this, "", "vif", vif)) begin // Look up the interface handle
            `uvm_fatal("NOVIF", "Virtual interface pcie_if not found in uvm_config_db") // Without vif there is nothing to watch
        end                                                    // End error check
    endfunction                                                // End build_phase

    virtual task run_phase(uvm_phase phase);                   // run_phase: two parallel capture threads
        fork                                                   // Start both directions at the same time
            monitor_ep_rx();                                   // Thread 1: packets arriving at the Endpoint
            monitor_rp_rx();                                   // Thread 2: packets arriving at the Root Port
        join                                                   // Both threads run forever
    endtask                                                    // End run_phase

    // -------------------------------------------------------------------------
    // Monitor Endpoint RX Stream (TLPs arriving from Root Port)
    // -------------------------------------------------------------------------
    virtual task monitor_ep_rx();                              // Capture RP -> EP TLPs at the Endpoint RX port
        bit [31:0] dw[5];                                      // Reassembly buffer for the five TLP DWORDs
        int        beat = 0;                                   // Current 64-bit beat index within the TLP

        forever begin                                          // Sample on every user-clock edge
            @(posedge vif.ep_user_clk);                        // Synchronise to the Endpoint user clock
            if (vif.ep_user_rst) begin                         // Reset cancels any half-captured packet
                beat = 0;                                      // Restart beat counting
            end else if (vif.ep_rx_tvalid && vif.ep_rx_tready) begin // A beat is actually transferred
                case (beat)                                    // Store the DWORDs carried by this beat
                    0: begin                                   // Beat 0 carries DW0 and DW1
                        dw[0] = vif.ep_rx_tdata[31:0];         // Lower 32 bits -> DW0
                        dw[1] = vif.ep_rx_tdata[63:32];        // Upper 32 bits -> DW1
                        vif.ep_rx_dw0 <= dw[0];                // Mirror DW0 to the debug signal
                        vif.ep_rx_dw1 <= dw[1];                // Mirror DW1 to the debug signal
                    end                                        // End beat 0
                    1: begin                                   // Beat 1 carries DW2 and DW3
                        dw[2] = vif.ep_rx_tdata[31:0];         // Lower 32 bits -> DW2
                        dw[3] = vif.ep_rx_tdata[63:32];        // Upper 32 bits -> DW3
                        vif.ep_rx_dw2 <= dw[2];                // Mirror DW2 to the debug signal
                        vif.ep_rx_dw3 <= dw[3];                // Mirror DW3 to the debug signal
                    end                                        // End beat 1
                    2: begin                                   // Beat 2 carries DW4 only
                        dw[4] = vif.ep_rx_tdata[31:0];         // Lower 32 bits -> DW4
                        vif.ep_rx_dw4 <= dw[4];                // Mirror DW4 to the debug signal
                    end                                        // End beat 2
                    default: ;                                 // Longer packets are not expected
                endcase                                        // End beat demultiplexing

                if (vif.ep_rx_tlast) begin                     // End of packet: build the transaction
                    pcie_tlp_item item = pcie_tlp_item::type_id::create("ep_rx_item", this); // New item object
                    item.dir = DIR_RP_TO_EP;                   // Direction is implied by the port we watch
                    foreach (dw[i]) item.raw_dw[i] = dw[i];    // Copy all captured DWORDs into the item

                    if (dw[0][30:24] == 7'b10_00000) begin     // Fmt/Type decode: 0b010_00000 = 3DW+data Mem
                        item.tlp_type     = TLP_MEM_WR32;      // Classify as a Memory Write
                        item.len_dw       = 5'd5;              // 3 DW header + 2 DW payload
                        item.requester_id = dw[1][31:16];      // Requester ID comes from header DW1
                        item.tag          = dw[1][15:8];       // Tag comes from header DW1
                        item.addr         = {dw[2][31:2], 2'b00}; // 32-bit address from header DW2
                        item.data_dw0     = dw[3];             // Payload DWORD 0
                        item.data_dw1     = dw[4];             // Payload DWORD 1
                    end                                        // End MWr decode

                    vif.ep_rx_pkt_count  <= vif.ep_rx_pkt_count + 16'd1; // Count the received packet
                    vif.ep_received_data <= {dw[4], dw[3]};    // Mirror the payload for the waveform

                    `uvm_info("MON", $sformatf("[EP RX] Observed %s", item.convert2string()), UVM_MEDIUM) // Log it
                    mon_ap.write(item);                        // Publish the observed item to scb + coverage
                    beat = 0;                                  // Ready for the next packet
                end else begin                                 // Not the last beat
                    beat++;                                    // Advance to the next 64-bit beat
                end                                            // End of packet handling
            end                                                // End of "beat transferred" branch
        end                                                    // End forever loop
    endtask                                                    // End monitor_ep_rx

    // -------------------------------------------------------------------------
    // Monitor Root Port RX Stream (TLPs arriving from Endpoint)
    // -------------------------------------------------------------------------
    virtual task monitor_rp_rx();                              // Capture EP -> RP TLPs at the Root Port RX port
        bit [31:0] dw[5];                                      // Reassembly buffer for the five TLP DWORDs
        int        beat = 0;                                   // Current 64-bit beat index within the TLP

        forever begin                                          // Sample on every user-clock edge
            @(posedge vif.rp_user_clk);                        // Synchronise to the Root Port user clock
            if (vif.rp_user_rst) begin                         // Reset discards a partial packet
                beat = 0;                                      // Restart beat counting
            end else if (vif.rp_rx_tvalid && vif.rp_rx_tready) begin // A beat is actually transferred
                case (beat)                                    // Store the DWORDs carried by this beat
                    0: begin                                   // Beat 0 carries DW0 and DW1
                        dw[0] = vif.rp_rx_tdata[31:0];         // Lower 32 bits -> DW0
                        dw[1] = vif.rp_rx_tdata[63:32];        // Upper 32 bits -> DW1
                        vif.rp_rx_dw0 <= dw[0];                // Mirror DW0 to the debug signal
                        vif.rp_rx_dw1 <= dw[1];                // Mirror DW1 to the debug signal
                    end                                        // End beat 0
                    1: begin                                   // Beat 1 carries DW2 and DW3
                        dw[2] = vif.rp_rx_tdata[31:0];         // Lower 32 bits -> DW2
                        dw[3] = vif.rp_rx_tdata[63:32];        // Upper 32 bits -> DW3
                        vif.rp_rx_dw2 <= dw[2];                // Mirror DW2 to the debug signal
                        vif.rp_rx_dw3 <= dw[3];                // Mirror DW3 to the debug signal
                    end                                        // End beat 1
                    2: begin                                   // Beat 2 carries DW4 only
                        dw[4] = vif.rp_rx_tdata[31:0];         // Lower 32 bits -> DW4
                        vif.rp_rx_dw4 <= dw[4];                // Mirror DW4 to the debug signal
                    end                                        // End beat 2
                    default: ;                                 // Longer packets are not expected
                endcase                                        // End beat demultiplexing

                if (vif.rp_rx_tlast) begin                     // End of packet: build the transaction
                    pcie_tlp_item item = pcie_tlp_item::type_id::create("rp_rx_item", this); // New item object
                    item.dir          = DIR_EP_TO_RP;          // Direction is implied by the watched port
                    foreach (dw[i]) item.raw_dw[i] = dw[i];    // Copy every captured DWORD
                    item.completer_id = dw[1][31:16];          // Completer ID comes from header DW1
                    item.cpl_status   = dw[1][15:13];          // Completion status bits [15:13]
                    item.requester_id = dw[2][31:16];          // Requester ID comes from header DW2
                    item.tag          = dw[2][15:8];           // Tag comes from header DW2
                    item.addr         = {25'h0, dw[2][6:0]};   // Lower 7 address bits (completion only)

                    if (dw[0][30:24] == 7'b10_01010) begin     // Fmt/Type decode: 0b010_01010 = 3DW+data Cpl
                        item.tlp_type = TLP_CPLD;              // Completion with data
                        item.len_dw   = (beat == 2) ? 5'd5 : 5'd4; // 5 DW if a payload DW4 arrived, else 4 DW
                        item.data_dw0 = dw[3];                 // Returned data DWORD 0
                        item.data_dw1 = (beat == 2) ? dw[4] : 32'h0; // Returned data DWORD 1 (or zero)
                        if (beat == 2)                         // Only when a second payload DWORD exists ...
                            vif.rp_received_data <= {dw[4], dw[3]}; // ... mirror the 64-bit payload
                    end else begin                             // Otherwise it is a data-less completion
                        item.tlp_type = TLP_CPL;               // Completion without data (config read reply)
                        item.len_dw   = 5'd3;                  // Header only
                        item.data_dw0 = 32'h0;                 // No payload
                        item.data_dw1 = 32'h0;                 // No payload
                    end                                        // End completion classification

                    vif.rp_rx_pkt_count <= vif.rp_rx_pkt_count + 16'd1; // Count the received packet

                    `uvm_info("MON", $sformatf("[RP RX] Observed %s", item.convert2string()), UVM_MEDIUM) // Log it
                    mon_ap.write(item);                        // Publish the observed item to scb + coverage
                    beat = 0;                                  // Ready for the next packet
                end else begin                                 // Not the last beat
                    beat++;                                    // Advance to the next 64-bit beat
                end                                            // End of packet handling
            end                                                // End of "beat transferred" branch
        end                                                    // End forever loop
    endtask                                                    // End monitor_rp_rx

endclass : pcie_monitor                                        // End of the monitor
