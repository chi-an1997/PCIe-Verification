////////////////////////////////////////////////////////////////////////////////
// File Name: uvm/pcie_coverage.sv
// Description:
//   UVM functional coverage collector (uvm_subscriber) that samples:
//     - Direction coverage (DIR_RP_TO_EP, DIR_EP_TO_RP)
//     - TLP Type coverage (TLP_CFG_RD0, TLP_CFG_WR0, TLP_MEM_WR32, TLP_CPL, TLP_CPLD)
//     - BAR0 Address Offset regions (low, mid, high aperture offsets)
//     - TLP Tag ranges (config, directed data, randomized data)
//     - Payload Data Pattern classes (all-ones, alternating, low/mid/high ranges)
//     - Cross coverage between Direction and TLP Type
//
// ANNOTATED VERSION: every non-blank line carries a trailing // explanation.
////////////////////////////////////////////////////////////////////////////////

class pcie_coverage extends uvm_subscriber #(pcie_tlp_item);   // Subscriber = component with a write() method

    `uvm_component_utils(pcie_coverage)                        // Factory registration

    pcie_tlp_item cov_item;                                    // Item currently being sampled
    int unsigned  sample_cnt = 0;                              // How many transactions were sampled

    // -------------------------------------------------------------------------
    // SystemVerilog Functional Covergroup
    // -------------------------------------------------------------------------
    covergroup cg_pcie_tlp;                                    // The single covergroup of this testbench
        option.per_instance = 1;                               // Keep separate numbers per instance
        option.name         = "cg_pcie_tlp";                   // Name shown in reports

        // 1. Transfer Direction
        cp_dir: coverpoint cov_item.dir {                      // Which way did the packet travel?
            bins rp_to_ep = {DIR_RP_TO_EP};                    // Bin for Root Port -> Endpoint
            bins ep_to_rp = {DIR_EP_TO_RP};                    // Bin for Endpoint -> Root Port
        }                                                      // End cp_dir

        // 2. PCIe TLP Type
        cp_type: coverpoint cov_item.tlp_type {                // Which TLP format was used?
            bins cfg_rd0  = {TLP_CFG_RD0};                     // Configuration read
            bins cfg_wr0  = {TLP_CFG_WR0};                     // Configuration write
            bins mem_wr32 = {TLP_MEM_WR32};                    // Memory write
            bins cpl      = {TLP_CPL};                         // Completion without data
            bins cpld     = {TLP_CPLD};                        // Completion with data
        }                                                      // End cp_type

        // 3. TLP Length in DWORDs (3 DW, 4 DW, 5 DW)
        cp_len_dw: coverpoint cov_item.len_dw {                // Header-only vs header+payload lengths
            bins len_3dw = {5'd3};                             // 3 DW (CfgRd0 / Cpl)
            bins len_4dw = {5'd4};                             // 4 DW (CfgWr0 / CplD without DW4)
            bins len_5dw = {5'd5};                             // 5 DW (MWr / CplD with 2-DW payload)
        }                                                      // End cp_len_dw

        // 4. Endpoint BAR0 Offset Region (for Memory Write TLPs)
        cp_bar0_region: coverpoint cov_item.addr[11:0] iff (cov_item.tlp_type == TLP_MEM_WR32) { // Only writes have a real address
            bins low_region  = {[12'h000 : 12'h03F]};          // First 64 bytes of BAR0
            bins mid_region  = {[12'h040 : 12'h0FF]};          // Middle of the 4 KB aperture
            bins high_region = {[12'h100 : 12'h3FF]};          // Upper part of the aperture
        }                                                      // End cp_bar0_region

        // 5. TLP Tag Ranges
        cp_tag_range: coverpoint cov_item.tag {                // Tags are partitioned by test phase
            bins cfg_tags      = {[8'h00 : 8'h0F]};            // Enumeration phase tags
            bins directed_tags = {[8'h10 : 8'h1F]};            // Directed data phase tags
            bins random_tags   = {[8'h20 : 8'h3F]};            // Random data phase tags
        }                                                      // End cp_tag_range

        // 6. Payload Data Pattern Categories (for 64-bit data TLPs)
        cp_data_pattern: coverpoint cov_item.data_dw1            // Sample the upper payload DWORD
            iff ((cov_item.tlp_type == TLP_MEM_WR32 || cov_item.tlp_type == TLP_CPLD) && cov_item.len_dw == 5'd5) { // Only packets with a 64-bit payload
            bins alternating_pat = {32'hAAAA_5555, 32'h5555_AAAA}; // 0/1 alternating patterns
            bins all_ones_pat    = {32'hFFFF_FFFF};            // All ones
            bins low_range_pat   = {[32'h0000_0001 : 32'h3FFF_FFFF]}; // Low numerical range
            bins mid_range_pat   = {[32'h4000_0000 : 32'hBFFF_FFFF]}; // Middle numerical range
            bins high_range_pat  = {[32'hC000_0000 : 32'hFFFE_FFFF]}; // High numerical range (excluding all ones)
        }                                                      // End cp_data_pattern

        // 7. Cross Coverage: Direction x TLP Type (filtering invalid combinations)
        cx_dir_type: cross cp_dir, cp_type {                   // Every legal direction/type pair must be hit
            ignore_bins invalid_ep_to_rp_req =                 // Requests never travel EP -> RP in this TB
                binsof(cp_dir.ep_to_rp) &&                 // Direction is EP -> RP ...
                (binsof(cp_type.cfg_rd0) || binsof(cp_type.cfg_wr0) || binsof(cp_type.mem_wr32)); // ... and type is a request
            ignore_bins invalid_rp_to_ep_cpl =                 // Completions never travel RP -> EP here
                binsof(cp_dir.rp_to_ep) &&                 // Direction is RP -> EP ...
                (binsof(cp_type.cpl) || binsof(cp_type.cpld)); // ... and type is a completion
        }                                                      // End cx_dir_type
    endgroup                                                   // End covergroup

    function new(string name = "pcie_coverage", uvm_component parent = null); // Constructor
        super.new(name, parent);                               // Pass name/parent to uvm_subscriber
        cg_pcie_tlp = new();                                   // A covergroup must be constructed explicitly
    endfunction                                                // End constructor

    virtual function void write(pcie_tlp_item t);              // Called once per transaction on both analysis ports
        cov_item = t;                                          // Point the covergroup at this transaction
        cg_pcie_tlp.sample();                                  // Take one sample
        sample_cnt++;                                          // Count the sample
    endfunction                                                // End write

    virtual function void report_phase(uvm_phase phase);       // End of test: print the coverage table
        real total_cov, dir_cov, type_cov, len_cov, bar_cov, tag_cov, pat_cov, cross_cov; // Scratch variables
        super.report_phase(phase);                             // Chain to the parent implementation

        total_cov = cg_pcie_tlp.get_inst_coverage();           // Overall covergroup coverage (%)
        dir_cov   = cg_pcie_tlp.cp_dir.get_inst_coverage();    // Direction coverage (%)
        type_cov  = cg_pcie_tlp.cp_type.get_inst_coverage();   // TLP type coverage (%)
        len_cov   = cg_pcie_tlp.cp_len_dw.get_inst_coverage(); // Length coverage (%)
        bar_cov   = cg_pcie_tlp.cp_bar0_region.get_inst_coverage(); // BAR0 region coverage (%)
        tag_cov   = cg_pcie_tlp.cp_tag_range.get_inst_coverage();   // Tag range coverage (%)
        pat_cov   = cg_pcie_tlp.cp_data_pattern.get_inst_coverage(); // Payload pattern coverage (%)
        cross_cov = cg_pcie_tlp.cx_dir_type.get_inst_coverage();     // Cross coverage (%)

        $display("");                                          // Blank line before the table
        $display("======================================================================"); // Separator
        $display("                  UVM FUNCTIONAL COVERAGE REPORT                      "); // Title
        $display("======================================================================"); // Separator
        $display("  Total Transactions Sampled          : %0d", sample_cnt); // Sample count
        $display("----------------------------------------------------------------------"); // Separator
        $display("  Coverpoint / Cross                  | Coverage (%%)"); // Column header
        $display("----------------------------------------------------------------------"); // Separator
        $display("  cp_dir         (Transfer Direction) | %6.2f %%", dir_cov);   // Direction line
        $display("  cp_type        (TLP Packet Type)    | %6.2f %%", type_cov);  // Type line
        $display("  cp_len_dw      (TLP Length 3..5 DW) | %6.2f %%", len_cov);   // Length line
        $display("  cp_bar0_region (BAR0 Low/Mid/High)  | %6.2f %%", bar_cov);   // BAR0 region line
        $display("  cp_tag_range   (Cfg/Dir/Rand Tags)  | %6.2f %%", tag_cov);   // Tag range line
        $display("  cp_data_pattern(Payload Patterns)   | %6.2f %%", pat_cov);   // Payload pattern line
        $display("  cx_dir_type    (Direction x Type)   | %6.2f %%", cross_cov); // Cross line
        $display("----------------------------------------------------------------------"); // Separator
        $display("  TOTAL FUNCTIONAL COVERAGE           | %6.2f %%", total_cov); // Overall line
        $display("======================================================================"); // Separator
        $display("");                                          // Trailing blank line
    endfunction                                                // End report_phase

endclass : pcie_coverage                                       // End of the coverage collector
