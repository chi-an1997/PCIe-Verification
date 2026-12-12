////////////////////////////////////////////////////////////////////////////////
// File Name: uvm/pcie_tlp_item.sv
// Description:
//   UVM sequence item representing a PCIe Transaction Layer Packet (TLP)
//   transmitted between the Root Port (pcie_rp) and Endpoint (pcie_ep).
//
// ANNOTATED VERSION: every non-blank line carries a trailing // explanation.
////////////////////////////////////////////////////////////////////////////////

typedef enum bit [1:0] {                                       // Direction of a transaction
    DIR_RP_TO_EP = 2'd0,                                       // Root Port -> Endpoint
    DIR_EP_TO_RP = 2'd1                                        // Endpoint -> Root Port
} pcie_dir_e;                                                  // Enum type name

typedef enum bit [2:0] {                                       // TLP packet types this TB understands
    TLP_CFG_RD0  = 3'd0,                                       // Configuration Read  (3 DW header, no data)
    TLP_CFG_WR0  = 3'd1,                                       // Configuration Write (3 DW header + 1 DW data)
    TLP_MEM_WR32 = 3'd2,                                       // Memory Write 32-bit (3 DW header + data)
    TLP_CPL      = 3'd3,                                       // Completion without data (config read reply)
    TLP_CPLD     = 3'd4                                        // Completion with data   (read data reply)
} pcie_tlp_type_e;                                             // Enum type name

