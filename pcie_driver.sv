////////////////////////////////////////////////////////////////////////////////
// File Name: uvm/pcie_driver.sv
// Description:
//   UVM driver that accepts pcie_tlp_item transactions from the sequencer,
//   drives them onto either the Root Port TX AXI4-Stream (DIR_RP_TO_EP) or
//   Endpoint TX AXI4-Stream (DIR_EP_TO_RP), and broadcasts driven items via
//   drv_ap for scoreboard & coverage checking.
//
// ANNOTATED VERSION: every non-blank line carries a trailing // explanation.
////////////////////////////////////////////////////////////////////////////////

class pcie_driver extends uvm_driver #(pcie_tlp_item);         // Driver specialised to our TLP item

    `uvm_component_utils(pcie_driver)                          // Factory registration

    virtual pcie_if vif;                                       // Virtual interface handle into the DUT pins
    uvm_analysis_port #(pcie_tlp_item) drv_ap;                 // Broadcast of items as they are driven (expected)

    localparam logic [5:0] LTSSM_L0 = 6'h16;                   // LTSSM encoding of the L0 (link up) state
    int unsigned mwr_idx = 0;                                  // Running index of Memory Writes (debug only)

    function new(string name = "pcie_driver", uvm_component parent = null); // Constructor
        super.new(name, parent);                               // Pass name/parent to uvm_driver
        drv_ap = new("drv_ap", this);                          // Analysis port must be created in the constructor
    endfunction                                                // End constructor

    virtual function void build_phase(uvm_phase phase);        // build_phase: fetch configuration
        super.build_phase(phase);                              // Chain to the parent implementation
        if (!uvm_config_db#(virtual pcie_if)::get(this, "", "vif", vif)) begin // Look up the interface handle
            `uvm_fatal("NOVIF", "Virtual interface pcie_if not found in uvm_config_db") // No vif = cannot run
        end                                                    // End error check
    endfunction                                                // End build_phase

    virtual task run_phase(uvm_phase phase);                   // run_phase: the infinite stimulus loop
        pcie_tlp_item req_item;                                // Item handed over by the sequencer
        pcie_tlp_item cloned_item;                             // Deep copy broadcast to the scoreboard

        reset_and_train_link();                                // Reset the DUT and wait for both LTSSMs to reach L0

        forever begin                                          // Serve transactions until the phase ends
            seq_item_port.get_next_item(req_item);             // Blocking: wait for the next item from the sequencer

            $cast(cloned_item, req_item.clone());              // Snapshot the item BEFORE it is driven/mutated
            drv_ap.write(cloned_item);                         // Publish the expectation to scb + coverage

            drive_item(req_item);                              // Put the TLP on the wire

            seq_item_port.item_done();                         // Tell the sequencer this item is finished
        end                                                    // End forever loop
    endtask                                                    // End run_phase

    // -------------------------------------------------------------------------
    // Reset & Wait for Both PCIe IPs to Reach L0
    // -------------------------------------------------------------------------
    virtual task reset_and_train_link();                       // Power-on sequence shared by all tests
        int unsigned wait_cycles = 0;                          // Watchdog counter, in sys_clk cycles

        `uvm_info("DRV", "Applying system reset (sys_rst_n = 0)...", UVM_LOW) // Log marker
        vif.sys_rst_n    <= 1'b0;                              // Assert active-low reset
        vif.rp_tx_tvalid <= 1'b0;                              // Make sure no stray TLP is driven during reset
        vif.ep_tx_tvalid <= 1'b0;                              // Same for the Endpoint side
        repeat (50) @(posedge vif.sys_clk);                    // Hold reset for 50 reference-clock cycles

        vif.sys_rst_n <= 1'b1;                                 // Release reset
        `uvm_info("DRV", "sys_rst_n released. Waiting for PCIe link training to L0...", UVM_LOW) // Log marker

        while ((!(vif.rp_link_up && vif.ep_link_up &&          // Wait until BOTH sides report link up ...
                  (vif.rp_ltssm_state == LTSSM_L0) && (vif.ep_ltssm_state == LTSSM_L0) && // ... are in L0 ...
                  !vif.rp_user_rst && !vif.ep_user_rst &&      // ... are out of user reset ...
                  vif.rp_app_rdy && vif.ep_app_rdy)) &&        // ... and are ready for user TLPs
               (wait_cycles < 25000)) begin                    // ... or until the watchdog expires
            @(posedge vif.sys_clk);                            // Wait one reference-clock cycle
            wait_cycles++;                                     // Advance the watchdog counter
        end                                                    // End of the wait loop

        if (!(vif.rp_link_up && vif.ep_link_up)) begin         // Link training must have completed
            `uvm_fatal("DRV", "Timeout waiting for PCIe link training!") // Otherwise the test cannot proceed
        end                                                    // End fatal check

        `uvm_info("DRV", $sformatf("PCIe Link Up! RP LTSSM=0x%02h, EP LTSSM=0x%02h (after %0d sys_clk cycles)", // Report how long training took
                  vif.rp_ltssm_state, vif.ep_ltssm_state, wait_cycles), UVM_LOW) // Report how long training took
        repeat (20) @(posedge vif.rp_user_clk);                // Let the user clock domain settle before traffic
    endtask                                                    // End reset_and_train_link

    // -------------------------------------------------------------------------
    // Drive a Single Transaction
    // -------------------------------------------------------------------------
    virtual task drive_item(pcie_tlp_item item);               // Convert one item into AXI4-Stream beats
        bit [15:0] rp_id = {vif.rp_bus_number, vif.rp_device_number, vif.rp_function_number}; // Compose RP Requester ID
        bit [15:0] ep_id = {vif.ep_bus_number, vif.ep_device_number, vif.ep_function_number}; // Compose EP Completer ID

        item.pack_tlp(rp_id, ep_id);                           // Fill raw_dw[0..4] from the item fields

        if (item.dir == DIR_RP_TO_EP) begin                    // ---- Transmit from the Root Port ----
            if (item.tlp_type == TLP_MEM_WR32) begin           // Only Memory Writes update the debug payload regs
                vif.pkt_index    <= mwr_idx;                   // Show the packet index in the waveform
                vif.rp_sent_data <= {item.data_dw1, item.data_dw0}; // Mirror the payload for easy comparison
                mwr_idx++;                                     // Advance the packet index
            end                                                // End debug bookkeeping

            `uvm_info("DRV", $sformatf("[RP -> EP] Driving %s", item.convert2string()), UVM_MEDIUM) // Log the TLP
            rp_send_raw(item.len_dw, item.raw_dw[0], item.raw_dw[1], // Send DW0 and DW1 ...
                        item.raw_dw[2], item.raw_dw[3], item.raw_dw[4]); // ... then DW2, DW3, DW4

            // Wait for packet arrival at destination before starting next item
            if (item.tlp_type inside {TLP_CFG_RD0, TLP_CFG_WR0}) begin // Config packets are answered at the RP
                wait_for_rp_rx_last();                         // Wait for the completion to come back
            end else begin                                     // Data writes are checked at the Endpoint
                wait_for_ep_rx_last();                         // Wait until the EP has received the last beat
            end                                                // End destination selection
        end else begin                                         // ---- Transmit from the Endpoint ----
            vif.ep_sent_data <= {item.data_dw1, item.data_dw0}; // Mirror the payload for the waveform
            `uvm_info("DRV", $sformatf("[EP -> RP] Driving %s", item.convert2string()), UVM_MEDIUM) // Log the TLP
            ep_send_raw(item.len_dw, item.raw_dw[0], item.raw_dw[1], // Send DW0 and DW1 ...
                        item.raw_dw[2], item.raw_dw[3], item.raw_dw[4]); // ... then DW2, DW3, DW4
            wait_for_rp_rx_last();                             // Wait until the RP has received the last beat
        end                                                    // End direction selection
    endtask                                                    // End drive_item

    // -------------------------------------------------------------------------
    // Low-Level AXI4-Stream Transmit Tasks
    // -------------------------------------------------------------------------
    virtual task rp_send_raw(                                  // Put one TLP on the Root Port TX stream
        input bit [4:0]  len_dw,                               // Total TLP length in DWORDs
        input bit [31:0] dw0,                                  // Header DWORD 0
        input bit [31:0] dw1,                                  // Header DWORD 1
        input bit [31:0] dw2,                                  // Header DWORD 2
        input bit [31:0] dw3,                                  // Payload DWORD 0
        input bit [31:0] dw4                                   // Payload DWORD 1
    );                                                         // End of port list
        int beats = (len_dw + 1) / 2;                          // 64-bit beats = ceil(DWORDs / 2)

        while (vif.rp_tx_buf_av == 6'd0) @(posedge vif.rp_user_clk); // Wait until the IP has TX buffer space

        for (int b = 0; b < beats; b++) begin                  // Send one 64-bit beat per iteration
            case (b)                                           // Select the data for this beat
                0: vif.rp_tx_tdata <= {dw1, dw0};              // Beat 0: DW1 in the upper half, DW0 in the lower
                1: vif.rp_tx_tdata <= {dw3, dw2};              // Beat 1: DW3 upper, DW2 lower
                2: vif.rp_tx_tdata <= {32'h0, dw4};            // Beat 2: only DW4 valid (5-DW packets)
                default: vif.rp_tx_tdata <= 64'h0;             // Longer packets are not used here
            endcase                                            // End beat data selection
            if (b == beats - 1) begin                          // Last beat of the TLP?
                vif.rp_tx_tlast <= 1'b1;                       // Assert tlast
                vif.rp_tx_tkeep <= len_dw[0] ? 8'h0F : 8'hFF;  // Odd DWORD count -> only low 4 bytes valid
            end else begin                                     // Not the last beat
                vif.rp_tx_tlast <= 1'b0;                       // tlast deasserted
                vif.rp_tx_tkeep <= 8'hFF;                      // All 8 bytes valid
            end                                                // End tlast/tkeep decision
            vif.rp_tx_tvalid <= 1'b1;                          // Offer the beat

            @(posedge vif.rp_user_clk);                        // Advance one user-clock cycle
            while (!vif.rp_tx_tready) @(posedge vif.rp_user_clk); // Stall while the IP is not ready
        end                                                    // End beat loop

        vif.rp_tx_tvalid <= 1'b0;                              // Return the stream to idle
        vif.rp_tx_tlast  <= 1'b0;                              // Clear tlast
        vif.rp_tx_tkeep  <= 8'h00;                             // Clear byte enables
        vif.rp_tx_tdata  <= 64'h0;                             // Clear data
    endtask                                                    // End rp_send_raw

    virtual task ep_send_raw(                                  // Put one TLP on the Endpoint TX stream
        input bit [4:0]  len_dw,                               // Total TLP length in DWORDs
        input bit [31:0] dw0,                                  // Header DWORD 0
        input bit [31:0] dw1,                                  // Header DWORD 1
        input bit [31:0] dw2,                                  // Header DWORD 2
        input bit [31:0] dw3,                                  // Payload DWORD 0
        input bit [31:0] dw4                                   // Payload DWORD 1
    );                                                         // End of port list
        int beats = (len_dw + 1) / 2;                          // 64-bit beats = ceil(DWORDs / 2)

        while (vif.ep_tx_buf_av == 6'd0) @(posedge vif.ep_user_clk); // Wait until the IP has TX buffer space

        for (int b = 0; b < beats; b++) begin                  // Send one 64-bit beat per iteration
            case (b)                                           // Select the data for this beat
                0: vif.ep_tx_tdata <= {dw1, dw0};              // Beat 0: DW1 upper, DW0 lower
                1: vif.ep_tx_tdata <= {dw3, dw2};              // Beat 1: DW3 upper, DW2 lower
                2: vif.ep_tx_tdata <= {32'h0, dw4};            // Beat 2: only DW4 valid
                default: vif.ep_tx_tdata <= 64'h0;             // Longer packets are not used here
            endcase                                            // End beat data selection
            if (b == beats - 1) begin                          // Last beat of the TLP?
                vif.ep_tx_tlast <= 1'b1;                       // Assert tlast
                vif.ep_tx_tkeep <= len_dw[0] ? 8'h0F : 8'hFF;  // Odd DWORD count -> only low 4 bytes valid
            end else begin                                     // Not the last beat
                vif.ep_tx_tlast <= 1'b0;                       // tlast deasserted
                vif.ep_tx_tkeep <= 8'hFF;                      // All 8 bytes valid
            end                                                // End tlast/tkeep decision
            vif.ep_tx_tvalid <= 1'b1;                          // Offer the beat

            @(posedge vif.ep_user_clk);                        // Advance one user-clock cycle
            while (!vif.ep_tx_tready) @(posedge vif.ep_user_clk); // Stall while the IP is not ready
        end                                                    // End beat loop

        vif.ep_tx_tvalid <= 1'b0;                              // Return the stream to idle
        vif.ep_tx_tlast  <= 1'b0;                              // Clear tlast
        vif.ep_tx_tkeep  <= 8'h00;                             // Clear byte enables
        vif.ep_tx_tdata  <= 64'h0;                             // Clear data
    endtask                                                    // End ep_send_raw

    virtual task wait_for_ep_rx_last();                        // Block until the Endpoint received a full TLP
        int timeout = 0;                                       // Watchdog counter
        while (!(vif.ep_rx_tvalid && vif.ep_rx_tready && vif.ep_rx_tlast) && (timeout < 5000)) begin // Wait for last beat
            @(posedge vif.ep_user_clk);                        // Poll once per user-clock cycle
            timeout++;                                         // Advance the watchdog
        end                                                    // End wait loop
        @(posedge vif.ep_user_clk);                            // Extra cycle so the monitor can finish capturing
    endtask                                                    // End wait_for_ep_rx_last

    virtual task wait_for_rp_rx_last();                        // Block until the Root Port received a full TLP
        int timeout = 0;                                       // Watchdog counter
        while (!(vif.rp_rx_tvalid && vif.rp_rx_tready && vif.rp_rx_tlast) && (timeout < 5000)) begin // Wait for last beat
            @(posedge vif.rp_user_clk);                        // Poll once per user-clock cycle
            timeout++;                                         // Advance the watchdog
        end                                                    // End wait loop
        @(posedge vif.rp_user_clk);                            // Extra cycle so the monitor can finish capturing
    endtask                                                    // End wait_for_rp_rx_last

endclass : pcie_driver                                         // End of the driver
