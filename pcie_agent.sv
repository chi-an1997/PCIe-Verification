////////////////////////////////////////////////////////////////////////////////
// File Name: uvm/pcie_agent.sv
// Description:
//   UVM agent encapsulating pcie_sequencer, pcie_driver, and pcie_monitor.
//
// ANNOTATED VERSION: every non-blank line carries a trailing // explanation.
////////////////////////////////////////////////////////////////////////////////

class pcie_agent extends uvm_agent;                            // Agent = reusable bundle of sequencer + driver + monitor

    `uvm_component_utils(pcie_agent)                           // Factory registration

    pcie_sequencer sqr;                                        // Handle to the sequencer child
    pcie_driver    drv;                                        // Handle to the driver child
    pcie_monitor   mon;                                        // Handle to the monitor child

    function new(string name = "pcie_agent", uvm_component parent = null); // Constructor
        super.new(name, parent);                               // Pass name/parent to uvm_agent
    endfunction                                                // End constructor

    virtual function void build_phase(uvm_phase phase);        // build_phase runs top-down: create children here
        super.build_phase(phase);                              // Let uvm_agent apply its own config first
        mon = pcie_monitor::type_id::create("mon", this);      // Monitor always exists: observation is always needed
        if (get_is_active() == UVM_ACTIVE) begin               // UVM_ACTIVE also needs the stimulus path
            sqr = pcie_sequencer::type_id::create("sqr", this); // Create the sequencer
            drv = pcie_driver::type_id::create("drv", this);   // Create the driver
        end                                                    // End active-only block
    endfunction                                                // End build_phase

    virtual function void connect_phase(uvm_phase phase);      // connect_phase runs bottom-up: wire TLM here
        super.connect_phase(phase);                            // Chain to the parent implementation
        if (get_is_active() == UVM_ACTIVE) begin               // Only an active agent owns a driver
            drv.seq_item_port.connect(sqr.seq_item_export);    // Driver pulls items from the sequencer
        end                                                    // End active-only block
    endfunction                                                // End connect_phase

endclass : pcie_agent                                          // End of class
