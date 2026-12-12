////////////////////////////////////////////////////////////////////////////////
// File Name: uvm/pcie_uvm_pkg.sv
// Description:
//   UVM package importing uvm_pkg and including all PCIe UVM verification
//   components in dependency order.
//
// ANNOTATED VERSION: every non-blank line carries a trailing // explanation.
////////////////////////////////////////////////////////////////////////////////

package pcie_uvm_pkg;                                          // Package = single compile unit shared by all UVM classes

    import uvm_pkg::*;                                         // Pull in uvm_object/uvm_component/uvm_sequence/... and uvm_*
    `include "uvm_macros.svh"                                  // Macros: `uvm_component_utils, `uvm_info, `uvm_error, ...

    `include "pcie_tlp_item.sv"                                // 1) Transaction: enums + pcie_tlp_item + pack_tlp()
    `include "pcie_sequencer.sv"                               // 2) Sequencer: uvm_sequencer specialised to the item
    `include "pcie_driver.sv"                                  // 3) Driver: turns items into AXI4-Stream beats
    `include "pcie_monitor.sv"                                 // 4) Monitor: passive capture of RX TLPs
    `include "pcie_agent.sv"                                   // 5) Agent: bundles sqr + drv + mon
    `include "pcie_scoreboard.sv"                              // 6) Scoreboard: expected vs observed checking
    `include "pcie_coverage.sv"                                // 7) Coverage: covergroup + sampling
    `include "pcie_env.sv"                                     // 8) Env: agent + scoreboard + coverage
    `include "pcie_sequences.sv"                               // 9) Sequences: stimulus (needs the item already defined)
    `include "pcie_test.sv"                                    // 10) Tests: last, they build the env and start sequences

endpackage : pcie_uvm_pkg                                      // Close the package
