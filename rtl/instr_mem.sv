// 1024 x 16-bit synchronous-read Instruction Memory (IMEM).
// Read-only during normal processor execution.
// Contents are preserved across reset; the Control Unit suppresses `re`
// while rst is asserted (see docs/isa.md and docs/architecture.md).

module instr_mem
  import cpu_pkg::*;
#(
  parameter string INIT_FILE = ""
) (
  input  logic                  clk,
  input  logic                  re,
  input  logic [ADDR_WIDTH-1:0] addr,
  output logic [DATA_WIDTH-1:0] rdata
);

  logic [DATA_WIDTH-1:0] mem [0:MEM_DEPTH-1];

  // Optional hexadecimal initialization image.
  generate
    if (INIT_FILE != "") begin : gen_init
      initial begin
        $readmemh(INIT_FILE, mem);
      end
    end
  endgenerate

  // Single synchronous read port: update rdata only when read enable is high.
  always_ff @(posedge clk) begin
    if (re) begin
      rdata <= mem[addr];
    end
  end

endmodule : instr_mem
