// Self-checking unit testbench for rtl/alu.sv.
// Verifies all 17 ALU operations, result values, and {O, C, N, Z} flags,
// including signed/unsigned edge cases and shift/rotate counts 0, 1, and 15.

`timescale 1ns/1ps

module tb_alu;
  import cpu_pkg::*;

  logic [DATA_WIDTH-1:0]  a;
  logic [DATA_WIDTH-1:0]  b;
  logic [SHAMT_WIDTH-1:0] shamt;
  alu_op_t                alu_op;
  logic [DATA_WIDTH-1:0]  result;
  logic [FLAG_WIDTH-1:0]  flags;

  int pass_count;

  alu dut (
    .a      (a),
    .b      (b),
    .shamt  (shamt),
    .alu_op (alu_op),
    .result (result),
    .flags  (flags)
  );

  // Helper task: drives inputs, waits #1 for combinational settle, checks
  // result and all four flags packed as {O, C, N, Z}.
  task automatic check_alu(
    input string                  label,
    input alu_op_t                op,
    input logic [DATA_WIDTH-1:0]  in_a,
    input logic [DATA_WIDTH-1:0]  in_b,
    input logic [SHAMT_WIDTH-1:0] in_shamt,
    input logic [DATA_WIDTH-1:0]  exp_result,
    input logic [FLAG_WIDTH-1:0]  exp_flags   // {O, C, N, Z}
  );
    begin
      alu_op = op;
      a      = in_a;
      b      = in_b;
      shamt  = in_shamt;
      #1;
      if ((result !== exp_result) || (flags !== exp_flags)) begin
        $fatal(1,
          "FAIL [%s]: op=%0d a=0x%04h b=0x%04h shamt=%0d | got res=0x%04h flags(OCNZ)=%04b | exp res=0x%04h flags(OCNZ)=%04b",
          label, op, in_a, in_b, in_shamt, result, flags, exp_result, exp_flags
        );
      end
      pass_count = pass_count + 1;
    end
  endtask

  initial begin
    pass_count = 0;
    a          = '0;
    b          = '0;
    shamt      = '0;
    alu_op     = ALU_ADD;

    // ------------------------------------------------------------------------
    // ADD: flags = {O, C, N, Z}
    // ------------------------------------------------------------------------
    check_alu("ADD zero+zero",         ALU_ADD, 16'h0000, 16'h0000, 4'd0, 16'h0000, 4'b0001);
    check_alu("ADD positive",          ALU_ADD, 16'h0005, 16'h0007, 4'd0, 16'h000C, 4'b0000);
    check_alu("ADD carry+zero",        ALU_ADD, 16'hFFFF, 16'h0001, 4'd0, 16'h0000, 4'b0101);
    check_alu("ADD neg+neg carry",     ALU_ADD, 16'hFFFF, 16'hFFFF, 4'd0, 16'hFFFE, 4'b0110);
    check_alu("ADD pos overflow",      ALU_ADD, 16'h7FFF, 16'h0001, 4'd0, 16'h8000, 4'b1010);
    check_alu("ADD pos overflow 4000", ALU_ADD, 16'h4000, 16'h4000, 4'd0, 16'h8000, 4'b1010);
    check_alu("ADD neg overflow+C+Z",  ALU_ADD, 16'h8000, 16'h8000, 4'd0, 16'h0000, 4'b1101);

    // ------------------------------------------------------------------------
    // SUB (borrow convention: C=1 when unsigned(a) < unsigned(b))
    // ------------------------------------------------------------------------
    check_alu("SUB equal -> zero",     ALU_SUB, 16'h000A, 16'h000A, 4'd0, 16'h0000, 4'b0001);
    check_alu("SUB positive",          ALU_SUB, 16'h000A, 16'h0003, 4'd0, 16'h0007, 4'b0000);
    check_alu("SUB 0-1 borrow+neg",    ALU_SUB, 16'h0000, 16'h0001, 4'd0, 16'hFFFF, 4'b0110);
    check_alu("SUB 3-7 borrow+neg",    ALU_SUB, 16'h0003, 16'h0007, 4'd0, 16'hFFFC, 4'b0110);
    check_alu("SUB neg overflow no B", ALU_SUB, 16'h8000, 16'h0001, 4'd0, 16'h7FFF, 4'b1000);
    check_alu("SUB pos ovf + borrow",  ALU_SUB, 16'h7FFF, 16'hFFFF, 4'd0, 16'h8000, 4'b1110);
    check_alu("SUB -1 - (-32768)",     ALU_SUB, 16'hFFFF, 16'h8000, 4'd0, 16'h7FFF, 4'b0000);

    // ------------------------------------------------------------------------
    // MUL (signed 16x16 -> low 16; C=0; O=1 if outside [-32768, 32767])
    // ------------------------------------------------------------------------
    check_alu("MUL zero",              ALU_MUL, 16'h0000, 16'h1234, 4'd0, 16'h0000, 4'b0001);
    check_alu("MUL pos*pos",           ALU_MUL, 16'h0006, 16'h0007, 4'd0, 16'h002A, 4'b0000);
    check_alu("MUL neg*pos",           ALU_MUL, 16'hFFFA, 16'h0007, 4'd0, 16'hFFD6, 4'b0010);
    check_alu("MUL -1*1",              ALU_MUL, 16'hFFFF, 16'h0001, 4'd0, 16'hFFFF, 4'b0010);
    check_alu("MUL neg*neg",           ALU_MUL, 16'hFFFA, 16'hFFF9, 4'd0, 16'h002A, 4'b0000);
    check_alu("MUL -32768*1 fits",     ALU_MUL, 16'h8000, 16'h0001, 4'd0, 16'h8000, 4'b0010);
    check_alu("MUL 181*181 fits",      ALU_MUL, 16'h00B5, 16'h00B5, 4'd0, 16'h7FF9, 4'b0000);
    check_alu("MUL 182*182 overflow",  ALU_MUL, 16'h00B6, 16'h00B6, 4'd0, 16'h8164, 4'b1010);
    check_alu("MUL 200*200 overflow",  ALU_MUL, 16'h00C8, 16'h00C8, 4'd0, 16'h9C40, 4'b1010);
    check_alu("MUL -32768*-1 ovf",     ALU_MUL, 16'h8000, 16'hFFFF, 4'd0, 16'h8000, 4'b1010);
    check_alu("MUL -32768*-32768 ovf", ALU_MUL, 16'h8000, 16'h8000, 4'd0, 16'h0000, 4'b1001);

    // ------------------------------------------------------------------------
    // DIV (signed, truncate toward zero; div0 -> 0, O=1, Z=1; -32768/-1 -> 0x8000, O=1, N=1)
    // ------------------------------------------------------------------------
    check_alu("DIV 7/3",               ALU_DIV, 16'h0007, 16'h0003, 4'd0, 16'h0002, 4'b0000);
    check_alu("DIV -7/3",              ALU_DIV, 16'hFFF9, 16'h0003, 4'd0, 16'hFFFE, 4'b0010);
    check_alu("DIV 7/-3",              ALU_DIV, 16'h0007, 16'hFFFD, 4'd0, 16'hFFFE, 4'b0010);
    check_alu("DIV -7/-3",             ALU_DIV, 16'hFFF9, 16'hFFFD, 4'd0, 16'h0002, 4'b0000);
    check_alu("DIV 0/5",               ALU_DIV, 16'h0000, 16'h0005, 4'd0, 16'h0000, 4'b0001);
    check_alu("DIV 2/5 -> zero",       ALU_DIV, 16'h0002, 16'h0005, 4'd0, 16'h0000, 4'b0001);
    check_alu("DIV -32768/2",          ALU_DIV, 16'h8000, 16'h0002, 4'd0, 16'hC000, 4'b0010);
    check_alu("DIV by zero (nonzero)", ALU_DIV, 16'h1234, 16'h0000, 4'd0, 16'h0000, 4'b1001);
    check_alu("DIV by zero (zero)",    ALU_DIV, 16'h0000, 16'h0000, 4'd0, 16'h0000, 4'b1001);
    check_alu("DIV -32768/-1 ovf",     ALU_DIV, 16'h8000, 16'hFFFF, 4'd0, 16'h8000, 4'b1010);

    // ------------------------------------------------------------------------
    // MOD (signed, dividend sign; mod0 -> 0, O=1, Z=1; -32768%-1 -> 0, O=0, Z=1)
    // ------------------------------------------------------------------------
    check_alu("MOD 7%3",               ALU_MOD, 16'h0007, 16'h0003, 4'd0, 16'h0001, 4'b0000);
    check_alu("MOD -7%3",              ALU_MOD, 16'hFFF9, 16'h0003, 4'd0, 16'hFFFF, 4'b0010);
    check_alu("MOD 7%-3",              ALU_MOD, 16'h0007, 16'hFFFD, 4'd0, 16'h0001, 4'b0000);
    check_alu("MOD -7%-3",             ALU_MOD, 16'hFFF9, 16'hFFFD, 4'd0, 16'hFFFF, 4'b0010);
    check_alu("MOD 9%3 -> zero",       ALU_MOD, 16'h0009, 16'h0003, 4'd0, 16'h0000, 4'b0001);
    check_alu("MOD -9%3 -> zero",      ALU_MOD, 16'hFFF7, 16'h0003, 4'd0, 16'h0000, 4'b0001);
    check_alu("MOD by zero (nonzero)", ALU_MOD, 16'h1234, 16'h0000, 4'd0, 16'h0000, 4'b1001);
    check_alu("MOD by zero (zero)",    ALU_MOD, 16'h0000, 16'h0000, 4'd0, 16'h0000, 4'b1001);
    check_alu("MOD -32768%-1",         ALU_MOD, 16'h8000, 16'hFFFF, 4'd0, 16'h0000, 4'b0001);

    // ------------------------------------------------------------------------
    // INC / DEC
    // ------------------------------------------------------------------------
    check_alu("INC 0 -> 1",            ALU_INC, 16'h0000, 16'h1234, 4'd0, 16'h0001, 4'b0000);
    check_alu("INC 7FFF -> 8000 ovf",  ALU_INC, 16'h7FFF, 16'h1234, 4'd0, 16'h8000, 4'b1010);
    check_alu("INC FFFF -> 0 C+Z",     ALU_INC, 16'hFFFF, 16'h1234, 4'd0, 16'h0000, 4'b0101);
    check_alu("INC FFFE -> FFFF neg",  ALU_INC, 16'hFFFE, 16'h1234, 4'd0, 16'hFFFF, 4'b0010);

    check_alu("DEC 1 -> 0 Z",          ALU_DEC, 16'h0001, 16'h1234, 4'd0, 16'h0000, 4'b0001);
    check_alu("DEC 0 -> FFFF B+N",     ALU_DEC, 16'h0000, 16'h1234, 4'd0, 16'hFFFF, 4'b0110);
    check_alu("DEC 8000 -> 7FFF ovf",  ALU_DEC, 16'h8000, 16'h1234, 4'd0, 16'h7FFF, 4'b1000);
    check_alu("DEC 5 -> 4",            ALU_DEC, 16'h0005, 16'h1234, 4'd0, 16'h0004, 4'b0000);

    // ------------------------------------------------------------------------
    // AND / OR / XOR / NOT
    // ------------------------------------------------------------------------
    check_alu("AND zero",              ALU_AND, 16'hF0F0, 16'h0F0F, 4'd0, 16'h0000, 4'b0001);
    check_alu("AND negative",          ALU_AND, 16'hF0AA, 16'h80F0, 4'd0, 16'h80A0, 4'b0010);
    check_alu("AND positive",          ALU_AND, 16'h1234, 16'h0FF0, 4'd0, 16'h0230, 4'b0000);

    check_alu("OR zero",               ALU_OR,  16'h0000, 16'h0000, 4'd0, 16'h0000, 4'b0001);
    check_alu("OR negative",           ALU_OR,  16'h8000, 16'h0001, 4'd0, 16'h8001, 4'b0010);
    check_alu("OR positive",           ALU_OR,  16'h1200, 16'h0034, 4'd0, 16'h1234, 4'b0000);

    check_alu("XOR zero",              ALU_XOR, 16'hABCD, 16'hABCD, 4'd0, 16'h0000, 4'b0001);
    check_alu("XOR negative",          ALU_XOR, 16'hF0F0, 16'h0F0F, 4'd0, 16'hFFFF, 4'b0010);
    check_alu("XOR positive",          ALU_XOR, 16'h1234, 16'h0230, 4'd0, 16'h1004, 4'b0000);

    check_alu("NOT FFFF -> zero",      ALU_NOT, 16'hFFFF, 16'h5555, 4'd0, 16'h0000, 4'b0001);
    check_alu("NOT 0000 -> FFFF neg",  ALU_NOT, 16'h0000, 16'h5555, 4'd0, 16'hFFFF, 4'b0010);
    check_alu("NOT 8001 -> 7FFE pos",  ALU_NOT, 16'h8001, 16'h5555, 4'd0, 16'h7FFE, 4'b0000);

    // ------------------------------------------------------------------------
    // CMP (same result & flags as SUB) / TST (same result & flags as AND)
    // ------------------------------------------------------------------------
    check_alu("CMP equal",             ALU_CMP, 16'h0005, 16'h0005, 4'd0, 16'h0000, 4'b0001);
    check_alu("CMP borrow+neg",        ALU_CMP, 16'h0003, 16'h0007, 4'd0, 16'hFFFC, 4'b0110);
    check_alu("CMP neg ovf no borrow", ALU_CMP, 16'h8000, 16'h0001, 4'd0, 16'h7FFF, 4'b1000);
    check_alu("CMP pos ovf + borrow",  ALU_CMP, 16'h7FFF, 16'hFFFF, 4'd0, 16'h8000, 4'b1110);

    check_alu("TST zero",              ALU_TST, 16'h0F0F, 16'hF0F0, 4'd0, 16'h0000, 4'b0001);
    check_alu("TST negative",          ALU_TST, 16'h8001, 16'h8000, 4'd0, 16'h8000, 4'b0010);
    check_alu("TST positive",          ALU_TST, 16'h00F0, 16'h0030, 4'd0, 16'h0030, 4'b0000);

    // ------------------------------------------------------------------------
    // LSL: counts 0, 1, 15 (C = a[16 - s] for s > 0, 0 for s == 0; O = 0)
    // ------------------------------------------------------------------------
    check_alu("LSL s=0 neg",           ALU_LSL, 16'h8001, 16'h0000, 4'd0,  16'h8001, 4'b0010);
    check_alu("LSL s=0 zero",          ALU_LSL, 16'h0000, 16'h0000, 4'd0,  16'h0000, 4'b0001);
    check_alu("LSL s=1 C=1",           ALU_LSL, 16'h8001, 16'h0000, 4'd1,  16'h0002, 4'b0100);
    check_alu("LSL s=1 C=0 N=1",       ALU_LSL, 16'h4001, 16'h0000, 4'd1,  16'h8002, 4'b0010);
    check_alu("LSL s=1 C=1 Z=1",       ALU_LSL, 16'h8000, 16'h0000, 4'd1,  16'h0000, 4'b0101);
    check_alu("LSL s=15 C=1 N=1",      ALU_LSL, 16'h0003, 16'h0000, 4'd15, 16'h8000, 4'b0110);
    check_alu("LSL s=15 C=0 N=1",      ALU_LSL, 16'h0001, 16'h0000, 4'd15, 16'h8000, 4'b0010);
    check_alu("LSL s=15 C=1 Z=1",      ALU_LSL, 16'h0002, 16'h0000, 4'd15, 16'h0000, 4'b0101);

    // ------------------------------------------------------------------------
    // LSR: counts 0, 1, 15 (C = a[s - 1] for s > 0, 0 for s == 0; O = 0)
    // ------------------------------------------------------------------------
    check_alu("LSR s=0 neg",           ALU_LSR, 16'h8001, 16'h0000, 4'd0,  16'h8001, 4'b0010);
    check_alu("LSR s=0 zero",          ALU_LSR, 16'h0000, 16'h0000, 4'd0,  16'h0000, 4'b0001);
    check_alu("LSR s=1 C=1",           ALU_LSR, 16'h8001, 16'h0000, 4'd1,  16'h4000, 4'b0100);
    check_alu("LSR s=1 C=0",           ALU_LSR, 16'h8000, 16'h0000, 4'd1,  16'h4000, 4'b0000);
    check_alu("LSR s=1 C=1 Z=1",       ALU_LSR, 16'h0001, 16'h0000, 4'd1,  16'h0000, 4'b0101);
    check_alu("LSR s=15 C=1",          ALU_LSR, 16'hC000, 16'h0000, 4'd15, 16'h0001, 4'b0100);
    check_alu("LSR s=15 C=0",          ALU_LSR, 16'h8000, 16'h0000, 4'd15, 16'h0001, 4'b0000);
    check_alu("LSR s=15 C=1 Z=1",      ALU_LSR, 16'h4000, 16'h0000, 4'd15, 16'h0000, 4'b0101);

    // ------------------------------------------------------------------------
    // RSL: pure 16-bit rotate left; counts 0, 1, 15 (C = res[0] for s > 0)
    // ------------------------------------------------------------------------
    check_alu("RSL s=0 neg",           ALU_RSL, 16'h8001, 16'h0000, 4'd0,  16'h8001, 4'b0010);
    check_alu("RSL s=0 zero",          ALU_RSL, 16'h0000, 16'h0000, 4'd0,  16'h0000, 4'b0001);
    check_alu("RSL s=1 C=1",           ALU_RSL, 16'h8001, 16'h0000, 4'd1,  16'h0003, 4'b0100);
    check_alu("RSL s=1 C=0 N=1",       ALU_RSL, 16'h4001, 16'h0000, 4'd1,  16'h8002, 4'b0010);
    check_alu("RSL s=15 C=1 N=1",      ALU_RSL, 16'h0003, 16'h0000, 4'd15, 16'h8001, 4'b0110);
    check_alu("RSL s=15 C=0 N=1",      ALU_RSL, 16'h0001, 16'h0000, 4'd15, 16'h8000, 4'b0010);
    check_alu("RSL s=15 zero",         ALU_RSL, 16'h0000, 16'h0000, 4'd15, 16'h0000, 4'b0001);

    // ------------------------------------------------------------------------
    // RSR: pure 16-bit rotate right; counts 0, 1, 15 (C = res[15] for s > 0)
    // ------------------------------------------------------------------------
    check_alu("RSR s=0 neg",           ALU_RSR, 16'h8001, 16'h0000, 4'd0,  16'h8001, 4'b0010);
    check_alu("RSR s=0 zero",          ALU_RSR, 16'h0000, 16'h0000, 4'd0,  16'h0000, 4'b0001);
    check_alu("RSR s=1 C=1 N=1",       ALU_RSR, 16'h8001, 16'h0000, 4'd1,  16'hC000, 4'b0110);
    check_alu("RSR s=1 C=0",           ALU_RSR, 16'h8000, 16'h0000, 4'd1,  16'h4000, 4'b0000);
    check_alu("RSR s=15 C=1 N=1",      ALU_RSR, 16'hC000, 16'h0000, 4'd15, 16'h8001, 4'b0110);
    check_alu("RSR s=15 C=0",          ALU_RSR, 16'h8000, 16'h0000, 4'd15, 16'h0001, 4'b0000);
    check_alu("RSR s=15 zero",         ALU_RSR, 16'h0000, 16'h0000, 4'd15, 16'h0000, 4'b0001);

    $display("PASS: tb_alu (%0d/%0d checks passed)", pass_count, pass_count);
    $finish;
  end

endmodule : tb_alu
