////////////////////////////////////////////////////////////////////////////////
// File Name: uvm/pcie_sequences.sv
// Description:
//   UVM sequences for PCIe verification:
//     1. pcie_enum_seq            : Enumerates Endpoint (ID, Command, BAR0)
//     2. pcie_directed_data_seq   : Directed bidirectional packets (8 each way)
//                                   covering low/mid/high BAR0 regions and
//                                   corner-case payload patterns
//     3. pcie_random_data_seq     : Constrained-random bidirectional packets
//                                   (8 each way) across random BAR0 addresses,
//                                   tags, and payloads
//     4. pcie_full_regression_seq : Runs all sequences to verify functionality
//                                   and achieve 100% functional coverage
//
// ANNOTATED VERSION: every non-blank line carries a trailing // explanation.
////////////////////////////////////////////////////////////////////////////////

// =============================================================================
// 1. Endpoint Enumeration Sequence
// =============================================================================
class pcie_enum_seq extends uvm_sequence #(pcie_tlp_item);     // Sequence = reusable stimulus generator

    `uvm_object_utils(pcie_enum_seq)                           // Factory registration

    function new(string name = "pcie_enum_seq");               // Constructor
        super.new(name);                                       // Sequences only need a name
    endfunction                                                // End constructor

    virtual task body();                                       // body() runs when the sequence is started
        pcie_tlp_item item;                                    // Reused handle for every request

        `uvm_info("SEQ_ENUM", "Starting PCIe Endpoint Enumeration Sequence...", UVM_LOW) // Log marker

        // 1. CfgRd0 Vendor/Device ID (reg 0)
        item = pcie_tlp_item::type_id::create("cfg_rd_id");    // Create the transaction object
        start_item(item);                                      // Ask the sequencer for permission to send
        item.dir         = DIR_RP_TO_EP;                       // Root Port issues the request
        item.tlp_type    = TLP_CFG_RD0;                        // Configuration Read, type 0
        item.len_dw      = 5'd3;                               // Header only
        item.cfg_reg_num = 6'd0;                               // Register 0x00 = Vendor/Device ID
        item.tag         = 8'h00;                              // Config-phase tag 0
        item.addr        = 32'h0;                              // Unused for config requests
        item.data_dw0    = 32'h0;                              // Unused for a read
        item.data_dw1    = 32'h0;                              // Unused for a read
        finish_item(item);                                     // Hand the item to the driver and wait for it

        // 2. CfgWr0 Command Register = 0x0006 (Memory Space + Bus Master Enable)
        item = pcie_tlp_item::type_id::create("cfg_wr_cmd");   // New transaction object
        start_item(item);                                      // Request the sequencer
        item.dir         = DIR_RP_TO_EP;                       // Root Port issues the write
        item.tlp_type    = TLP_CFG_WR0;                        // Configuration Write, type 0
        item.len_dw      = 5'd4;                               // Header + one payload DWORD
        item.cfg_reg_num = 6'd1;                               // Register 0x04 = Command register
        item.tag         = 8'h01;                              // Config-phase tag 1
        item.addr        = 32'h0;                              // Unused for config requests
        item.data_dw0    = 32'h0000_0006;                      // Bit1 = Memory Space, bit2 = Bus Master
        item.data_dw1    = 32'h0;                              // Not used
        finish_item(item);                                     // Send and wait

        // 3. CfgRd0 Command Register (verify 0x0006)
        item = pcie_tlp_item::type_id::create("cfg_rd_cmd");   // New transaction object
        start_item(item);                                      // Request the sequencer
        item.dir         = DIR_RP_TO_EP;                       // Root Port issues the read
        item.tlp_type    = TLP_CFG_RD0;                        // Configuration Read
        item.len_dw      = 5'd3;                               // Header only
        item.cfg_reg_num = 6'd1;                               // Read back register 0x04
        item.tag         = 8'h02;                              // Config-phase tag 2
        item.addr        = 32'h0;                              // Unused
        item.data_dw0    = 32'h0;                              // Unused
        item.data_dw1    = 32'h0;                              // Unused
        finish_item(item);                                     // Send and wait

        // 4. CfgWr0 BAR0 = 0xE000_0000
        item = pcie_tlp_item::type_id::create("cfg_wr_bar0");  // New transaction object
        start_item(item);                                      // Request the sequencer
        item.dir         = DIR_RP_TO_EP;                       // Root Port programs the BAR
        item.tlp_type    = TLP_CFG_WR0;                        // Configuration Write
        item.len_dw      = 5'd4;                               // Header + payload
        item.cfg_reg_num = 6'd4;                               // Register 0x10 = BAR0
        item.tag         = 8'h03;                              // Config-phase tag 3
        item.addr        = 32'h0;                              // Unused
        item.data_dw0    = 32'hE000_0000;                      // BAR0 base address
        item.data_dw1    = 32'h0;                              // Not used
        finish_item(item);                                     // Send and wait

        // 5. CfgRd0 BAR0 (verify 0xE000_0000)
        item = pcie_tlp_item::type_id::create("cfg_rd_bar0");  // New transaction object
        start_item(item);                                      // Request the sequencer
        item.dir         = DIR_RP_TO_EP;                       // Root Port reads BAR0 back
        item.tlp_type    = TLP_CFG_RD0;                        // Configuration Read
        item.len_dw      = 5'd3;                               // Header only
        item.cfg_reg_num = 6'd4;                               // Read register 0x10
        item.tag         = 8'h04;                              // Config-phase tag 4
        item.addr        = 32'h0;                              // Unused
        item.data_dw0    = 32'h0;                              // Unused
        item.data_dw1    = 32'h0;                              // Unused
        finish_item(item);                                     // Send and wait

        `uvm_info("SEQ_ENUM", "Completed PCIe Endpoint Enumeration Sequence.", UVM_LOW) // Log marker
    endtask                                                    // End body

endclass : pcie_enum_seq                                       // End of enumeration sequence

// =============================================================================
// 2. Directed Bidirectional Data Sequence (8 Packets Each Way)
// =============================================================================
class pcie_directed_data_seq extends uvm_sequence #(pcie_tlp_item); // Directed (fixed) stimulus

    `uvm_object_utils(pcie_directed_data_seq)                  // Factory registration

    int unsigned num_pkts = 8;                                 // Number of packet pairs per direction

    function new(string name = "pcie_directed_data_seq");      // Constructor
        super.new(name);                                       // Sequences only need a name
    endfunction                                                // End constructor

    virtual task body();                                       // body() runs when the sequence is started
        pcie_tlp_item mwr_item, cpld_item;                     // One write and one completion per iteration

        bit [31:0] bar0_addrs[8] = '{                           // Fixed addresses spread over the aperture
            32'hE000_0000, // low region                       // Offset 0x000
            32'hE000_0008, // low region                       // Offset 0x008
            32'hE000_0020, // low region                       // Offset 0x020
            32'hE000_0040, // mid region                       // Offset 0x040
            32'hE000_0080, // mid region                       // Offset 0x080
            32'hE000_00F8, // mid region                       // Offset 0x0F8
            32'hE000_0100, // high region                      // Offset 0x100
            32'hE000_0200  // high region                      // Offset 0x200
        };                                                     // End of address table

        bit [63:0] rp_payloads[8] = '{                          // Fixed RP -> EP payloads (corner cases)
            64'h1111_0000_DEAD_0000, // low range             // Low numerical value
            64'h2222_0001_DEAD_0001, // low range             // Low numerical value
            64'h5555_0002_DEAD_0002, // mid range             // Mid numerical value
            64'h8888_0003_DEAD_0003, // mid range             // Mid numerical value
            64'hAAAA_5555_5555_AAAA, // alternating pattern   // 0/1 alternating
            64'h5555_AAAA_AAAA_5555, // alternating pattern   // 0/1 alternating (inverse)
            64'hDDDD_0006_DEAD_0006, // high range            // High numerical value
            64'hFFFF_FFFF_FFFF_FFFF  // all-ones pattern      // All ones
        };                                                     // End of RP payload table

        bit [63:0] ep_payloads[8] = '{                          // Fixed EP -> RP payloads
            64'hA0A0_0000_CAFE_1000, // mid range             // Mid numerical value
            64'hB1B1_0001_CAFE_1001, // mid range             // Mid numerical value
            64'hC2C2_0002_CAFE_1002, // high range            // High numerical value
            64'hD3D3_0003_CAFE_1003, // high range            // High numerical value
            64'h1234_0004_CAFE_1004, // low range             // Low numerical value
            64'h3456_0005_CAFE_1005, // low range             // Low numerical value
            64'hAAAA_5555_5555_AAAA, // alternating pattern   // 0/1 alternating
            64'hFFFF_FFFF_FFFF_FFFF  // all-ones pattern      // All ones
        };                                                     // End of EP payload table

        `uvm_info("SEQ_DIR", $sformatf("Starting Directed Bidirectional Data Sequence (%0d packets each way)...", num_pkts), UVM_LOW) // Log marker

        for (int i = 0; i < num_pkts; i++) begin               // One write + one completion per iteration
            bit [7:0] cur_tag = 8'h10 + i[7:0];                // Directed-phase tag: 0x10 .. 0x17

            // (A) RP -> EP Memory Write (MWr)
            mwr_item = pcie_tlp_item::type_id::create($sformatf("dir_mwr_%0d", i)); // Unique object name
            start_item(mwr_item);                              // Request the sequencer
            mwr_item.dir         = DIR_RP_TO_EP;               // Root Port -> Endpoint
            mwr_item.tlp_type    = TLP_MEM_WR32;               // 32-bit Memory Write
            mwr_item.len_dw      = 5'd5;                       // 3 DW header + 2 DW payload
            mwr_item.addr        = bar0_addrs[i];              // Fixed address from the table
            mwr_item.cfg_reg_num = 6'd0;                       // Not a config access
            mwr_item.tag         = cur_tag;                    // Tag links request and response
            mwr_item.data_dw0    = rp_payloads[i][31:0];       // Low payload DWORD
            mwr_item.data_dw1    = rp_payloads[i][63:32];      // High payload DWORD
            finish_item(mwr_item);                             // Send and wait for reception

            // (B) EP -> RP Completion with Data (CplD)
            cpld_item = pcie_tlp_item::type_id::create($sformatf("dir_cpld_%0d", i)); // Unique object name
            start_item(cpld_item);                             // Request the sequencer
            cpld_item.dir         = DIR_EP_TO_RP;              // Endpoint -> Root Port
            cpld_item.tlp_type    = TLP_CPLD;                  // Completion with data
            cpld_item.len_dw      = 5'd5;                      // 3 DW header + 2 DW payload
            cpld_item.addr        = bar0_addrs[i];             // Same address as the write
            cpld_item.cfg_reg_num = 6'd0;                      // Not a config access
            cpld_item.tag         = cur_tag;                   // Same tag as the write
            cpld_item.data_dw0    = ep_payloads[i][31:0];      // Low payload DWORD
            cpld_item.data_dw1    = ep_payloads[i][63:32];     // High payload DWORD
            finish_item(cpld_item);                            // Send and wait for reception
        end                                                    // End of packet loop

        `uvm_info("SEQ_DIR", "Completed Directed Bidirectional Data Sequence.", UVM_LOW) // Log marker
    endtask                                                    // End body

