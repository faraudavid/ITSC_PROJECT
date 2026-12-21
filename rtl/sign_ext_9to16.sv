// Combinational 9-bit to 16-bit sign extension unit.
// Replicates imm9[8] into the upper 7 bits (range -256..+255).

module sign_ext_9to16
  import cpu_pkg::*;
(
  input  logic [IMM9_WIDTH-1:0] imm9,
  output logic [DATA_WIDTH-1:0] sext_out
);

  assign sext_out = {{(DATA_WIDTH - IMM9_WIDTH){imm9[IMM9_WIDTH-1]}}, imm9};

endmodule : sign_ext_9to16
