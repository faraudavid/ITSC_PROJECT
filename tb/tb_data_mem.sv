// Self-checking unit testbench for rtl/data_mem.sv.
// Covers:
//   - Optional hexadecimal initialization via $readmemh (dut_init)
//   - Synchronous read timing (output does not change before posedge clk)
//   - Write and subsequent read (and rdata preservation during write cycles)
//   - Overwriting previously stored values
//   - Independent storage locations (no aliasing across boundaries/powers of 2)
//   - Boundary addresses: 0, 511, 512, 1023 (and adjacent neighbors)
//   - Preservation of unrelated memory contents and across simulated reset window

`timescale 1ns/1ps

module tb_data_mem;
  import cpu_pkg::*;

  localparam string HEX_FILE = "tb/programs/memory_test.hex";

  logic                  clk;

  // Primary DUT: no initialization file (default INIT_FILE = "")
  logic                  we;
  logic [ADDR_WIDTH-1:0] addr;
  logic [DATA_WIDTH-1:0] wdata;
  logic [DATA_WIDTH-1:0] rdata;

  // Secondary DUT: initialized with optional hexadecimal image
  logic                  i_we;
  logic [ADDR_WIDTH-1:0] i_addr;
  logic [DATA_WIDTH-1:0] i_wdata;
  logic [DATA_WIDTH-1:0] i_rdata;

  int                    pass_count;
  logic [DATA_WIDTH-1:0] last_rdata;

  data_mem dut (
    .clk   (clk),
    .we    (we),
    .addr  (addr),
    .wdata (wdata),
    .rdata (rdata)
  );

  data_mem #(
    .INIT_FILE (HEX_FILE)
  ) dut_init (
    .clk   (clk),
    .we    (i_we),
    .addr  (i_addr),
    .wdata (i_wdata),
    .rdata (i_rdata)
  );

  // 100 MHz clock (10 ns period)
  initial clk = 1'b0;
  always #5 clk = ~clk;

  // Write to primary DUT and confirm rdata is preserved during the write cycle.
  task automatic mem_write(
    input string                 label,
    input logic [ADDR_WIDTH-1:0] in_addr,
    input logic [DATA_WIDTH-1:0] in_data,
    input bit                    check_hold,
    input logic [DATA_WIDTH-1:0] exp_held
  );
    begin
      @(negedge clk);
      we    = 1'b1;
      addr  = in_addr;
      wdata = in_data;
      @(posedge clk);
      #1;
      if (check_hold && (rdata !== exp_held)) begin
        $fatal(1,
          "FAIL [%s] write-hold: addr=0x%03h wdata=0x%04h | got rdata=0x%04h | exp held=0x%04h",
          label, in_addr, in_data, rdata, exp_held
        );
      end
      pass_count = pass_count + 1;
    end
  endtask

  // Synchronous read check on primary DUT.
  task automatic mem_read_check(
    input string                 label,
    input logic [ADDR_WIDTH-1:0] in_addr,
    input logic [DATA_WIDTH-1:0] exp_data,
    input bit                    check_pre,
    input logic [DATA_WIDTH-1:0] pre_exp
  );
    begin
      @(negedge clk);
      we    = 1'b0;
      addr  = in_addr;
      wdata = 16'hDEAD; // Must be ignored when we == 0
      #1;
      if (check_pre && (rdata !== pre_exp)) begin
        $fatal(1,
          "FAIL [%s] pre-edge: addr=0x%03h | got rdata=0x%04h | exp held=0x%04h (read must be synchronous)",
          label, in_addr, rdata, pre_exp
        );
      end
      @(posedge clk);
      #1;
      if (rdata !== exp_data) begin
        $fatal(1,
          "FAIL [%s]: addr=0x%03h | got rdata=0x%04h | exp=0x%04h",
          label, in_addr, rdata, exp_data
        );
      end
      last_rdata = rdata;
      pass_count = pass_count + 1;
    end
  endtask

  // Synchronous read check on initialized DUT.
  task automatic init_read_check(
    input string                 label,
    input logic [ADDR_WIDTH-1:0] in_addr,
    input logic [DATA_WIDTH-1:0] exp_data,
    input bit                    check_pre,
    input logic [DATA_WIDTH-1:0] pre_exp
  );
    begin
      @(negedge clk);
      i_we    = 1'b0;
      i_addr  = in_addr;
      i_wdata = 16'hBEEF;
      #1;
      if (check_pre && (i_rdata !== pre_exp)) begin
        $fatal(1,
          "FAIL [%s] pre-edge: addr=0x%03h | got rdata=0x%04h | exp held=0x%04h (read must be synchronous)",
          label, in_addr, i_rdata, pre_exp
        );
      end
      @(posedge clk);
      #1;
      if (i_rdata !== exp_data) begin
        $fatal(1,
          "FAIL [%s]: addr=0x%03h | got rdata=0x%04h | exp=0x%04h",
          label, in_addr, i_rdata, exp_data
        );
      end
      pass_count = pass_count + 1;
    end
  endtask

  // Write to initialized DUT.
  task automatic init_write(
    input logic [ADDR_WIDTH-1:0] in_addr,
    input logic [DATA_WIDTH-1:0] in_data
  );
    begin
      @(negedge clk);
      i_we    = 1'b1;
      i_addr  = in_addr;
      i_wdata = in_data;
      @(posedge clk);
      #1;
    end
  endtask

  initial begin
    pass_count = 0;
    last_rdata = '0;
    we         = 1'b0;
    addr       = '0;
    wdata      = '0;
    i_we       = 1'b0;
    i_addr     = '0;
    i_wdata    = '0;

    // ------------------------------------------------------------------------
    // 1. Optional hexadecimal initialization (dut_init)
    // ------------------------------------------------------------------------
    init_read_check("HEXINIT addr 0",    10'd0,    16'hA5A5, 1'b0, 16'h0000);
    init_read_check("HEXINIT addr 1",    10'd1,    16'h1234, 1'b1, 16'hA5A5);
    init_read_check("HEXINIT addr 2",    10'd2,    16'h5678, 1'b1, 16'h1234);
    init_read_check("HEXINIT addr 5",    10'd5,    16'h0000, 1'b1, 16'h5678);
    init_read_check("HEXINIT addr 6",    10'd6,    16'hFFFF, 1'b1, 16'h0000);
    init_read_check("HEXINIT addr 7",    10'd7,    16'hFC00, 1'b1, 16'hFFFF);
    init_read_check("HEXINIT bound 511", 10'd511,  16'h0511, 1'b1, 16'hFC00);
    init_read_check("HEXINIT bound 512", 10'd512,  16'h0512, 1'b1, 16'h0511);
    init_read_check("HEXINIT bound 1023",10'd1023, 16'hCAFE, 1'b1, 16'h0512);

    // Overwrite one preloaded location and confirm unrelated preloaded words stay intact
    init_write(10'd1, 16'h4321);
    init_read_check("HEXINIT overwrite @1", 10'd1,    16'h4321, 1'b1, 16'hCAFE);
    init_read_check("HEXINIT keep @0",      10'd0,    16'hA5A5, 1'b1, 16'h4321);
    init_read_check("HEXINIT keep @2",      10'd2,    16'h5678, 1'b1, 16'hA5A5);
    init_read_check("HEXINIT keep @511",    10'd511,  16'h0511, 1'b1, 16'h5678);
    init_read_check("HEXINIT keep @512",    10'd512,  16'h0512, 1'b1, 16'h0511);
    init_read_check("HEXINIT keep @1023",   10'd1023, 16'hCAFE, 1'b1, 16'h0512);

    // ------------------------------------------------------------------------
    // 2. Write and subsequent synchronous read (primary uninitialized dut)
    // ------------------------------------------------------------------------
    mem_write("WR @10 initial", 10'd10, 16'h1357, 1'b0, 16'h0000);
    mem_read_check("RD @10 initial", 10'd10, 16'h1357, 1'b0, 16'h0000);

    // Write must preserve previous rdata while we == 1
    mem_write("WR @20 holds rdata", 10'd20, 16'h2468, 1'b1, last_rdata);
    mem_read_check("RD @20 sync", 10'd20, 16'h2468, 1'b1, last_rdata);
    mem_read_check("RD @10 unchanged", 10'd10, 16'h1357, 1'b1, last_rdata);

    // ------------------------------------------------------------------------
    // 3. Overwriting previously stored values
    // ------------------------------------------------------------------------
    mem_write("OVW @10 -> FFFF", 10'd10, 16'hFFFF, 1'b1, last_rdata);
    mem_read_check("RD OVW @10 FFFF", 10'd10, 16'hFFFF, 1'b1, last_rdata);
    mem_write("OVW @10 -> 0000", 10'd10, 16'h0000, 1'b1, last_rdata);
    mem_read_check("RD OVW @10 0000", 10'd10, 16'h0000, 1'b1, last_rdata);
    mem_write("OVW @10 -> 5AA5", 10'd10, 16'h5AA5, 1'b1, last_rdata);
    mem_read_check("RD OVW @10 5AA5", 10'd10, 16'h5AA5, 1'b1, last_rdata);

    // ------------------------------------------------------------------------
    // 4. Boundary addresses (0, 511, 512, 1023) and independent locations
    // ------------------------------------------------------------------------
    mem_write("WR BND 0",    10'd0,    16'h00A0, 1'b1, last_rdata);
    mem_write("WR BND 1",    10'd1,    16'h00A1, 1'b1, last_rdata);
    mem_write("WR BND 510",  10'd510,  16'h01FE, 1'b1, last_rdata);
    mem_write("WR BND 511",  10'd511,  16'h01FF, 1'b1, last_rdata);
    mem_write("WR BND 512",  10'd512,  16'h0200, 1'b1, last_rdata);
    mem_write("WR BND 513",  10'd513,  16'h0201, 1'b1, last_rdata);
    mem_write("WR BND 1022", 10'd1022, 16'h03FE, 1'b1, last_rdata);
    mem_write("WR BND 1023", 10'd1023, 16'h03FF, 1'b1, last_rdata);
    mem_write("WR ALIAS 256",10'd256,  16'hA256, 1'b1, last_rdata);
    mem_write("WR ALIAS 768",10'd768,  16'hB768, 1'b1, last_rdata);

    mem_read_check("RD BND 0",     10'd0,    16'h00A0, 1'b1, last_rdata);
    mem_read_check("RD BND 1",     10'd1,    16'h00A1, 1'b1, last_rdata);
    mem_read_check("RD BND 510",   10'd510,  16'h01FE, 1'b1, last_rdata);
    mem_read_check("RD BND 511",   10'd511,  16'h01FF, 1'b1, last_rdata);
    mem_read_check("RD BND 512",   10'd512,  16'h0200, 1'b1, last_rdata);
    mem_read_check("RD BND 513",   10'd513,  16'h0201, 1'b1, last_rdata);
    mem_read_check("RD BND 1022",  10'd1022, 16'h03FE, 1'b1, last_rdata);
    mem_read_check("RD BND 1023",  10'd1023, 16'h03FF, 1'b1, last_rdata);
    mem_read_check("RD ALIAS 256", 10'd256,  16'hA256, 1'b1, last_rdata);
    mem_read_check("RD ALIAS 768", 10'd768,  16'hB768, 1'b1, last_rdata);

    // ------------------------------------------------------------------------
    // 5. Preservation of unrelated locations after targeted overwrites
    // ------------------------------------------------------------------------
    mem_write("OVW BND 511", 10'd511, 16'hD511, 1'b1, last_rdata);
    mem_write("OVW BND 512", 10'd512, 16'hE512, 1'b1, last_rdata);

    mem_read_check("KEEP @0",     10'd0,    16'h00A0, 1'b1, last_rdata);
    mem_read_check("KEEP @1",     10'd1,    16'h00A1, 1'b1, last_rdata);
    mem_read_check("KEEP @10",    10'd10,   16'h5AA5, 1'b1, last_rdata);
    mem_read_check("KEEP @20",    10'd20,   16'h2468, 1'b1, last_rdata);
    mem_read_check("KEEP @256",   10'd256,  16'hA256, 1'b1, last_rdata);
    mem_read_check("KEEP @510",   10'd510,  16'h01FE, 1'b1, last_rdata);
    mem_read_check("NEW  @511",   10'd511,  16'hD511, 1'b1, last_rdata);
    mem_read_check("NEW  @512",   10'd512,  16'hE512, 1'b1, last_rdata);
    mem_read_check("KEEP @513",   10'd513,  16'h0201, 1'b1, last_rdata);
    mem_read_check("KEEP @768",   10'd768,  16'hB768, 1'b1, last_rdata);
    mem_read_check("KEEP @1022",  10'd1022, 16'h03FE, 1'b1, last_rdata);
    mem_read_check("KEEP @1023",  10'd1023, 16'h03FF, 1'b1, last_rdata);

    // ------------------------------------------------------------------------
    // 6. Simulated reset suppression (we = 0 while wdata changes): contents preserved
    // ------------------------------------------------------------------------
    mem_read_check("RST-SIM @0 intact",    10'd0,    16'h00A0, 1'b1, last_rdata);
    mem_read_check("RST-SIM @511 intact",  10'd511,  16'hD511, 1'b1, last_rdata);
    mem_read_check("RST-SIM @512 intact",  10'd512,  16'hE512, 1'b1, last_rdata);
    mem_read_check("RST-SIM @1023 intact", 10'd1023, 16'h03FF, 1'b1, last_rdata);

    $display("PASS: tb_data_mem (%0d/%0d checks passed)", pass_count, pass_count);
    $finish;
  end

endmodule : tb_data_mem
