// 1024 x 16-bit single-port synchronous read/write Data Memory (DMEM).
// Address map (enforced by datapath and Control Unit, not inside this module):
//   0..511    (0x000..0x1FF): General data storage
//   512..1023 (0x200..0x3FF): Stack storage
//
// Contents are preserved across reset; the Control Unit suppresses `we`
// while rst is asserted (see docs/isa.md and docs/architecture.md).

module data_mem
  import cpu_pkg::*;
#(
  parameter string INIT_FILE = ""
) (
  input  logic                  clk,
  input  logic                  we,
  input  logic [ADDR_WIDTH-1:0] addr,
  input  logic [DATA_WIDTH-1:0] wdata,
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

  // Single synchronous read/write port: write when we is active, else read.
  // Read and write never occur simultaneously.
  always_ff @(posedge clk) begin
    if (we) begin
      mem[addr] <= wdata;
    end else begin
      rdata <= mem[addr];
    end
  end

endmodule : data_mem
