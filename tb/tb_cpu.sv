`timescale 1ns/1ps
module tb_cpu;
  import cpu_pkg::*;
  logic clk;
  logic rst;
  logic halted;
  halt_cause_t halt_cause;
  int cycles;
  localparam logic [15:0] RESULT = 16'hfff9;
  cpu_top #(.IMEM_INIT_FILE("tb/programs/smoke_test.hex")) dut (.*);

  initial begin
    string vcd_path;
    if ($value$plusargs("vcd=%s", vcd_path)) begin
      $dumpfile(vcd_path);
      $dumpvars(0, tb_cpu);
    end
  end

  initial begin
    clk = 0;
    forever #5 clk = ~clk;
  end

  initial begin
    rst = 1;
    repeat (2) @(negedge clk);
    rst = 0;
    cycles = 0;
    while (halted !== 1'b1 && cycles < 100) begin
      @(negedge clk);
      cycles++;
    end
    if (halted !== 1'b1) $fatal(1, "CPU timeout, PC=%h", dut.u_datapath.pc_out);
    if (halt_cause !== HALT_NORMAL || cycles != 26)
      $fatal(1, "Unexpected halt: cause=%b cycles=%0d", halt_cause, cycles);
    if (dut.u_datapath.a_out !== RESULT || dut.u_datapath.x_out !== RESULT ||
        dut.u_datapath.y_out !== RESULT || dut.u_dmem.mem[511] !== RESULT)
      $fatal(1, "A=%h X=%h Y=%h DMEM[511]=%h expected fff9", dut.u_datapath.a_out,
             dut.u_datapath.x_out, dut.u_datapath.y_out, dut.u_dmem.mem[511]);
    if (dut.u_datapath.pc_out !== 16'd8 || dut.u_datapath.sp_out !== SP_INIT ||
        dut.u_datapath.ir_out !== 16'hfc00 || dut.u_datapath.mar_out !== 16'd511)
      $fatal(1, "Incorrect final PC, SP, IR or MAR");
    if (dut.flags !== 4'b0010) $fatal(1, "Expected N before reset, FLAGS=%b", dut.flags);
    rst = 1;
    @(negedge clk);
    if (dut.flags !== 0 || halted !== 0 || halt_cause !== HALT_NORMAL ||
        dut.u_datapath.pc_out !== 0 || dut.u_dmem.mem[511] !== RESULT)
      $fatal(1, "Reset failed to clear status/PC/FLAGS or preserve DMEM");
    $display("PASS: tb_cpu (%0d cycles, A=X=Y=DMEM[511]=fff9, FLAGS 0010 -> 0000)", cycles);
    $finish;
  end
endmodule : tb_cpu
