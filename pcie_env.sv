////////////////////////////////////////////////////////////////////////////////
// File Name: uvm/pcie_env.sv
// Description:
//   UVM environment instantiating pcie_agent, pcie_scoreboard, and pcie_coverage,
//   and connecting their analysis ports.
//
// ANNOTATED VERSION: every non-blank line carries a trailing // explanation.
////////////////////////////////////////////////////////////////////////////////

class pcie_env extends uvm_env;                                // Environment = reusable top container of the testbench

    `uvm_component_utils(pcie_env)                             // Factory registration

    pcie_agent      agt;                                       // The single (active) agent
    pcie_scoreboard scb;                                       // The checker
    pcie_coverage   cov;                                       // The functional-coverage collector

    function new(string name = "pcie_env", uvm_component parent = null); // Constructor
        super.new(name, parent);                               // Pass name/parent to uvm_env
    endfunction                                                // End constructor

    virtual function void build_phase(uvm_phase phase);        // Create all children before connect_phase
        super.build_phase(phase);                              // Let uvm_env apply its own configuration
        agt = pcie_agent::type_id::create("agt", this);        // Create the agent (creates sqr/drv/mon inside)
        scb = pcie_scoreboard::type_id::create("scb", this);   // Create the scoreboard
        cov = pcie_coverage::type_id::create("cov", this);     // Create the coverage subscriber
    endfunction                                                // End build_phase

    virtual function void connect_phase(uvm_phase phase);      // Wire the analysis ports after build
        super.connect_phase(phase);                            // Chain to the parent implementation
        // Connect Driver analysis port to Scoreboard and Coverage
        agt.drv.drv_ap.connect(scb.drv_imp);                   // Expected items: driver -> scoreboard queue
        agt.drv.drv_ap.connect(cov.analysis_export);           // Sample #1 of every transaction: as driven

        // Connect Monitor analysis port to Scoreboard and Coverage
        agt.mon.mon_ap.connect(scb.mon_imp);                   // Observed items: monitor -> scoreboard compare
        agt.mon.mon_ap.connect(cov.analysis_export);           // Sample #2 of every transaction: as received
    endfunction                                                // End connect_phase

endclass : pcie_env                                            // End of class
