`timescale 1ns / 1ps                                            // Sim time unit 1 ns, precision 1 ps
////////////////////////////////////////////////////////////////////////////////
// Module Name: top_uvm_tb
// Description:
//   UVM top-level testbench (kept OUT of top_tb.v on purpose).
//
//   top_tb.v        : plain, non-UVM self-checking testbench (sim_1)
//   uvm/top_uvm_tb.sv : this file, UVM top (sim_uvm)
//
//   Instantiates pcie_if + top (DUT), publishes the virtual interface through
//   uvm_config_db and starts "pcie_data_test".
//
//   Run:  launch_simulation -simset sim_uvm -mode behavioral
//
// ANNOTATED VERSION: every non-blank line carries a trailing // explanation.
////////////////////////////////////////////////////////////////////////////////

import uvm_pkg::*;                                             // Bring all UVM base classes into scope
`include "uvm_macros.svh"                                      // UVM macros (not needed here, but harmless)
import pcie_uvm_pkg::*;                                        // Bring every PCIe UVM class into scope

module top_uvm_tb;                                             // Simulation top module (set as sim_uvm top)

    // -------------------------------------------------------------------------
    // 100 MHz PCIe reference clock
    // -------------------------------------------------------------------------
    localparam int CLK_PERIOD = 10;                            // 10 ns period = 100 MHz reference clock
    logic sys_clk = 1'b0;                                      // Clock starts low
    always #(CLK_PERIOD / 2) sys_clk = ~sys_clk;               // Toggle every 5 ns: 100 MHz, 50% duty

    // -------------------------------------------------------------------------
    // SystemVerilog interface
    // -------------------------------------------------------------------------
    pcie_if vif (sys_clk);                                     // Single interface instance carrying all DUT signals

    // -------------------------------------------------------------------------
    // Signal aliases (kept for the waveform configuration)
    // -------------------------------------------------------------------------
    wire        sys_rst_n          = vif.sys_rst_n;           // Alias so the .wcfg can reference /top_uvm_tb/sys_rst_n
    wire        rp_user_clk        = vif.rp_user_clk;          // Root Port user clock alias
    wire        rp_user_rst        = vif.rp_user_rst;          // Root Port user reset alias
    wire        rp_link_up         = vif.rp_link_up;           // Root Port link-up alias
    wire        rp_app_rdy         = vif.rp_app_rdy;           // Root Port application-ready alias
    wire [5:0]  rp_ltssm_state     = vif.rp_ltssm_state;      // Root Port LTSSM state alias
    wire        ep_user_clk        = vif.ep_user_clk;          // Endpoint user clock alias
    wire        ep_user_rst        = vif.ep_user_rst;          // Endpoint user reset alias
    wire        ep_link_up         = vif.ep_link_up;           // Endpoint link-up alias
    wire        ep_app_rdy         = vif.ep_app_rdy;           // Endpoint application-ready alias
    wire [5:0]  ep_ltssm_state     = vif.ep_ltssm_state;      // Endpoint LTSSM state alias

    wire [63:0] rp_tx_tdata        = vif.rp_tx_tdata;         // Root Port TX data alias
    wire [7:0]  rp_tx_tkeep        = vif.rp_tx_tkeep;         // Root Port TX byte-enable alias
    wire        rp_tx_tlast        = vif.rp_tx_tlast;          // Root Port TX last-beat alias
    wire        rp_tx_tvalid       = vif.rp_tx_tvalid;         // Root Port TX valid alias
    wire        rp_tx_tready       = vif.rp_tx_tready;         // Root Port TX ready alias

    wire [63:0] rp_rx_tdata        = vif.rp_rx_tdata;         // Root Port RX data alias
    wire [7:0]  rp_rx_tkeep        = vif.rp_rx_tkeep;         // Root Port RX byte-enable alias
    wire        rp_rx_tlast        = vif.rp_rx_tlast;          // Root Port RX last-beat alias
    wire        rp_rx_tvalid       = vif.rp_rx_tvalid;         // Root Port RX valid alias
    wire        rp_rx_tready       = vif.rp_rx_tready;         // Root Port RX ready alias

    wire [63:0] ep_tx_tdata        = vif.ep_tx_tdata;         // Endpoint TX data alias
    wire [7:0]  ep_tx_tkeep        = vif.ep_tx_tkeep;         // Endpoint TX byte-enable alias
    wire        ep_tx_tlast        = vif.ep_tx_tlast;          // Endpoint TX last-beat alias
    wire        ep_tx_tvalid       = vif.ep_tx_tvalid;         // Endpoint TX valid alias
    wire        ep_tx_tready       = vif.ep_tx_tready;         // Endpoint TX ready alias

    wire [63:0] ep_rx_tdata        = vif.ep_rx_tdata;         // Endpoint RX data alias
    wire [7:0]  ep_rx_tkeep        = vif.ep_rx_tkeep;         // Endpoint RX byte-enable alias
    wire        ep_rx_tlast        = vif.ep_rx_tlast;          // Endpoint RX last-beat alias
    wire        ep_rx_tvalid       = vif.ep_rx_tvalid;         // Endpoint RX valid alias
    wire        ep_rx_tready       = vif.ep_rx_tready;         // Endpoint RX ready alias

    wire [31:0] pkt_index          = vif.pkt_index;           // Debug: current packet index
    wire [63:0] rp_sent_data       = vif.rp_sent_data;        // Debug: last payload sent by the RP
    wire [63:0] ep_received_data   = vif.ep_received_data;    // Debug: last payload received by the EP
    wire [63:0] ep_sent_data       = vif.ep_sent_data;        // Debug: last payload sent by the EP
    wire [63:0] rp_received_data   = vif.rp_received_data;    // Debug: last payload received by the RP
    wire [15:0] ep_rx_pkt_count    = vif.ep_rx_pkt_count;     // Debug: EP received-packet counter
    wire [15:0] rp_rx_pkt_count    = vif.rp_rx_pkt_count;     // Debug: RP received-packet counter
    wire [31:0] ep_rx_dw0          = vif.ep_rx_dw0;           // Debug: EP RX DWORD 0
    wire [31:0] ep_rx_dw1          = vif.ep_rx_dw1;           // Debug: EP RX DWORD 1
    wire [31:0] ep_rx_dw2          = vif.ep_rx_dw2;           // Debug: EP RX DWORD 2
    wire [31:0] ep_rx_dw3          = vif.ep_rx_dw3;           // Debug: EP RX DWORD 3
    wire [31:0] ep_rx_dw4          = vif.ep_rx_dw4;           // Debug: EP RX DWORD 4
    wire [31:0] rp_rx_dw0          = vif.rp_rx_dw0;           // Debug: RP RX DWORD 0
    wire [31:0] rp_rx_dw1          = vif.rp_rx_dw1;           // Debug: RP RX DWORD 1
    wire [31:0] rp_rx_dw2          = vif.rp_rx_dw2;           // Debug: RP RX DWORD 2
    wire [31:0] rp_rx_dw3          = vif.rp_rx_dw3;           // Debug: RP RX DWORD 3
    wire [31:0] rp_rx_dw4          = vif.rp_rx_dw4;           // Debug: RP RX DWORD 4
    wire        test_pass          = vif.test_pass;           // Debug: scoreboard PASS verdict
    wire        test_fail          = vif.test_fail;           // Debug: scoreboard FAIL verdict

    // -------------------------------------------------------------------------
    // DUT
    // -------------------------------------------------------------------------
    top dut (                                                  // Device under test: the two PCIe IPs
        .sys_clk             (sys_clk),                        // 100 MHz reference clock
        .sys_rst_n           (vif.sys_rst_n),                  // Reset driven by the UVM driver

        .rp_user_clk         (vif.rp_user_clk),                // Root Port user clock output
        .rp_user_rst         (vif.rp_user_rst),                // Root Port user reset output
        .rp_link_up          (vif.rp_link_up),                 // Root Port link-up status
        .rp_app_rdy          (vif.rp_app_rdy),                 // Root Port ready for user traffic
        .rp_ltssm_state      (vif.rp_ltssm_state),             // Root Port LTSSM state
        .rp_bus_number       (vif.rp_bus_number),              // Root Port bus number
        .rp_device_number    (vif.rp_device_number),           // Root Port device number
        .rp_function_number  (vif.rp_function_number),         // Root Port function number
        .rp_cfg_command      (vif.rp_cfg_command),             // Root Port Command register

        .ep_user_clk         (vif.ep_user_clk),                // Endpoint user clock output
        .ep_user_rst         (vif.ep_user_rst),                // Endpoint user reset output
        .ep_link_up          (vif.ep_link_up),                 // Endpoint link-up status
        .ep_app_rdy          (vif.ep_app_rdy),                 // Endpoint ready for user traffic
        .ep_ltssm_state      (vif.ep_ltssm_state),             // Endpoint LTSSM state
        .ep_bus_number       (vif.ep_bus_number),              // Endpoint bus number
        .ep_device_number    (vif.ep_device_number),           // Endpoint device number
        .ep_function_number  (vif.ep_function_number),         // Endpoint function number
        .ep_cfg_command      (vif.ep_cfg_command),             // Endpoint Command register

        .rp_tx_tdata         (vif.rp_tx_tdata),                // Root Port TX data to the driver
        .rp_tx_tkeep         (vif.rp_tx_tkeep),                // Root Port TX byte enables
        .rp_tx_tlast         (vif.rp_tx_tlast),                // Root Port TX last beat
        .rp_tx_tvalid        (vif.rp_tx_tvalid),               // Root Port TX valid
        .rp_tx_tuser         (vif.rp_tx_tuser),                // Root Port TX sideband (SOF)
        .rp_tx_tready        (vif.rp_tx_tready),               // Root Port TX ready (back to the driver)
        .rp_tx_buf_av        (vif.rp_tx_buf_av),               // Root Port TX credits
        .rp_tx_err_drop      (vif.rp_tx_err_drop),             // Root Port TX packet dropped

        .rp_rx_tdata         (vif.rp_rx_tdata),                // Root Port RX data (observed by the monitor)
        .rp_rx_tkeep         (vif.rp_rx_tkeep),                // Root Port RX byte enables
        .rp_rx_tlast         (vif.rp_rx_tlast),                // Root Port RX last beat
        .rp_rx_tvalid        (vif.rp_rx_tvalid),               // Root Port RX valid
        .rp_rx_tuser         (vif.rp_rx_tuser),                // Root Port RX sideband
        .rp_rx_tready        (vif.rp_rx_tready),               // Root Port RX ready (tied 1)

        .ep_tx_tdata         (vif.ep_tx_tdata),                // Endpoint TX data to the driver
        .ep_tx_tkeep         (vif.ep_tx_tkeep),                // Endpoint TX byte enables
        .ep_tx_tlast         (vif.ep_tx_tlast),                // Endpoint TX last beat
        .ep_tx_tvalid        (vif.ep_tx_tvalid),               // Endpoint TX valid
        .ep_tx_tuser         (vif.ep_tx_tuser),                // Endpoint TX sideband (SOF)
        .ep_tx_tready        (vif.ep_tx_tready),               // Endpoint TX ready (back to the driver)
        .ep_tx_buf_av        (vif.ep_tx_buf_av),               // Endpoint TX credits
        .ep_tx_err_drop      (vif.ep_tx_err_drop),             // Endpoint TX packet dropped

        .ep_rx_tdata         (vif.ep_rx_tdata),                // Endpoint RX data (observed by the monitor)
        .ep_rx_tkeep         (vif.ep_rx_tkeep),                // Endpoint RX byte enables
        .ep_rx_tlast         (vif.ep_rx_tlast),                // Endpoint RX last beat
        .ep_rx_tvalid        (vif.ep_rx_tvalid),               // Endpoint RX valid
        .ep_rx_tuser         (vif.ep_rx_tuser),                // Endpoint RX sideband
        .ep_rx_tready        (vif.ep_rx_tready)                // Endpoint RX ready (tied 1)
    );                                                         // End of DUT port map

    // -------------------------------------------------------------------------
    // UVM configuration and test launch
    // -------------------------------------------------------------------------
    initial begin                                              // One-shot UVM start-up
        $timeformat(-9, 3, " ns", 0);                          // Print times in ns with 3 decimals
        uvm_config_db#(virtual pcie_if)::set(null, "*", "vif", vif); // Publish the interface to every component
        run_test("pcie_data_test");                            // Construct and run the selected test
    end                                                        // End of initial block

endmodule : top_uvm_tb                                         // End of the UVM top module
