// Purely combinational 16-bit ALU with {O, C, N, Z} flag generation.
// Implements all 17 flag-updating operations per docs/isa.md Section 4.2.
// CMP and TST output the corresponding SUB/AND result and flags; writeback
// suppression is handled by the Control Unit.

module alu
  import cpu_pkg::*;
(
  input  logic [DATA_WIDTH-1:0]  a,
  input  logic [DATA_WIDTH-1:0]  b,
  input  logic [SHAMT_WIDTH-1:0] shamt,
  input  alu_op_t                alu_op,
  output logic [DATA_WIDTH-1:0]  result,
  output logic [FLAG_WIDTH-1:0]  flags
);

  localparam logic [DATA_WIDTH-1:0] INT16_MIN = 16'h8000;
  localparam logic [DATA_WIDTH-1:0] NEG_ONE   = 16'hFFFF;

  logic [DATA_WIDTH:0]            tmp17;
  logic signed [DATA_WIDTH-1:0]   a_s;
  logic signed [DATA_WIDTH-1:0]   b_s;
  logic signed [2*DATA_WIDTH-1:0] prod32;
  logic signed [DATA_WIDTH-1:0]   div_q;
  logic signed [DATA_WIDTH-1:0]   mod_r;
  logic [SHAMT_WIDTH:0]           rot_comp;
  logic [SHAMT_WIDTH-1:0]         lsr_idx;

  logic flag_z;
  logic flag_n;
  logic flag_c;
  logic flag_o;

  always_comb begin
    // Defaults to prevent latches and ensure deterministic outputs
    result   = '0;
    tmp17    = '0;
    a_s      = $signed(a);
    b_s      = $signed(b);
    prod32   = '0;
    div_q    = '0;
    mod_r    = '0;
    rot_comp = {1'b0, 4'd0};
    lsr_idx  = '0;
    flag_z   = 1'b0;
    flag_n   = 1'b0;
    flag_c   = 1'b0;
    flag_o   = 1'b0;

    case (alu_op)
      ALU_ADD: begin
        tmp17  = {1'b0, a} + {1'b0, b};
        result = tmp17[DATA_WIDTH-1:0];
        flag_z = (result == '0);
        flag_n = result[DATA_WIDTH-1];
        flag_c = tmp17[DATA_WIDTH];
        flag_o = (a[DATA_WIDTH-1] == b[DATA_WIDTH-1]) &&
                 (result[DATA_WIDTH-1] != a[DATA_WIDTH-1]);
      end

      ALU_SUB,
      ALU_CMP: begin
        // Borrow convention: C = 1 when unsigned(a) < unsigned(b)
        tmp17  = {1'b0, a} - {1'b0, b};
        result = tmp17[DATA_WIDTH-1:0];
        flag_z = (result == '0);
        flag_n = result[DATA_WIDTH-1];
        flag_c = tmp17[DATA_WIDTH];
        flag_o = (a[DATA_WIDTH-1] != b[DATA_WIDTH-1]) &&
                 (result[DATA_WIDTH-1] != a[DATA_WIDTH-1]);
      end

      ALU_INC: begin
        tmp17  = {1'b0, a} + 17'd1;
        result = tmp17[DATA_WIDTH-1:0];
        flag_z = (result == '0);
        flag_n = result[DATA_WIDTH-1];
        flag_c = (a == 16'hFFFF);
        flag_o = (a == 16'h7FFF);
      end

      ALU_DEC: begin
        // Borrow convention: C = 1 when a == 0
        tmp17  = {1'b0, a} - 17'd1;
        result = tmp17[DATA_WIDTH-1:0];
        flag_z = (result == '0);
        flag_n = result[DATA_WIDTH-1];
        flag_c = (a == 16'h0000);
        flag_o = (a == INT16_MIN);
      end

      ALU_MUL: begin
        prod32 = a_s * b_s;
        result = prod32[DATA_WIDTH-1:0];
        flag_z = (result == '0);
        flag_n = result[DATA_WIDTH-1];
        flag_c = 1'b0;
        flag_o = (prod32 != {{DATA_WIDTH{result[DATA_WIDTH-1]}}, result});
      end

      ALU_DIV: begin
        if (b == 16'h0000) begin
          result = 16'h0000;
          flag_z = 1'b1;
          flag_n = 1'b0;
          flag_c = 1'b0;
          flag_o = 1'b1;
        end else if ((a == INT16_MIN) && (b == NEG_ONE)) begin
          result = INT16_MIN;
          flag_z = 1'b0;
          flag_n = 1'b1;
          flag_c = 1'b0;
          flag_o = 1'b1;
        end else begin
          div_q  = a_s / b_s;
          result = div_q[DATA_WIDTH-1:0];
          flag_z = (result == '0);
          flag_n = result[DATA_WIDTH-1];
          flag_c = 1'b0;
          flag_o = 1'b0;
        end
      end

      ALU_MOD: begin
        if (b == 16'h0000) begin
          result = 16'h0000;
          flag_z = 1'b1;
          flag_n = 1'b0;
          flag_c = 1'b0;
          flag_o = 1'b1;
        end else if ((a == INT16_MIN) && (b == NEG_ONE)) begin
          result = 16'h0000;
          flag_z = 1'b1;
          flag_n = 1'b0;
          flag_c = 1'b0;
          flag_o = 1'b0;
        end else begin
          mod_r  = a_s % b_s;
          result = mod_r[DATA_WIDTH-1:0];
          flag_z = (result == '0);
          flag_n = result[DATA_WIDTH-1];
          flag_c = 1'b0;
          flag_o = 1'b0;
        end
      end

      ALU_AND,
      ALU_TST: begin
        result = a & b;
        flag_z = (result == '0);
        flag_n = result[DATA_WIDTH-1];
        flag_c = 1'b0;
        flag_o = 1'b0;
      end

      ALU_OR: begin
        result = a | b;
        flag_z = (result == '0);
        flag_n = result[DATA_WIDTH-1];
        flag_c = 1'b0;
        flag_o = 1'b0;
      end

      ALU_XOR: begin
        result = a ^ b;
        flag_z = (result == '0);
        flag_n = result[DATA_WIDTH-1];
        flag_c = 1'b0;
        flag_o = 1'b0;
      end

      ALU_NOT: begin
        result = ~a;
        flag_z = (result == '0);
        flag_n = result[DATA_WIDTH-1];
        flag_c = 1'b0;
        flag_o = 1'b0;
      end

      ALU_LSL: begin
        if (shamt == 4'd0) begin
          result = a;
          flag_c = 1'b0;
        end else begin
          rot_comp = 5'd16 - {1'b0, shamt};
          result   = a << shamt;
          flag_c   = a[rot_comp[SHAMT_WIDTH-1:0]];
        end
        flag_z = (result == '0);
        flag_n = result[DATA_WIDTH-1];
        flag_o = 1'b0;
      end

      ALU_LSR: begin
        if (shamt == 4'd0) begin
          result = a;
          flag_c = 1'b0;
        end else begin
          lsr_idx = shamt - 4'd1;
          result  = a >> shamt;
          flag_c  = a[lsr_idx];
        end
        flag_z = (result == '0);
        flag_n = result[DATA_WIDTH-1];
        flag_o = 1'b0;
      end

      ALU_RSL: begin
        if (shamt == 4'd0) begin
          result = a;
          flag_c = 1'b0;
        end else begin
          rot_comp = 5'd16 - {1'b0, shamt};
          result   = (a << shamt) | (a >> rot_comp);
          flag_c   = result[0];
        end
        flag_z = (result == '0);
        flag_n = result[DATA_WIDTH-1];
        flag_o = 1'b0;
      end

      ALU_RSR: begin
        if (shamt == 4'd0) begin
          result = a;
          flag_c = 1'b0;
        end else begin
          rot_comp = 5'd16 - {1'b0, shamt};
          result   = (a >> shamt) | (a << rot_comp);
          flag_c   = result[DATA_WIDTH-1];
        end
        flag_z = (result == '0);
        flag_n = result[DATA_WIDTH-1];
        flag_o = 1'b0;
      end

      default: begin
        result = '0;
        flag_z = 1'b0;
        flag_n = 1'b0;
        flag_c = 1'b0;
        flag_o = 1'b0;
      end
    endcase

    flags = '0;
    flags[FLAG_O] = flag_o;
    flags[FLAG_C] = flag_c;
    flags[FLAG_N] = flag_n;
    flags[FLAG_Z] = flag_z;
  end

endmodule : alu
