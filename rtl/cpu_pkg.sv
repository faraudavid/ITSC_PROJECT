// Shared constants, opcodes, ALU operations, FSM states, and flag indices
// for the 16-bit General Purpose Processor.
// Single source of truth: docs/isa.md and docs/architecture.md.

package cpu_pkg;

  // --------------------------------------------------------------------------
  // Widths and memory layout
  // --------------------------------------------------------------------------
  localparam int DATA_WIDTH  = 16;
  localparam int ADDR_WIDTH  = 10;
  localparam int IMM9_WIDTH  = 9;
  localparam int SHAMT_WIDTH = 4;
  localparam int FLAG_WIDTH  = 4;
  localparam int MEM_DEPTH   = 1024;

  localparam logic [DATA_WIDTH-1:0] STACK_BASE = 16'd512;   // 0x0200
  localparam logic [DATA_WIDTH-1:0] STACK_TOP  = 16'd1023;  // 0x03FF
  localparam logic [DATA_WIDTH-1:0] SP_INIT    = 16'd1024;  // 0x0400 (empty full-descending stack)

  // Valid stack word addresses satisfy 512 <= addr <= 1023 (addr[15:9] == 7'b0000_001).
  localparam logic [6:0] STACK_ADDR_PREFIX = 7'b0000_001;

  // --------------------------------------------------------------------------
  // Flag register bit positions: FLAGS = {O, C, N, Z}
  // --------------------------------------------------------------------------
  localparam int FLAG_Z = 0;  // Zero
  localparam int FLAG_N = 1;  // Negative
  localparam int FLAG_C = 2;  // Carry / borrow / shift-or-rotate out
  localparam int FLAG_O = 3;  // Signed overflow

  // --------------------------------------------------------------------------
  // Halt cause status codes (non-architectural output)
  // --------------------------------------------------------------------------
  typedef enum logic [1:0] {
    HALT_NORMAL  = 2'b00,  // Running or halted by HLT
    HALT_STACK   = 2'b01,  // Stack overflow, underflow, or LDS/STS out of bounds
    HALT_ILLEGAL = 2'b10,  // Reserved / illegal opcode
    HALT_PC      = 2'b11   // PC out of IMEM bounds (PC >= 1024)
  } halt_cause_t;

  // --------------------------------------------------------------------------
  // Machine opcodes (34 defined, 6 bits each; matches docs/isa.md Section 3.1)
  // --------------------------------------------------------------------------
  typedef enum logic [5:0] {
    // Arithmetic (7)
    OP_ADD        = 6'h00,
    OP_SUB        = 6'h01,
    OP_MUL        = 6'h02,
    OP_DIV        = 6'h03,
    OP_MOD        = 6'h04,
    OP_INC        = 6'h05,
    OP_DEC        = 6'h06,

    // Logic (4)
    OP_AND        = 6'h08,
    OP_OR         = 6'h09,
    OP_XOR        = 6'h0A,
    OP_NOT        = 6'h0B,

    // Shift and rotate (4)
    OP_LSR        = 6'h0C,
    OP_LSL        = 6'h0D,
    OP_RSR        = 6'h0E,
    OP_RSL        = 6'h0F,

    // Data transfer (7) — OP_MOV_* share the unified MOV assembly mnemonic
    OP_MOV_IMM    = 6'h10,
    OP_MOV_TO_A   = 6'h11,
    OP_MOV_FROM_A = 6'h12,
    OP_LOAD       = 6'h13,
    OP_STORE      = 6'h14,
    OP_LDS        = 6'h15,
    OP_STS        = 6'h16,

    // Compare and test (2)
    OP_CMP        = 6'h18,
    OP_TST        = 6'h19,

    // Branch (5)
    OP_BRZ        = 6'h20,
    OP_BRN        = 6'h21,
    OP_BRC        = 6'h22,
    OP_BRO        = 6'h23,
    OP_BRA        = 6'h24,

    // Procedure (2)
    OP_JMP        = 6'h28,
    OP_RET        = 6'h29,

    // Auxiliary (3)
    OP_PUSH       = 6'h30,
    OP_POP        = 6'h31,
    OP_HLT        = 6'h3F
  } opcode_t;

  // --------------------------------------------------------------------------
  // ALU operation select (17 operations)
  // --------------------------------------------------------------------------
  typedef enum logic [4:0] {
    ALU_ADD = 5'd0,
    ALU_SUB = 5'd1,
    ALU_MUL = 5'd2,
    ALU_DIV = 5'd3,
    ALU_MOD = 5'd4,
    ALU_INC = 5'd5,
    ALU_DEC = 5'd6,
    ALU_AND = 5'd7,
    ALU_OR  = 5'd8,
    ALU_XOR = 5'd9,
    ALU_NOT = 5'd10,
    ALU_LSR = 5'd11,
    ALU_LSL = 5'd12,
    ALU_RSR = 5'd13,
    ALU_RSL = 5'd14,
    ALU_CMP = 5'd15,
    ALU_TST = 5'd16
  } alu_op_t;

  // --------------------------------------------------------------------------
  // Control Unit FSM states (6 states)
  // --------------------------------------------------------------------------
  typedef enum logic [2:0] {
    S_FETCH  = 3'd0,
    S_DECODE = 3'd1,
    S_EXEC   = 3'd2,
    S_MEM    = 3'd3,
    S_WB     = 3'd4,
    S_HALT   = 3'd5
  } state_t;

  // --------------------------------------------------------------------------
  // Datapath multiplexer selector types (docs/architecture.md Section 3.5)
  // --------------------------------------------------------------------------
  typedef enum logic {
    A_ALU = 1'b0,  // alu_result
    A_REG = 1'b1   // reg_r_val (X or Y)
  } a_src_t;

  typedef enum logic [1:0] {
    R_SEXT = 2'd0,  // sext_imm (MOV r, imm9)
    R_ACC  = 2'd1,  // A (MOV r, A)
    R_MEM  = 2'd2   // dmem_rdata (LOAD, LDS, POP)
  } r_src_t;

  typedef enum logic [1:0] {
    PC_INC    = 2'd0,  // pc_next (PC + 1)
    PC_TARGET = 2'd1,  // target_addr ({6'b0, IR[9:0]})
    PC_MEM    = 2'd2   // dmem_rdata (RET)
  } pc_src_t;

  typedef enum logic {
    SP_MAR = 1'b0,  // MAR (holding sp_dec for PUSH / JMP)
    SP_INC = 1'b1   // sp_inc (SP + 1 for POP / RET)
  } sp_src_t;

  typedef enum logic [1:0] {
    MAR_ZEXT   = 2'd0,  // zext_imm ({7'b0, IR[8:0]}) for LOAD / STORE
    MAR_SP_OFF = 2'd1,  // sp_off (SP + sext_imm) for LDS / STS
    MAR_SP_DEC = 2'd2,  // sp_dec (SP - 1) for PUSH / JMP
    MAR_SP_CUR = 2'd3   // SP for POP / RET
  } mar_src_t;

  typedef enum logic {
    WD_REG = 1'b0,  // reg_r_val (STORE, STS, PUSH)
    WD_PC  = 1'b1   // PC (JMP pushes PC_next)
  } wdata_src_t;

endpackage : cpu_pkg
