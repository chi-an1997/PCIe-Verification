`timescale 1ns / 1ps                                            // Simulation time unit 1 ns, precision 1 ps
////////////////////////////////////////////////////////////////////////////////
// File Name: uvm/pcie_if.sv
// Description:
//   SystemVerilog interface connecting the DUT (top.v) with the UVM verification
//   environment (pcie_driver, pcie_monitor).
//
// ANNOTATED VERSION: every non-blank line carries a trailing // explanation.
////////////////////////////////////////////////////////////////////////////////

interface pcie_if (input logic sys_clk);                       // Interface = bundle of DUT wires + one clock port

    // Active-low system reset
    logic        sys_rst_n;                                    // DUT reset, driven by the driver (async, active low)

    // -------------------------------------------------------------------------
    // Root Port Clock / Reset / Link Status
    // -------------------------------------------------------------------------
    logic        rp_user_clk;                                  // Root Port 62.5 MHz user clock (output of the IP)
    logic        rp_user_rst;                                  // Root Port user-side reset (active high)
    logic        rp_link_up;                                   // Root Port link-training done
    logic        rp_app_rdy;                                   // Root Port ready to accept user TLPs
    logic [5:0]  rp_ltssm_state;                               // Root Port LTSSM state (0x16 = L0)
    logic [7:0]  rp_bus_number;                                // Root Port bus number (for Requester ID)
    logic [4:0]  rp_device_number;                             // Root Port device number (for Requester ID)
    logic [2:0]  rp_function_number;                           // Root Port function number (for Requester ID)
    logic [15:0] rp_cfg_command;                               // Root Port PCI Command register

    // -------------------------------------------------------------------------
    // Endpoint Clock / Reset / Link Status
    // -------------------------------------------------------------------------
    logic        ep_user_clk;                                  // Endpoint 62.5 MHz user clock (output of the IP)
    logic        ep_user_rst;                                  // Endpoint user-side reset (active high)
    logic        ep_link_up;                                   // Endpoint link-training done
    logic        ep_app_rdy;                                   // Endpoint ready to accept user TLPs
    logic [5:0]  ep_ltssm_state;                               // Endpoint LTSSM state (0x16 = L0)
    logic [7:0]  ep_bus_number;                                // Endpoint bus number (for Completer ID)
    logic [4:0]  ep_device_number;                             // Endpoint device number (for Completer ID)
    logic [2:0]  ep_function_number;                           // Endpoint function number (for Completer ID)
    logic [15:0] ep_cfg_command;                               // Endpoint PCI Command register (after enumeration)

    // -------------------------------------------------------------------------
    // Root Port AXI4-Stream TX (RP -> EP)
    // -------------------------------------------------------------------------
    logic [63:0] rp_tx_tdata;                                  // 64-bit TLP data bus, one 64-bit beat per cycle
    logic [7:0]  rp_tx_tkeep;                                  // Byte enables per beat (0x0F = only low DWORD valid)
    logic        rp_tx_tlast;                                  // Marks the final beat of the TLP
    logic        rp_tx_tvalid;                                 // Beat is valid (handshake with tready)
    logic [3:0]  rp_tx_tuser;                                  // Sideband: bit0 = start of packet (SOF)
    logic        rp_tx_tready;                                 // IP accepts the beat this cycle
    logic [5:0]  rp_tx_buf_av;                                 // TX buffer credits available (0 = do not send)
    logic        rp_tx_err_drop;                               // IP dropped the packet (buffer overrun / error)

    // -------------------------------------------------------------------------
    // Root Port AXI4-Stream RX (EP -> RP)
    // -------------------------------------------------------------------------
    logic [63:0] rp_rx_tdata;                                  // Received TLP data
    logic [7:0]  rp_rx_tkeep;                                  // Received byte enables
    logic        rp_rx_tlast;                                  // Last beat of the received TLP
    logic        rp_rx_tvalid;                                 // Received beat is valid
    logic [21:0] rp_rx_tuser;                                  // Sideband: SOF, ECRC/parity error, discontinue, ...
    logic        rp_rx_tready;                                 // Consumer ready (tied 1: no back-pressure)

    // -------------------------------------------------------------------------
    // Endpoint AXI4-Stream TX (EP -> RP)
    // -------------------------------------------------------------------------
    logic [63:0] ep_tx_tdata;                                  // 64-bit TLP data bus toward the Root Port
    logic [7:0]  ep_tx_tkeep;                                  // Byte enables per beat
    logic        ep_tx_tlast;                                  // Last beat of the TLP
    logic        ep_tx_tvalid;                                 // Beat valid
    logic [3:0]  ep_tx_tuser;                                  // Sideband: bit0 = SOF
    logic        ep_tx_tready;                                 // Endpoint IP accepts the beat
    logic [5:0]  ep_tx_buf_av;                                 // Endpoint TX credits available
    logic        ep_tx_err_drop;                               // Endpoint dropped the packet

    // -------------------------------------------------------------------------
    // Endpoint AXI4-Stream RX (RP -> EP)
    // -------------------------------------------------------------------------
    logic [63:0] ep_rx_tdata;                                  // Received TLP data at the Endpoint
    logic [7:0]  ep_rx_tkeep;                                  // Received byte enables
    logic        ep_rx_tlast;                                  // Last beat of the received TLP
    logic        ep_rx_tvalid;                                 // Received beat valid
    logic [21:0] ep_rx_tuser;                                  // Receive sideband flags
    logic        ep_rx_tready;                                 // Consumer ready (tied 1)

    // -------------------------------------------------------------------------
    // Waveform / Debug Observation Signals
    // -------------------------------------------------------------------------
    logic [31:0] pkt_index;                                    // Index of the packet the driver is currently sending
    logic [63:0] rp_sent_data;                                 // Last 64-bit payload sent by the Root Port
    logic [63:0] ep_received_data;                             // Last 64-bit payload received by the Endpoint
    logic [63:0] ep_sent_data;                                 // Last 64-bit payload sent by the Endpoint
    logic [63:0] rp_received_data;                             // Last 64-bit payload received by the Root Port
    logic [15:0] ep_rx_pkt_count;                              // Number of TLPs the Endpoint has received
    logic [15:0] rp_rx_pkt_count;                              // Number of TLPs the Root Port has received
    logic [31:0] ep_rx_dw0, ep_rx_dw1, ep_rx_dw2, ep_rx_dw3, ep_rx_dw4; // Endpoint RX header/payload DWORDs
    logic [31:0] rp_rx_dw0, rp_rx_dw1, rp_rx_dw2, rp_rx_dw3, rp_rx_dw4; // Root Port RX header/payload DWORDs
    logic        test_pass;                                    // Verdict flag, set by the scoreboard
    logic        test_fail;                                    // Verdict flag, set by the scoreboard

    // Initialize default signals
    initial begin                                              // One-shot initialisation at time 0
        sys_rst_n        = 1'b0;                               // Hold the DUT in reset until the driver releases it
        rp_tx_tdata      = 64'h0;                              // Idle TX data
        rp_tx_tkeep      = 8'h00;                              // Idle byte enables
        rp_tx_tlast      = 1'b0;                               // No packet end
        rp_tx_tvalid     = 1'b0;                               // Nothing to send
        rp_tx_tuser      = 4'h0;                               // No SOF
        rp_rx_tready     = 1'b1;                               // Always accept RX data

        ep_tx_tdata      = 64'h0;                              // Idle Endpoint TX data
        ep_tx_tkeep      = 8'h00;                              // Idle byte enables
        ep_tx_tlast      = 1'b0;                               // No packet end
        ep_tx_tvalid     = 1'b0;                               // Nothing to send
        ep_tx_tuser      = 4'h0;                               // No SOF
        ep_rx_tready     = 1'b1;                               // Always accept RX data

        pkt_index        = 32'd0;                              // Debug counters start at zero
        rp_sent_data     = 64'h0;                              // Last sent payload = 0
        ep_received_data = 64'h0;                              // No payload received yet
        ep_sent_data     = 64'h0;                              // No payload sent by the EP yet
        rp_received_data = 64'h0;                              // No payload received by the RP yet
        ep_rx_pkt_count  = 16'd0;                              // EP packet counter starts at zero
        rp_rx_pkt_count  = 16'd0;                              // RP packet counter starts at zero
        ep_rx_dw0        = 32'h0;                              // Clear captured EP DWORD 0
        ep_rx_dw1        = 32'h0;                              // Clear captured EP DWORD 1
        ep_rx_dw2        = 32'h0;                              // Clear captured EP DWORD 2
        ep_rx_dw3        = 32'h0;                              // Clear captured EP DWORD 3
        ep_rx_dw4        = 32'h0;                              // Clear captured EP DWORD 4
        rp_rx_dw0        = 32'h0;                              // Clear captured RP DWORD 0
        rp_rx_dw1        = 32'h0;                              // Clear captured RP DWORD 1
        rp_rx_dw2        = 32'h0;                              // Clear captured RP DWORD 2
        rp_rx_dw3        = 32'h0;                              // Clear captured RP DWORD 3
        rp_rx_dw4        = 32'h0;                              // Clear captured RP DWORD 4
        test_pass        = 1'b0;                               // Test has not passed yet
        test_fail        = 1'b0;                               // Test has not failed yet
    end                                                        // End of initialisation block

endinterface : pcie_if                                         // End of the interface
