////////////////////////////////////////////////////////////////////////////////
// File Name: uvm/pcie_sequencer.sv
// Description:
//   UVM sequencer for pcie_tlp_item transactions.
//
// ANNOTATED VERSION: every non-blank line carries a trailing // explanation.
////////////////////////////////////////////////////////////////////////////////

class pcie_sequencer extends uvm_sequencer #(pcie_tlp_item);   // Generic arbitration engine, specialised to our TLP item

    `uvm_component_utils(pcie_sequencer)                       // Factory registration (enables type_id::create)

    function new(string name = "pcie_sequencer", uvm_component parent = null); // Constructor
        super.new(name, parent);                               // Let uvm_sequencer store name/parent
    endfunction                                                // End constructor

endclass : pcie_sequencer                                      // End of class