class pcie_tlp_item extends uvm_sequence_item;                 // One TLP = one UVM transaction object

    rand pcie_dir_e      dir;                                  // Randomized: which way the packet travels
    rand pcie_tlp_type_e tlp_type;                             // Randomized: which TLP format is used
    rand bit [31:0]      addr;                                 // Randomized: target address (BAR0 window)
    rand bit [5:0]       cfg_reg_num;                          // Randomized: config DWORD index (reg addr/4)
    rand bit [7:0]       tag;                                  // Randomized: TLP tag (matches request/response)
    rand bit [4:0]       len_dw;                               // Randomized: total TLP length in DWORDs
    rand bit [31:0]      data_dw0;                             // Randomized: payload DWORD 0
    rand bit [31:0]      data_dw1;                             // Randomized: payload DWORD 1

    // Fields populated on receive / completion
    bit [2:0]            cpl_status;                           // Completion status (0 = SC, successful)
    bit [15:0]           requester_id;                         // Requester's bus/dev/func (from DW1/DW2)
    bit [15:0]           completer_id;                         // Completer's bus/dev/func (from DW1)
    bit [31:0]           raw_dw[5];                            // Packed TLP as 5 DWORDs, ready for the wire

    `uvm_object_utils_begin(pcie_tlp_item)                     // Start factory + field-automation registration
        `uvm_field_enum(pcie_dir_e,      dir,          UVM_ALL_ON) // Include dir in print/copy/compare
        `uvm_field_enum(pcie_tlp_type_e, tlp_type,     UVM_ALL_ON) // Include tlp_type in print/copy/compare
        `uvm_field_int (addr,                          UVM_ALL_ON | UVM_HEX) // Print address in hex
        `uvm_field_int (cfg_reg_num,                   UVM_ALL_ON | UVM_HEX) // Print config index in hex
        `uvm_field_int (tag,                           UVM_ALL_ON | UVM_HEX) // Print tag in hex
        `uvm_field_int (len_dw,                        UVM_ALL_ON | UVM_DEC) // Print length in decimal
        `uvm_field_int (data_dw0,                      UVM_ALL_ON | UVM_HEX) // Print payload 0 in hex
        `uvm_field_int (data_dw1,                      UVM_ALL_ON | UVM_HEX) // Print payload 1 in hex
        `uvm_field_int (cpl_status,                    UVM_ALL_ON | UVM_HEX) // Print completion status in hex
    `uvm_object_utils_end                                      // End of field registration

    // -------------------------------------------------------------------------
    // Constraints
    // -------------------------------------------------------------------------
    constraint c_bar0_addr {                                   // Keep randomized addresses inside the 4 KB BAR0
        addr[31:12] == 20'hE0000;                              // Upper bits fixed: BAR0 base = 0xE000_0000
        addr[2:0]   == 3'b000;                                 // DWORD aligned: low 3 bits are zero
        addr[11:3]  <= 9'h07F;                                 // Offset <= 0x3F8 so payload never crosses the end
    }                                                          // End constraint block

    function new(string name = "pcie_tlp_item");               // Constructor
        super.new(name);                                       // uvm_sequence_item only needs the name
    endfunction                                                // End constructor

    static function bit [31:0] bswap32(bit [31:0] d);          // PCIe wire byte order is big-endian per DWORD
        return {d[7:0], d[15:8], d[23:16], d[31:24]};          // Reverse the four bytes
    endfunction                                                // End bswap32

    // Pack item fields into raw TLP DWORDs (DW0..DW4)
    function void pack_tlp(bit [15:0] req_id, bit [15:0] cpl_id); // Turn high-level fields into wire DWORDs
        requester_id = req_id;                                 // Store requester ID (RP id for requests)
        completer_id = cpl_id;                                 // Store completer ID (EP id for replies)
        foreach (raw_dw[i]) raw_dw[i] = 32'h0;                 // Clear all five DWORDs before packing

        case (tlp_type)                                        // Build the header for the selected TLP type
            TLP_CFG_RD0: begin                                 // ---- Configuration Read (type 0) ----
                len_dw    = 5'd3;                              // 3 DW: header only
                raw_dw[0] = 32'h0400_0001;                     // Fmt=3DW/no-data, Type=CfgRd, Len=1 DW
                raw_dw[1] = {req_id, tag, 4'h0, 4'hF};         // Requester ID | tag | LastBE=0 | FirstBE=F
                raw_dw[2] = {8'h01, 5'h00, 3'h00, 8'h00, cfg_reg_num, 2'b00}; // Bus 1 | dev 0 | fn 0 | reg | 00
            end                                                // End CfgRd0
            TLP_CFG_WR0: begin                                 // ---- Configuration Write (type 0) ----
                len_dw    = 5'd4;                              // 4 DW: header + one payload DW
                raw_dw[0] = 32'h4400_0001;                     // Fmt=3DW/with-data, Type=CfgWr, Len=1 DW
                raw_dw[1] = {req_id, tag, 4'h0, 4'hF};         // Requester ID | tag | LastBE=0 | FirstBE=F
                raw_dw[2] = {8'h01, 5'h00, 3'h00, 8'h00, cfg_reg_num, 2'b00}; // Same address format as CfgRd0
                raw_dw[3] = bswap32(data_dw0);                 // Payload, byte-swapped to PCIe order
            end                                                // End CfgWr0
            TLP_MEM_WR32: begin                                // ---- 32-bit Memory Write (MWr) ----
                len_dw    = 5'd5;                              // 3 DW header + 2 DW payload
                raw_dw[0] = 32'h4000_0002;                     // Fmt=3DW/with-data, Type=Mem, Len=2 DW
                raw_dw[1] = {req_id, tag, 4'hF, 4'hF};         // Requester ID | tag | all byte enables set
                raw_dw[2] = {addr[31:2], 2'b00};               // 32-bit address, DWORD aligned
                raw_dw[3] = data_dw0;                          // Payload DWORD 0
                raw_dw[4] = data_dw1;                          // Payload DWORD 1
            end                                                // End MWr
            TLP_CPLD: begin                                    // ---- Completion with Data (CplD) ----
                len_dw    = 5'd5;                              // 3 DW header + 2 DW payload
                raw_dw[0] = 32'h4A00_0002;                     // Fmt=3DW/with-data, Type=Cpl, Len=2 DW
                raw_dw[1] = {cpl_id, 3'b000, 1'b0, 12'd8};     // Completer ID | status=SC | BCM=0 | ByteCount=8
                raw_dw[2] = {req_id, tag, 1'b0, addr[6:0]};    // Requester ID | tag | lower address
                raw_dw[3] = data_dw0;                          // Returned data DWORD 0
                raw_dw[4] = data_dw1;                          // Returned data DWORD 1
            end                                                // End CplD
            default: begin                                     // ---- Completion without data (Cpl) ----
                len_dw    = 5'd3;                              // 3 DW: header only
                raw_dw[0] = 32'h0A00_0000;                     // Fmt=3DW/no-data, Type=Cpl, Len=0
            end                                                // End default
        endcase                                                // End of TLP-type switch
    endfunction                                                // End pack_tlp

    virtual function string convert2string();                  // Human-readable form for logs / mismatch reports
        return $sformatf("dir=%s type=%s tag=0x%02h addr=0x%08h cfg_reg=0x%02h data=0x%08h_%08h status=%0d", // Format string
                         dir.name(), tlp_type.name(), tag, addr, cfg_reg_num*4, // Names, tag, address, config offset
                         data_dw1, data_dw0, cpl_status);      // Payload (high then low) and completion status
    endfunction                                                // End convert2string

endclass : pcie_tlp_item                                       // End of the transaction class