endclass : pcie_directed_data_seq                              // End of directed sequence

// =============================================================================
// 3. Constrained-Random Bidirectional Data Sequence (8 Packets Each Way)
// =============================================================================
class pcie_random_data_seq extends uvm_sequence #(pcie_tlp_item); // Constrained-random stimulus

    `uvm_object_utils(pcie_random_data_seq)                    // Factory registration

    int unsigned num_pkts = 8;                                 // Number of packet pairs per direction

    function new(string name = "pcie_random_data_seq");        // Constructor
        super.new(name);                                       // Sequences only need a name
    endfunction                                                // End constructor

    virtual task body();                                       // body() runs when the sequence is started
        pcie_tlp_item mwr_item, cpld_item;                     // One write and one completion per iteration

        `uvm_info("SEQ_RND", $sformatf("Starting Constrained-Random Data Sequence (%0d packets each way)...", num_pkts), UVM_LOW) // Log marker

        for (int i = 0; i < num_pkts; i++) begin               // One write + one completion per iteration
            bit [7:0] cur_tag = 8'h20 + i[7:0];                // Random-phase tag: 0x20 .. 0x27

            // (A) Constrained-Random RP -> EP Memory Write
            mwr_item = pcie_tlp_item::type_id::create($sformatf("rnd_mwr_%0d", i)); // Unique object name
            start_item(mwr_item);                              // Request the sequencer
            void'(mwr_item.randomize());                       // Randomize all rand fields (BAR0 constraint applies)
            mwr_item.dir         = DIR_RP_TO_EP;               // Force the direction after randomization
            mwr_item.tlp_type    = TLP_MEM_WR32;               // Force the TLP type
            mwr_item.len_dw      = 5'd5;                       // Force a 2-DW payload
            mwr_item.cfg_reg_num = 6'd0;                       // Not a config access
            mwr_item.tag         = cur_tag;                    // Tag links request and response
            finish_item(mwr_item);                             // Send and wait for reception

            // (B) Constrained-Random EP -> RP Completion with Data
            cpld_item = pcie_tlp_item::type_id::create($sformatf("rnd_cpld_%0d", i)); // Unique object name
            start_item(cpld_item);                             // Request the sequencer
            void'(cpld_item.randomize());                      // Randomize address and payload independently
            cpld_item.dir         = DIR_EP_TO_RP;              // Force the direction
            cpld_item.tlp_type    = TLP_CPLD;                  // Force the TLP type
            cpld_item.len_dw      = 5'd5;                      // Force a 2-DW payload
            cpld_item.addr        = mwr_item.addr;             // Reuse the write's address for correlation
            cpld_item.cfg_reg_num = 6'd0;                      // Not a config access
            cpld_item.tag         = cur_tag;                   // Same tag as the write
            finish_item(cpld_item);                            // Send and wait for reception
        end                                                    // End of packet loop

        `uvm_info("SEQ_RND", "Completed Constrained-Random Data Sequence.", UVM_LOW) // Log marker
    endtask                                                    // End body

endclass : pcie_random_data_seq                                // End of random sequence

// =============================================================================
// 4. Full Regression Sequence (Enumeration + Directed + Constrained-Random)
// =============================================================================
class pcie_full_regression_seq extends uvm_sequence #(pcie_tlp_item); // Composite (virtual) sequence

    `uvm_object_utils(pcie_full_regression_seq)                // Factory registration

    function new(string name = "pcie_full_regression_seq");    // Constructor
        super.new(name);                                       // Sequences only need a name
    endfunction                                                // End constructor

    virtual task body();                                       // body() runs when the sequence is started
        pcie_enum_seq          enum_seq;                       // Handle to the enumeration sub-sequence
        pcie_directed_data_seq dir_seq;                        // Handle to the directed sub-sequence
        pcie_random_data_seq   rnd_seq;                        // Handle to the random sub-sequence

        enum_seq = pcie_enum_seq::type_id::create("enum_seq"); // Create the enumeration sequence
        dir_seq  = pcie_directed_data_seq::type_id::create("dir_seq"); // Create the directed sequence
        rnd_seq  = pcie_random_data_seq::type_id::create("rnd_seq"); // Create the random sequence

        enum_seq.start(m_sequencer);                           // Phase 1: enumerate the Endpoint
        dir_seq.start(m_sequencer);                            // Phase 2: deterministic data traffic
        rnd_seq.start(m_sequencer);                            // Phase 3: constrained-random traffic
    endtask                                                    // End body

endclass : pcie_full_regression_seq                            // End of the composite sequence
