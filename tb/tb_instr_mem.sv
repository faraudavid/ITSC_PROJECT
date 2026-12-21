// Self-checking unit testbench for rtl/instr_mem.sv.
// Verifies hexadecimal initialization via $readmemh, synchronous read timing,
// read-enable gating (output preservation when re == 0), boundary addresses
// (0, 511, 512, 1023), and preservation across a simulated reset window.

`timescale 1ns/1ps

module tb_instr_mem;
  import cpu_pkg::*;

  localparam string HEX_FILE = "tb/programs/memory_test.hex";

  logic                  clk;
  logic                  re;
  logic [ADDR_WIDTH-1:0] addr;
  logic [DATA_WIDTH-1:0] rdata;

  int                    pass_count;
  logic [DATA_WIDTH-1:0] held_val;

  instr_mem #(
    .INIT_FILE (HEX_FILE)
  ) dut (
    .clk   (clk),
    .re    (re),
    .addr  (addr),
    .rdata (rdata)
  );

  // 100 MHz clock (10 ns period)
  initial clk = 1'b0;
  always #5 clk = ~clk;

  // Synchronous read check: drive before posedge clk, confirm rdata does not
  // change before the clock edge (when check_pre is set), then verify after.
  task automatic check_read(
    input string                 label,
    input logic [ADDR_WIDTH-1:0] in_addr,
    input logic [DATA_WIDTH-1:0] exp_data,
    input bit                    check_pre,
    input logic [DATA_WIDTH-1:0] pre_exp
  );
    begin
      @(negedge clk);
      re   = 1'b1;
      addr = in_addr;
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
      pass_count = pass_count + 1;
    end
  endtask

  // Disabled read-enable check: change address while re == 0 and confirm rdata
  // strictly preserves the previously captured output across posedge clk.
  task automatic check_hold(
    input string                 label,
    input logic [ADDR_WIDTH-1:0] in_addr,
    input logic [DATA_WIDTH-1:0] exp_held
  );
    begin
      @(negedge clk);
      re   = 1'b0;
      addr = in_addr;
      @(posedge clk);
      #1;
      if (rdata !== exp_held) begin
        $fatal(1,
          "FAIL [%s]: re=0 addr=0x%03h | got rdata=0x%04h | exp held=0x%04h",
          label, in_addr, rdata, exp_held
        );
      end
      pass_count = pass_count + 1;
    end
  endtask

  initial begin
    pass_count = 0;
    re         = 1'b0;
    addr       = '0;
    held_val   = '0;

    // ------------------------------------------------------------------------
    // 1. Hex initialization & sequential reads (addresses 0..7)
    // ------------------------------------------------------------------------
    check_read("INIT addr 0",   10'd0, 16'hA5A5, 1'b0, 16'h0000);
    check_read("INIT addr 1",   10'd1, 16'h1234, 1'b1, 16'hA5A5);
    check_read("INIT addr 2",   10'd2, 16'h5678, 1'b1, 16'h1234);
    check_read("INIT addr 3",   10'd3, 16'h9ABC, 1'b1, 16'h5678);
    check_read("INIT addr 4",   10'd4, 16'hDEF0, 1'b1, 16'h9ABC);
    check_read("INIT addr 5",   10'd5, 16'h0000, 1'b1, 16'hDEF0);
    check_read("INIT addr 6",   10'd6, 16'hFFFF, 1'b1, 16'h0000);
    check_read("INIT addr 7",   10'd7, 16'hFC00, 1'b1, 16'hFFFF);

    // ------------------------------------------------------------------------
    // 2. Boundary addresses: 0, 511, 512, 1023
    // ------------------------------------------------------------------------
    check_read("BOUNDARY 511",  10'd511,  16'h0511, 1'b1, 16'hFC00);
    check_read("BOUNDARY 512",  10'd512,  16'h0512, 1'b1, 16'h0511);
    check_read("BOUNDARY 1023", 10'd1023, 16'hCAFE, 1'b1, 16'h0512);
    check_read("BOUNDARY 0",    10'd0,    16'hA5A5, 1'b1, 16'hCAFE);

    // ------------------------------------------------------------------------
    // 3. Read-enable disabled: preserve previous output across address sweeps
    // ------------------------------------------------------------------------
    held_val = 16'hA5A5;
    check_hold("HOLD re=0 @1",    10'd1,    held_val);
    check_hold("HOLD re=0 @511",  10'd511,  held_val);
    check_hold("HOLD re=0 @512",  10'd512,  held_val);
    check_hold("HOLD re=0 @1023", 10'd1023, held_val);

    // Re-enable read at 1023 and verify synchronous update
    check_read("RESUME re=1 @1023", 10'd1023, 16'hCAFE, 1'b1, held_val);

    // Capture a different word, hold through a simulated reset suppression window
    check_read("LOAD @2 before rst-sim", 10'd2, 16'h5678, 1'b1, 16'hCAFE);
    held_val = 16'h5678;
    check_hold("RST-SIM hold 1", 10'd0,   held_val);
    check_hold("RST-SIM hold 2", 10'd512, held_val);
    check_hold("RST-SIM hold 3", 10'd6,   held_val);

    // Confirm memory contents remain intact after the disabled window
    check_read("POST-RST @0",   10'd0,   16'hA5A5, 1'b1, held_val);
    check_read("POST-RST @512", 10'd512, 16'h0512, 1'b1, 16'hA5A5);
    check_read("POST-RST @6",   10'd6,   16'hFFFF, 1'b1, 16'h0512);

    $display("PASS: tb_instr_mem (%0d/%0d checks passed)", pass_count, pass_count);
    $finish;
  end

endmodule : tb_instr_mem
