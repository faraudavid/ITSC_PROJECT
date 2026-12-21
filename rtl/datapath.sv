// Datapath for the 16-bit General Purpose Processor.
// Implements all architectural/internal registers, writeback multiplexers,
// field extraction, address calculation, bounds validation, and integrates
// the existing ALU and 9-to-16 sign-extension modules per docs/architecture.md.
// Does NOT instantiate memories or implement control/FSM sequencing.

module datapath
  import cpu_pkg::*;
(
  input  logic                  clk,
  input  logic                  rst,

  // Control inputs (driven by control_unit in later stage)
  input  logic                  a_we,
  input  a_src_t                a_src,
  input  logic                  r_we,
  input  r_src_t                r_src,
  input  logic                  pc_we,
  input  pc_src_t               pc_src,
  input  logic                  sp_we,
  input  sp_src_t               sp_src,
  input  logic                  mar_we,
  input  mar_src_t              mar_src,
  input  logic                  ir_we,
  input  logic                  flags_we,
  input  alu_op_t               alu_op,
  input  wdata_src_t            wdata_src,

  // External Instruction Memory interface (IMEM lives outside datapath)
  input  logic [DATA_WIDTH-1:0] imem_rdata,
  output logic [ADDR_WIDTH-1:0] imem_addr,

  // External Data Memory interface (DMEM lives outside datapath)
  input  logic [DATA_WIDTH-1:0] dmem_rdata,
  output logic [ADDR_WIDTH-1:0] dmem_addr,
  output logic [DATA_WIDTH-1:0] dmem_wdata,

  // Decode & status outputs to Control Unit
  output logic [5:0]            dec_opcode,
  output logic [5:0]            ir_opcode,
  output logic [FLAG_WIDTH-1:0] flags,
  output logic                  pc_ok,
  output logic                  sp_off_ok,
  output logic                  sp_dec_ok,
  output logic                  sp_cur_ok,

  // Extracted instruction operand fields (read-only)
  output logic                  ir_r,
  output logic [IMM9_WIDTH-1:0] ir_imm9,
  output logic [SHAMT_WIDTH-1:0] ir_shamt,
  output logic [ADDR_WIDTH-1:0] ir_addr10,

  // Register observation outputs (read-only; avoids hierarchical TB access)
  output logic [DATA_WIDTH-1:0] a_out,
  output logic [DATA_WIDTH-1:0] x_out,
  output logic [DATA_WIDTH-1:0] y_out,
  output logic [DATA_WIDTH-1:0] pc_out,
  output logic [DATA_WIDTH-1:0] sp_out,
  output logic [DATA_WIDTH-1:0] ir_out,
  output logic [DATA_WIDTH-1:0] mar_out
);

  // --------------------------------------------------------------------------
  // Architectural and internal registers
  // --------------------------------------------------------------------------
  logic [DATA_WIDTH-1:0] reg_a;
  logic [DATA_WIDTH-1:0] reg_x;
  logic [DATA_WIDTH-1:0] reg_y;
  logic [DATA_WIDTH-1:0] reg_pc;
  logic [DATA_WIDTH-1:0] reg_sp;
  logic [DATA_WIDTH-1:0] reg_ir;
  logic [DATA_WIDTH-1:0] reg_mar;
  logic [FLAG_WIDTH-1:0] reg_flags; // {O, C, N, Z}

  // --------------------------------------------------------------------------
  // Combinational wires
  // --------------------------------------------------------------------------
  logic [DATA_WIDTH-1:0] sext_imm;
  logic [DATA_WIDTH-1:0] zext_imm;
  logic [DATA_WIDTH-1:0] target_addr;
  logic [DATA_WIDTH-1:0] reg_r_val;
  logic [DATA_WIDTH-1:0] pc_inc;
  logic [DATA_WIDTH-1:0] sp_dec;
  logic [DATA_WIDTH-1:0] sp_inc;
  logic [DATA_WIDTH-1:0] sp_off;

  logic [DATA_WIDTH-1:0] alu_result;
  logic [FLAG_WIDTH-1:0] alu_flags;

  logic [DATA_WIDTH-1:0] a_next;
  logic [DATA_WIDTH-1:0] r_next;
  logic [DATA_WIDTH-1:0] pc_next_val;
  logic [DATA_WIDTH-1:0] sp_next_val;
  logic [DATA_WIDTH-1:0] mar_next_val;

  // --------------------------------------------------------------------------
  // Opcode & operand field extraction
  // --------------------------------------------------------------------------
  assign dec_opcode = imem_rdata[15:10];
  assign ir_opcode  = reg_ir[15:10];
  assign ir_r       = reg_ir[9];
  assign ir_imm9    = reg_ir[IMM9_WIDTH-1:0];
  assign ir_shamt   = reg_ir[SHAMT_WIDTH-1:0];
  assign ir_addr10  = reg_ir[ADDR_WIDTH-1:0];

  // --------------------------------------------------------------------------
  // Existing leaf module instantiations
  // --------------------------------------------------------------------------
  sign_ext_9to16 u_sign_ext (
    .imm9     (ir_imm9),
    .sext_out (sext_imm)
  );

  alu u_alu (
    .a      (reg_a),
    .b      (reg_r_val),
    .shamt  (ir_shamt),
    .alu_op (alu_op),
    .result (alu_result),
    .flags  (alu_flags)
  );

  // --------------------------------------------------------------------------
  // Zero extensions, X/Y read mux, address math, and boundary validation
  // --------------------------------------------------------------------------
  assign zext_imm    = {{(DATA_WIDTH - IMM9_WIDTH){1'b0}}, ir_imm9};
  assign target_addr = {{(DATA_WIDTH - ADDR_WIDTH){1'b0}}, ir_addr10};
  assign reg_r_val   = ir_r ? reg_y : reg_x;

  assign pc_inc = reg_pc + 16'd1;
  assign sp_dec = reg_sp - 16'd1;
  assign sp_inc = reg_sp + 16'd1;
  assign sp_off = reg_sp + sext_imm;

  // Full 16-bit boundary checks before truncation to 10-bit memory addresses
  assign pc_ok     = (reg_pc[DATA_WIDTH-1:ADDR_WIDTH] == '0);
  assign sp_off_ok = (sp_off >= reg_sp) && (sp_off[DATA_WIDTH-1:9] == STACK_ADDR_PREFIX);
  assign sp_dec_ok = (sp_dec[DATA_WIDTH-1:9] == STACK_ADDR_PREFIX);
  assign sp_cur_ok = (reg_sp[DATA_WIDTH-1:9] == STACK_ADDR_PREFIX);

  // --------------------------------------------------------------------------
  // Register writeback and DMEM write-data multiplexers
  // --------------------------------------------------------------------------
  always_comb begin
    // Deterministic defaults for all mux outputs
    a_next       = '0;
    r_next       = '0;
    pc_next_val  = '0;
    sp_next_val  = '0;
    mar_next_val = '0;
    dmem_wdata   = '0;

    if (a_src == A_REG) begin
      a_next = reg_r_val;
    end else begin
      a_next = alu_result;
    end

    case (r_src)
      R_SEXT:  r_next = sext_imm;
      R_ACC:   r_next = reg_a;
      R_MEM:   r_next = dmem_rdata;
      default: r_next = '0;
    endcase

    case (pc_src)
      PC_INC:    pc_next_val = pc_inc;
      PC_TARGET: pc_next_val = target_addr;
      PC_MEM:    pc_next_val = dmem_rdata;
      default:   pc_next_val = '0;
    endcase

    if (sp_src == SP_INC) begin
      sp_next_val = sp_inc;
    end else begin
      sp_next_val = reg_mar;
    end

    case (mar_src)
      MAR_ZEXT:   mar_next_val = zext_imm;
      MAR_SP_OFF: mar_next_val = sp_off;
      MAR_SP_DEC: mar_next_val = sp_dec;
      MAR_SP_CUR: mar_next_val = reg_sp;
      default:    mar_next_val = '0;
    endcase

    if (wdata_src == WD_PC) begin
      dmem_wdata = reg_pc;
    end else begin
      dmem_wdata = reg_r_val;
    end
  end

  // --------------------------------------------------------------------------
  // Synchronous registers (active-high synchronous reset takes priority)
  // --------------------------------------------------------------------------
  always_ff @(posedge clk) begin
    if (rst) begin
      reg_a     <= '0;
      reg_x     <= '0;
      reg_y     <= '0;
      reg_pc    <= '0;
      reg_sp    <= SP_INIT;
      reg_ir    <= '0;
      reg_mar   <= '0;
      reg_flags <= '0;
    end else begin
      if (a_we) begin
        reg_a <= a_next;
      end
      if (r_we) begin
        if (ir_r) begin
          reg_y <= r_next;
        end else begin
          reg_x <= r_next;
        end
      end
      if (pc_we) begin
        reg_pc <= pc_next_val;
      end
      if (sp_we) begin
        reg_sp <= sp_next_val;
      end
      if (mar_we) begin
        reg_mar <= mar_next_val;
      end
      if (ir_we) begin
        reg_ir <= imem_rdata;
      end
      if (flags_we) begin
        reg_flags <= alu_flags;
      end
    end
  end

  // --------------------------------------------------------------------------
  // External memory addresses and read-only status/observation outputs
  // --------------------------------------------------------------------------
  assign imem_addr = reg_pc[ADDR_WIDTH-1:0];
  assign dmem_addr = reg_mar[ADDR_WIDTH-1:0];
  assign flags     = reg_flags;

  assign a_out   = reg_a;
  assign x_out   = reg_x;
  assign y_out   = reg_y;
  assign pc_out  = reg_pc;
  assign sp_out  = reg_sp;
  assign ir_out  = reg_ir;
  assign mar_out = reg_mar;

endmodule : datapath
