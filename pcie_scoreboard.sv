////////////////////////////////////////////////////////////////////////////////
// File Name: uvm/pcie_scoreboard.sv
// Description:
//   UVM scoreboard that receives driven transactions from pcie_driver and
//   observed RX transactions from pcie_monitor, verifying:
//     1. Endpoint Configuration space enumeration (Vendor/Device ID, Command, BAR0)
//     2. Every RP -> EP Memory Write (MWr) address, tag, and 64-bit payload
//     3. Every EP -> RP Completion with Data (CplD) tag, status, and 64-bit payload
//
// ANNOTATED VERSION: every non-blank line carries a trailing // explanation.
////////////////////////////////////////////////////////////////////////////////

`uvm_analysis_imp_decl(_drv)                                   // Generate class uvm_analysis_imp_drv
`uvm_analysis_imp_decl(_mon)                                   // Generate class uvm_analysis_imp_mon

class pcie_scoreboard extends uvm_scoreboard;                  // Scoreboard = reference model + comparator

    `uvm_component_utils(pcie_scoreboard)                      // Factory registration

    uvm_analysis_imp_drv #(pcie_tlp_item, pcie_scoreboard) drv_imp; // Receives write_drv() from the driver
    uvm_analysis_imp_mon #(pcie_tlp_item, pcie_scoreboard) mon_imp; // Receives write_mon() from the monitor

    virtual pcie_if vif;                                       // Used to publish the final pass/fail verdict

    // Expected queues populated by driver
    pcie_tlp_item exp_cfg_q[$];                                // Expected config requests (in order)
    pcie_tlp_item exp_rp_to_ep_q[$];                           // Expected RP -> EP data writes (in order)
    pcie_tlp_item exp_ep_to_rp_q[$];                           // Expected EP -> RP data completions (in order)

    int unsigned cfg_pass_cnt      = 0;                        // Number of configuration checks passed
    int unsigned rp_to_ep_pass_cnt = 0;                        // Number of RP -> EP packets verified
    int unsigned ep_to_rp_pass_cnt = 0;                        // Number of EP -> RP packets verified
    int unsigned error_cnt         = 0;                        // Total number of mismatches / errors

    function new(string name = "pcie_scoreboard", uvm_component parent = null); // Constructor
        super.new(name, parent);                               // Pass name/parent to uvm_scoreboard
        drv_imp = new("drv_imp", this);                        // Create the driver-facing imp port
        mon_imp = new("mon_imp", this);                        // Create the monitor-facing imp port
    endfunction                                                // End constructor

    virtual function void build_phase(uvm_phase phase);        // build_phase: fetch configuration
        super.build_phase(phase);                              // Chain to the parent implementation
        if (!uvm_config_db#(virtual pcie_if)::get(this, "", "vif", vif)) begin //get access to interface from UVM Config database
            `uvm_fatal("NOVIF", "Virtual interface pcie_if not found in uvm_config_db") // Needed for the verdict
        end                                                    // End error check
    endfunction                                                // End build_phase

    // -------------------------------------------------------------------------
    // Receive Expected Transactions from Driver
    // -------------------------------------------------------------------------
    virtual function void write_drv(pcie_tlp_item item);       // Called by drv_ap before the item is driven
        pcie_tlp_item exp;                                     // Local handle for the deep copy
        $cast(exp, item.clone());                              // Copy so later mutation cannot corrupt the queue

        if (exp.tlp_type inside {TLP_CFG_RD0, TLP_CFG_WR0}) begin // Config traffic goes to its own queue
            exp_cfg_q.push_back(exp);                          // Enqueue the expected config request
        end else if (exp.dir == DIR_RP_TO_EP && exp.tlp_type == TLP_MEM_WR32) begin // RP -> EP write
            exp_rp_to_ep_q.push_back(exp);                     // Enqueue the expected write
        end else if (exp.dir == DIR_EP_TO_RP && exp.tlp_type == TLP_CPLD) begin // EP -> RP completion
            exp_ep_to_rp_q.push_back(exp);                     // Enqueue the expected completion
        end                                                    // Ignore anything else (e.g. plain Cpl)
    endfunction                                                // End write_drv

    // -------------------------------------------------------------------------
    // Receive Observed Transactions from Monitor & Compare
    // -------------------------------------------------------------------------
    virtual function void write_mon(pcie_tlp_item obs);        // Called by mon_ap when a TLP was received
        if (obs.dir == DIR_RP_TO_EP && obs.tlp_type == TLP_MEM_WR32) begin // Received a Memory Write at the EP
            check_rp_to_ep(obs);                               // Compare against the RP -> EP queue
        end else if (obs.dir == DIR_EP_TO_RP) begin            // Received something at the Root Port
            if (exp_cfg_q.size() > 0 && (obs.tag == exp_cfg_q[0].tag)) begin // Tag matches the pending config request
                check_cfg_cpl(obs);                            // Treat it as that request's completion
            end else begin                                     // Otherwise it is data traffic
                check_ep_to_rp(obs);                           // Compare against the EP -> RP queue
            end                                                // End classification
        end                                                    // End direction check
    endfunction                                                // End write_mon

    // Verify Configuration Completion (CfgRd0 / CfgWr0)
    virtual function void check_cfg_cpl(pcie_tlp_item obs);    // Validate the completion of one config request
        pcie_tlp_item exp = exp_cfg_q.pop_front();             // Take (and remove) the oldest expected request
        bit [31:0] rd_val = pcie_tlp_item::bswap32(obs.data_dw0); // Undo the PCIe byte order of the read data

        if (obs.cpl_status != 3'b000) begin                    // Any non-SC status is a hard failure
            `uvm_error("SCB_CFG", $sformatf("Config completion status error: tag=0x%02h status=%0d", // Report tag and bad status
                       obs.tag, obs.cpl_status))               // Report tag and bad status
            error_cnt++;                                       // Count the error
            return;                                            // Do not check data for a failed access
        end                                                    // End status check

        if (exp.tlp_type == TLP_CFG_RD0) begin                 // Read: verify the returned value
            case (exp.cfg_reg_num)                             // Which register was read?
                6'd0: begin                                    // Register 0x00 = Vendor/Device ID
                    if (rd_val == 32'h7021_10EE) begin         // Expected 10EE:7021 (byte-swapped in rd_val)
                        cfg_pass_cnt++;                        // Count the pass
                        `uvm_info("SCB_CFG", $sformatf("PASS [CfgRd0 Vendor/Device ID] = 0x%08h", rd_val), UVM_LOW) // Log
                    end else begin                             // Wrong value
                        error_cnt++;                           // Count the error
                        `uvm_error("SCB_CFG", $sformatf("FAIL [CfgRd0 Vendor/Device ID] got 0x%08h, exp 0x702110EE", rd_val)) // Log
                    end                                        // End value check
                end                                            // End register 0
                6'd1: begin                                    // Register 0x04 = Command register
                    if (rd_val[2:1] == 2'b11) begin            // Memory Space (bit1) + Bus Master (bit2) enabled
                        cfg_pass_cnt++;                        // Count the pass
                        `uvm_info("SCB_CFG", $sformatf("PASS [CfgRd0 Command Reg] = 0x%08h (MemSpace+BusMaster enabled)", rd_val), UVM_LOW) // Log
                    end else begin                             // Bits not set
                        error_cnt++;                           // Count the error
                        `uvm_error("SCB_CFG", $sformatf("FAIL [CfgRd0 Command Reg] got 0x%08h, expected bits[2:1]=2'b11", rd_val)) // Log
                    end                                        // End bit check
                end                                            // End register 1
                6'd4: begin                                    // Register 0x10 = BAR0
                    if (rd_val == 32'hE000_0000) begin         // Expected programmed base address
                        cfg_pass_cnt++;                        // Count the pass
                        `uvm_info("SCB_CFG", $sformatf("PASS [CfgRd0 BAR0] = 0x%08h", rd_val), UVM_LOW) // Log
                    end else begin                             // Wrong BAR value
                        error_cnt++;                           // Count the error
                        `uvm_error("SCB_CFG", $sformatf("FAIL [CfgRd0 BAR0] got 0x%08h, exp 0xE0000000", rd_val)) // Log
                    end                                        // End value check
                end                                            // End register 4
                default: cfg_pass_cnt++;                       // Any other register: accept as a pass
            endcase                                            // End register switch
        end else begin                                         // Write: a successful status is enough
            cfg_pass_cnt++;                                    // Count the pass
            `uvm_info("SCB_CFG", $sformatf("PASS [CfgWr0 reg 0x%02h <= 0x%08h] completed with SC", // Log the completed write
                      exp.cfg_reg_num*4, exp.data_dw0), UVM_LOW) // Log register offset and written data
        end                                                    // End read/write split
    endfunction                                                // End check_cfg_cpl

    // Verify RP -> EP Memory Write TLP
    virtual function void check_rp_to_ep(pcie_tlp_item obs);   // Compare one observed write with its expectation
        pcie_tlp_item exp;                                     // Handle to the expected item
        if (exp_rp_to_ep_q.size() == 0) begin                  // Nothing expected: unexpected packet
            `uvm_error("SCB_RP2EP", $sformatf("Unexpected EP RX packet: %s", obs.convert2string())) // Report it
            error_cnt++;                                       // Count the error
            return;                                            // Nothing to pop
        end                                                    // End empty-queue check

        exp = exp_rp_to_ep_q.pop_front();                      // Take the oldest expected write
        if ((obs.addr     === exp.addr) &&                     // Address must match exactly
            (obs.data_dw0 === exp.data_dw0) &&                 // Payload DWORD 0 must match
            (obs.data_dw1 === exp.data_dw1) &&                 // Payload DWORD 1 must match
            (obs.tag      === exp.tag)) begin                  // Tag must match
            rp_to_ep_pass_cnt++;                               // Count the pass
            `uvm_info("SCB_RP2EP", $sformatf("PASS [RP -> EP #%0d] tag=0x%02h addr=0x%08h data=0x%08h_%08h", // Log details
                      rp_to_ep_pass_cnt, obs.tag, obs.addr, obs.data_dw1, obs.data_dw0), UVM_LOW) // Log details
        end else begin                                         // Any field mismatch
            error_cnt++;                                       // Count the error
            `uvm_error("SCB_RP2EP", $sformatf("FAIL [RP -> EP] Mismatch!\n  Expected: %s\n  Observed: %s", // Dump both sides
                       exp.convert2string(), obs.convert2string())) // Dump both sides
        end                                                    // End comparison
    endfunction                                                // End check_rp_to_ep

    // Verify EP -> RP Data TLP
    virtual function void check_ep_to_rp(pcie_tlp_item obs);   // Compare one observed completion with its expectation
        pcie_tlp_item exp;                                     // Handle to the expected item
        if (exp_ep_to_rp_q.size() == 0) begin                  // Nothing expected: unexpected packet
            `uvm_error("SCB_EP2RP", $sformatf("Unexpected RP RX packet: %s", obs.convert2string())) // Report it
            error_cnt++;                                       // Count the error
            return;                                            // Nothing to pop
        end                                                    // End empty-queue check

        exp = exp_ep_to_rp_q.pop_front();                      // Take the oldest expected completion
        if ((obs.data_dw0   === exp.data_dw0) &&               // Payload DWORD 0 must match
            (obs.data_dw1   === exp.data_dw1) &&               // Payload DWORD 1 must match
            (obs.tag        === exp.tag) &&                    // Tag must match
            (obs.cpl_status === 3'b000)) begin                 // Completion status must be SC
            ep_to_rp_pass_cnt++;                               // Count the pass
            `uvm_info("SCB_EP2RP", $sformatf("PASS [EP -> RP #%0d] tag=0x%02h data=0x%08h_%08h", // Log details
                      ep_to_rp_pass_cnt, obs.tag, obs.data_dw1, obs.data_dw0), UVM_LOW) // Log details
        end else begin                                         // Any field mismatch
            error_cnt++;                                       // Count the error
            `uvm_error("SCB_EP2RP", $sformatf("FAIL [EP -> RP] Mismatch!\n  Expected: %s\n  Observed: %s", // Dump both sides
                       exp.convert2string(), obs.convert2string())) // Dump both sides
        end                                                    // End comparison
    endfunction                                                // End check_ep_to_rp

    // -------------------------------------------------------------------------
    // Report Phase Summary
    // -------------------------------------------------------------------------
    virtual function void report_phase(uvm_phase phase);       // End of test: sweep for leftovers and print
        super.report_phase(phase);                             // Chain to the parent implementation

        if (exp_cfg_q.size() != 0 || exp_rp_to_ep_q.size() != 0 || exp_ep_to_rp_q.size() != 0) begin // Anything never seen?
            error_cnt += exp_cfg_q.size() + exp_rp_to_ep_q.size() + exp_ep_to_rp_q.size(); // One error per leftover
            `uvm_error("SCB_PEND", $sformatf("Unmatched pending items: cfg=%0d rp_to_ep=%0d ep_to_rp=%0d", // Report the counts
                       exp_cfg_q.size(), exp_rp_to_ep_q.size(), exp_ep_to_rp_q.size())) // Report the counts
        end                                                    // End leftover check

        if (error_cnt == 0 && rp_to_ep_pass_cnt > 0 && ep_to_rp_pass_cnt > 0) begin // Both directions exercised, no error
            vif.test_pass = 1'b1;                              // Publish PASS to the waveform/debug port
            vif.test_fail = 1'b0;                              // Clear FAIL
        end else begin                                         // Anything wrong
            vif.test_pass = 1'b0;                              // Clear PASS
            vif.test_fail = 1'b1;                              // Publish FAIL
        end                                                    // End verdict

        $display("");                                          // Blank line before the summary
        $display("======================================================================"); // Separator
        $display("                  UVM SCOREBOARD VERIFICATION SUMMARY                 "); // Title
        $display("======================================================================"); // Separator
        $display("  Configuration Transactions Verified : %0d", cfg_pass_cnt); // Config check count
        $display("  RP -> EP Data Packets Verified      : %0d", rp_to_ep_pass_cnt); // Write count
        $display("  EP -> RP Data Packets Verified      : %0d", ep_to_rp_pass_cnt); // Completion count
        $display("  Total Transactions Verified         : %0d", cfg_pass_cnt + rp_to_ep_pass_cnt + ep_to_rp_pass_cnt); // Sum
        $display("  Total Errors                        : %0d", error_cnt); // Error count
        $display("  Overall Status                      : %s", (error_cnt == 0) ? "TEST PASS" : "TEST FAIL"); // Verdict
        $display("======================================================================"); // Separator
    endfunction                                                // End report_phase

endclass : pcie_scoreboard                                     // End of the scoreboard
