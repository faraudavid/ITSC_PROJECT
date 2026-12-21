// Exhaustive self-checking testbench for rtl/sign_ext_9to16.sv.
// Verifies all 512 possible 9-bit input values (0..511 -> -256..+255).

`timescale 1ns/1ps

module tb_sign_ext;
  import cpu_pkg::*;

  logic [IMM9_WIDTH-1:0] imm9;
  logic [DATA_WIDTH-1:0] sext_out;
  logic [DATA_WIDTH-1:0] expected;
  int                    pass_count;

  sign_ext_9to16 dut (
    .imm9     (imm9),
    .sext_out (sext_out)
  );

  initial begin
    pass_count = 0;

    for (int i = 0; i < 512; i++) begin
      imm9 = i[IMM9_WIDTH-1:0];
      if (i < 256) begin
        expected = i[DATA_WIDTH-1:0];
      end else begin
        expected = 16'hFF00 | i[DATA_WIDTH-1:0];
      end

      #1;
      if (sext_out !== expected) begin
        $fatal(1,
          "FAIL [sign_ext]: imm9=9'b%09b (0x%03h) | got=0x%04h | exp=0x%04h",
          imm9, imm9, sext_out, expected
        );
      end
      pass_count = pass_count + 1;
    end

    $display("PASS: tb_sign_ext (%0d/512 vectors passed)", pass_count);
    $finish;
  end

endmodule : tb_sign_ext
