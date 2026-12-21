module cpu_top
  import cpu_pkg::*;
#(
  parameter string IMEM_INIT_FILE = "",
  parameter string DMEM_INIT_FILE = ""
) (
  input logic clk, rst,
  output logic halted,
  output halt_cause_t halt_cause
);
  logic [5:0] dec_opcode, ir_opcode;
  logic [FLAG_WIDTH-1:0] flags;
  logic pc_ok, sp_off_ok, sp_dec_ok, sp_cur_ok;
  logic ir_we, a_we, r_we, pc_we, sp_we, mar_we, flags_we;
  alu_op_t alu_op;
  a_src_t a_src;
  r_src_t r_src;
  pc_src_t pc_src;
  sp_src_t sp_src;
  mar_src_t mar_src;
  wdata_src_t wdata_src;
  logic imem_re, dmem_we;
  logic [ADDR_WIDTH-1:0] imem_addr, dmem_addr;
  logic [DATA_WIDTH-1:0] imem_rdata, dmem_rdata, dmem_wdata;

  control_unit u_control (
    .clk, .rst, .halted, .halt_cause, .imem_re, .dmem_we,
    .dec_opcode, .ir_opcode, .flags, .pc_ok, .sp_off_ok, .sp_dec_ok, .sp_cur_ok,
    .ir_we, .a_we, .r_we, .pc_we, .sp_we, .mar_we, .flags_we,
    .alu_op, .a_src, .r_src, .pc_src, .sp_src, .mar_src, .wdata_src
  );

  datapath u_datapath (
    .clk, .rst, .imem_addr, .imem_rdata, .dmem_addr, .dmem_rdata, .dmem_wdata,
    .dec_opcode, .ir_opcode, .flags, .pc_ok, .sp_off_ok, .sp_dec_ok, .sp_cur_ok,
    .ir_we, .a_we, .r_we, .pc_we, .sp_we, .mar_we, .flags_we,
    .alu_op, .a_src, .r_src, .pc_src, .sp_src, .mar_src, .wdata_src,
    .ir_r(), .ir_imm9(), .ir_shamt(), .ir_addr10(),
    .a_out(), .x_out(), .y_out(), .pc_out(), .sp_out(), .ir_out(), .mar_out()
  );

  instr_mem #(.INIT_FILE(IMEM_INIT_FILE)) u_imem (
    .clk, .re(imem_re), .addr(imem_addr), .rdata(imem_rdata)
  );
  data_mem #(.INIT_FILE(DMEM_INIT_FILE)) u_dmem (
    .clk, .we(dmem_we), .addr(dmem_addr), .wdata(dmem_wdata), .rdata(dmem_rdata)
  );
endmodule : cpu_top
