////////////////////////////////////////////////////////////////////////////////
// File Name: uvm/pcie_test.sv
// Description:
//   UVM test classes:
//     - pcie_base_test : Builds pcie_env and prints the UVM hierarchy
//     - pcie_data_test : Runs pcie_full_regression_seq (enumeration + directed
//                        packets + constrained-random packets)
//
// ANNOTATED VERSION: every non-blank line carries a trailing // explanation.
////////////////////////////////////////////////////////////////////////////////

class pcie_base_test extends uvm_test;                         // Base test: infrastructure shared by all tests

    `uvm_component_utils(pcie_base_test)                       // Factory registration

    pcie_env env;                                              // Handle to the environment we build

    function new(string name = "pcie_base_test", uvm_component parent = null); // Constructor
        super.new(name, parent);                               // Pass name/parent to uvm_test, initial
    endfunction                                                // End constructor

    virtual function void build_phase(uvm_phase phase);        // Test is the root: build the env here
        super.build_phase(phase);                              // Let uvm_test do its own setup
        env = pcie_env::type_id::create("env", this);          // Create the environment (and everything below it)
        uvm_top.set_timeout(500us, 1);                         // Global watchdog: abort if the sim hangs > 500 us
    endfunction                                                // End build_phase

    virtual function void end_of_elaboration_phase(uvm_phase phase); // After build/connect: hierarchy is final(final check after build)
        super.end_of_elaboration_phase(phase);                 // Chain to the parent implementation
        `uvm_info("TEST", "Printing UVM Testbench Topology:", UVM_LOW) // Log marker
        uvm_top.print_topology();                              // Dump the component tree (useful in the log)
    endfunction                                                // End end_of_elaboration_phase

endclass : pcie_base_test                                      // End of base test

class pcie_data_test extends pcie_base_test;                   // Concrete test: enumeration + data traffic

    `uvm_component_utils(pcie_data_test)                       // Factory registration

    function new(string name = "pcie_data_test", uvm_component parent = null); // Constructor
        super.new(name, parent);                               // Pass name/parent to pcie_base_test
    endfunction                                                // End constructor

    virtual task run_phase(uvm_phase phase);                   // run_phase: consume simulation time here
        pcie_full_regression_seq seq;                          // Handle to the composite sequence

        phase.raise_objection(this, "Starting pcie_full_regression_seq"); // Keep the phase alive while seq runs
        `uvm_info("TEST", "=== Starting UVM PCIe Bidirectional Verification Test ===", UVM_LOW) // Log marker

        seq = pcie_full_regression_seq::type_id::create("seq"); // Create the sequence object
        seq.start(env.agt.sqr);                                // active sequence to generate transaction and sent to sequencer

        // Drain time for final transactions to settle
        #200ns;                                                // Let the last TLP finish propagating
        `uvm_info("TEST", "=== Completed UVM PCIe Bidirectional Verification Test ===", UVM_LOW) // Log marker
        phase.drop_objection(this, "Finished pcie_full_regression_seq"); // Allow the phase (and sim) to end
    endtask                                                   // End run_phase

endclass : pcie_data_test                                      // End of concrete test
