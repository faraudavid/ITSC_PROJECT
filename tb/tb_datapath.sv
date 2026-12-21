// Self-checking unit testbench for rtl/datapath.sv.
// Manually drives all control inputs and checks outputs without hierarchical access.

`timescale 1ns/1ps

module tb_datapath;
  import cpu_pkg::*;

  logic                  clk;
  logic                  rst;

  logic                  a_we;
  a_src_t                a_src;
  logic                  r_we;
  r_src_t                r_src;
  logic                  pc_we;
  pc_src_t               pc_src;
  logic                  sp_we;
  sp_src_t               sp_src;
  logic                  mar_we;
  mar_src_t              mar_src;
  logic                  ir_we;
  logic                  flags_we;
  alu_op_t               alu_op;
  wdata_src_t            wdata_src;

  logic [DATA_WIDTH-1:0] imem_rdata;
  logic [ADDR_WIDTH-1:0] imem_addr;
  logic [DATA_WIDTH-1:0] dmem_rdata;
  logic [ADDR_WIDTH-1:0] dmem_addr;
  logic [DATA_WIDTH-1:0] dmem_wdata;

  logic [5:0]            dec_opcode;
  logic [5:0]            ir_opcode;
  logic [FLAG_WIDTH-1:0] flags;
  logic                  pc_ok;
  logic                  sp_off_ok;
  logic                  sp_dec_ok;
  logic                  sp_cur_ok;

  logic                  ir_r;
  logic [IMM9_WIDTH-1:0] ir_imm9;
  logic [SHAMT_WIDTH-1:0] ir_shamt;
  logic [ADDR_WIDTH-1:0] ir_addr10;

  logic [DATA_WIDTH-1:0] a_out;
  logic [DATA_WIDTH-1:0] x_out;
  logic [DATA_WIDTH-1:0] y_out;
  logic [DATA_WIDTH-1:0] pc_out;
  logic [DATA_WIDTH-1:0] sp_out;
  logic [DATA_WIDTH-1:0] ir_out;
  logic [DATA_WIDTH-1:0] mar_out;

  int pass_count;

  datapath dut (
    .clk        (clk),
    .rst        (rst),
    .a_we       (a_we),
    .a_src      (a_src),
    .r_we       (r_we),
    .r_src      (r_src),
    .pc_we      (pc_we),
    .pc_src     (pc_src),
    .sp_we      (sp_we),
    .sp_src     (sp_src),
    .mar_we     (mar_we),
    .mar_src    (mar_src),
    .ir_we      (ir_we),
    .flags_we   (flags_we),
    .alu_op     (alu_op),
    .wdata_src  (wdata_src),
    .imem_rdata (imem_rdata),
    .imem_addr  (imem_addr),
    .dmem_rdata (dmem_rdata),
    .dmem_addr  (dmem_addr),
    .dmem_wdata (dmem_wdata),
    .dec_opcode (dec_opcode),
    .ir_opcode  (ir_opcode),
    .flags      (flags),
    .pc_ok      (pc_ok),
    .sp_off_ok  (sp_off_ok),
    .sp_dec_ok  (sp_dec_ok),
    .sp_cur_ok  (sp_cur_ok),
    .ir_r       (ir_r),
    .ir_imm9    (ir_imm9),
    .ir_shamt   (ir_shamt),
    .ir_addr10  (ir_addr10),
    .a_out      (a_out),
    .x_out      (x_out),
    .y_out      (y_out),
    .pc_out     (pc_out),
    .sp_out     (sp_out),
    .ir_out     (ir_out),
    .mar_out    (mar_out)
  );

  // 100 MHz clock
  initial clk = 1'b0;
  always #5 clk = ~clk;

  // Deassert all write enables and set deterministic mux defaults.
  task automatic clear_controls();
    begin
      rst        = 1'b0;
      a_we       = 1'b0;
      a_src      = A_ALU;
      r_we       = 1'b0;
      r_src      = R_SEXT;
      pc_we      = 1'b0;
      pc_src     = PC_INC;
      sp_we      = 1'b0;
      sp_src     = SP_MAR;
      mar_we     = 1'b0;
      mar_src    = MAR_ZEXT;
      ir_we      = 1'b0;
      flags_we   = 1'b0;
      alu_op     = ALU_ADD;
      wdata_src  = WD_REG;
      imem_rdata = '0;
      dmem_rdata = '0;
    end
  endtask

  task automatic step_clk();
    begin
      @(posedge clk);
      #1;
    end
  endtask

  // Verify every architectural and internal register matches expected values.
  task automatic check_regs(
    input string                 label,
    input logic [DATA_WIDTH-1:0] exp_a,
    input logic [DATA_WIDTH-1:0] exp_x,
    input logic [DATA_WIDTH-1:0] exp_y,
    input logic [DATA_WIDTH-1:0] exp_pc,
    input logic [DATA_WIDTH-1:0] exp_sp,
    input logic [DATA_WIDTH-1:0] exp_ir,
    input logic [DATA_WIDTH-1:0] exp_mar,
    input logic [FLAG_WIDTH-1:0] exp_flags
  );
    begin
      if ((a_out   !== exp_a)   ||
          (x_out   !== exp_x)   ||
          (y_out   !== exp_y)   ||
          (pc_out  !== exp_pc)  ||
          (sp_out  !== exp_sp)  ||
          (ir_out  !== exp_ir)  ||
          (mar_out !== exp_mar) ||
          (flags   !== exp_flags)) begin
        $fatal(1,
          "FAIL [%s]:\n  got A=%04h X=%04h Y=%04h PC=%04h SP=%04h IR=%04h MAR=%04h FLAGS=%04b\n  exp A=%04h X=%04h Y=%04h PC=%04h SP=%04h IR=%04h MAR=%04h FLAGS=%04b",
          label,
          a_out, x_out, y_out, pc_out, sp_out, ir_out, mar_out, flags,
          exp_a, exp_x, exp_y, exp_pc, exp_sp, exp_ir, exp_mar, exp_flags
        );
      end
      if (imem_addr !== exp_pc[ADDR_WIDTH-1:0]) begin
        $fatal(1, "FAIL [%s]: imem_addr=0x%03h exp=0x%03h", label, imem_addr, exp_pc[ADDR_WIDTH-1:0]);
      end
      if (dmem_addr !== exp_mar[ADDR_WIDTH-1:0]) begin
        $fatal(1, "FAIL [%s]: dmem_addr=0x%03h exp=0x%03h", label, dmem_addr, exp_mar[ADDR_WIDTH-1:0]);
      end
      pass_count = pass_count + 1;
    end
  endtask

  task automatic check_bit(
    input string label,
    input logic  got,
    input logic  exp
  );
    begin
      if (got !== exp) begin
        $fatal(1, "FAIL [%s]: got=%b exp=%b (PC=%04h SP=%04h IR=%04h)",
               label, got, exp, pc_out, sp_out, ir_out);
      end
      pass_count = pass_count + 1;
    end
  endtask

  task automatic check_word(
    input string                 label,
    input logic [DATA_WIDTH-1:0] got,
    input logic [DATA_WIDTH-1:0] exp
  );
    begin
      if (got !== exp) begin
        $fatal(1, "FAIL [%s]: got=0x%04h exp=0x%04h", label, got, exp);
      end
      pass_count = pass_count + 1;
    end
  endtask

  // Helper to latch an instruction word into IR on the next rising clock edge.
  task automatic load_ir(input logic [DATA_WIDTH-1:0] word);
    begin
      @(negedge clk);
      clear_controls();
      imem_rdata = word;
      ir_we      = 1'b1;
      step_clk();
    end
  endtask

  // Helper to shift SP via MAR_SP_OFF (assumes imm9 holds desired delta in -256..+255).
  task automatic shift_sp_by_imm9(input logic [IMM9_WIDTH-1:0] imm);
    begin
      load_ir({OP_LDS, 1'b0, imm});
      @(negedge clk);
      clear_controls();
      mar_we  = 1'b1;
      mar_src = MAR_SP_OFF;
      step_clk();
      @(negedge clk);
      clear_controls();
      sp_we  = 1'b1;
      sp_src = SP_MAR;
      step_clk();
    end
  endtask

  initial begin
    logic [DATA_WIDTH-1:0] inst;
    pass_count = 0;
    clear_controls();

    // ------------------------------------------------------------------------
    // 1. Reset values of every register
    // ------------------------------------------------------------------------
    @(negedge clk);
    rst = 1'b1;
    step_clk();
    clear_controls();
    check_regs("RESET values", 16'h0000, 16'h0000, 16'h0000, 16'h0000,
               SP_INIT, 16'h0000, 16'h0000, 4'b0000);
    check_bit("RESET pc_ok",     pc_ok,     1'b1);
    check_bit("RESET sp_cur_ok", sp_cur_ok, 1'b0); // empty stack (SP == 1024)
    check_bit("RESET sp_dec_ok", sp_dec_ok, 1'b1); // SP - 1 == 1023 (valid)
    check_bit("RESET sp_off_ok", sp_off_ok, 1'b0); // empty stack invalid for LDS/STS

    // ------------------------------------------------------------------------
    // 2. Instruction decoding fields (dec_opcode live vs IR latched fields)
    // ------------------------------------------------------------------------
    inst = {OP_LDS, 1'b1, 9'h1AB};
    @(negedge clk);
    clear_controls();
    imem_rdata = inst;
    #1;
    if (dec_opcode !== OP_LDS) begin
      $fatal(1, "FAIL [DECODE dec_opcode live]: got=%02h exp=%02h", dec_opcode, OP_LDS);
    end
    pass_count = pass_count + 1;
    if (ir_opcode !== 6'h00) begin
      $fatal(1, "FAIL [DECODE ir_opcode held before ir_we]: got=%02h exp=00", ir_opcode);
    end
    pass_count = pass_count + 1;

    // Latch IR; all other registers must remain at reset values
    ir_we = 1'b1;
    step_clk();
    check_regs("IR_WE independent", 16'h0000, 16'h0000, 16'h0000, 16'h0000,
               SP_INIT, inst, 16'h0000, 4'b0000);
    if ((ir_opcode !== OP_LDS) || (ir_r !== 1'b1) ||
        (ir_imm9 !== 9'h1AB)   || (ir_shamt !== 4'hB) ||
        (ir_addr10 !== 10'h3AB)) begin
      $fatal(1,
        "FAIL [IR fields Format A]: op=%02h r=%b imm9=%03h shamt=%01h addr10=%03h",
        ir_opcode, ir_r, ir_imm9, ir_shamt, ir_addr10
      );
    end
    pass_count = pass_count + 1;

    // Confirm dec_opcode tracks illegal/reserved opcode without changing IR
    @(negedge clk);
    clear_controls();
    imem_rdata = {6'h32, 10'h255};
    #1;
    if ((dec_opcode !== 6'h32) || (ir_opcode !== OP_LDS)) begin
      $fatal(1, "FAIL [DECODE illegal dec_opcode]: dec=%02h ir=%02h", dec_opcode, ir_opcode);
    end
    pass_count = pass_count + 1;

    // Format B field extraction
    inst = {OP_BRA, 10'h3FF};
    load_ir(inst);
    if ((ir_opcode !== OP_BRA) || (ir_addr10 !== 10'h3FF)) begin
      $fatal(1, "FAIL [IR fields Format B]: op=%02h addr10=%03h", ir_opcode, ir_addr10);
    end
    pass_count = pass_count + 1;

    // ------------------------------------------------------------------------
    // 3. Sign extension, X/Y selection (IR[9]), and r_src mux (R_SEXT, R_MEM, R_ACC)
    // ------------------------------------------------------------------------
    // R_SEXT -> X with imm9 = +255 (9'h0FF -> 16'h00FF)
    inst = {OP_MOV_IMM, 1'b0, 9'h0FF};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    r_we  = 1'b1;
    r_src = R_SEXT;
    step_clk();
    check_regs("R_SEXT +255 -> X", 16'h0000, 16'h00FF, 16'h0000, 16'h0000,
               SP_INIT, inst, 16'h0000, 4'b0000);

    // R_SEXT -> Y with imm9 = -256 (9'h100 -> 16'hFF00)
    inst = {OP_MOV_IMM, 1'b1, 9'h100};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    r_we  = 1'b1;
    r_src = R_SEXT;
    step_clk();
    check_regs("R_SEXT -256 -> Y", 16'h0000, 16'h00FF, 16'hFF00, 16'h0000,
               SP_INIT, inst, 16'h0000, 4'b0000);

    // R_SEXT -> X with imm9 = -1 (9'h1FF -> 16'hFFFF)
    inst = {OP_MOV_IMM, 1'b0, 9'h1FF};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    r_we  = 1'b1;
    r_src = R_SEXT;
    step_clk();
    check_regs("R_SEXT -1 -> X", 16'h0000, 16'hFFFF, 16'hFF00, 16'h0000,
               SP_INIT, inst, 16'h0000, 4'b0000);

    // R_SEXT -> Y with imm9 = 0 (9'h000 -> 16'h0000)
    inst = {OP_MOV_IMM, 1'b1, 9'h000};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    r_we  = 1'b1;
    r_src = R_SEXT;
    step_clk();
    check_regs("R_SEXT 0 -> Y", 16'h0000, 16'hFFFF, 16'h0000, 16'h0000,
               SP_INIT, inst, 16'h0000, 4'b0000);

    // R_SEXT -> X with imm9 = +1 (9'h001 -> 16'h0001)
    inst = {OP_MOV_IMM, 1'b0, 9'h001};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    r_we  = 1'b1;
    r_src = R_SEXT;
    step_clk();
    check_regs("R_SEXT +1 -> X", 16'h0000, 16'h0001, 16'h0000, 16'h0000,
               SP_INIT, inst, 16'h0000, 4'b0000);

    // R_MEM -> X (IR[9]=0)
    inst = {OP_LOAD, 1'b0, 9'd0};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    r_we       = 1'b1;
    r_src      = R_MEM;
    dmem_rdata = 16'h1234;
    step_clk();
    check_regs("R_MEM -> X", 16'h0000, 16'h1234, 16'h0000, 16'h0000,
               SP_INIT, inst, 16'h0000, 4'b0000);

    // R_MEM -> Y (IR[9]=1)
    inst = {OP_LOAD, 1'b1, 9'd0};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    r_we       = 1'b1;
    r_src      = R_MEM;
    dmem_rdata = 16'h5678;
    step_clk();
    check_regs("R_MEM -> Y", 16'h0000, 16'h1234, 16'h5678, 16'h0000,
               SP_INIT, inst, 16'h0000, 4'b0000);

    // ------------------------------------------------------------------------
    // 4. Accumulator (A_REG, A_ALU), R_ACC, ALU/FLAGS independence, wdata_src
    // ------------------------------------------------------------------------
    // A_REG from X (IR[9]=0), flags_we=0
    inst = {OP_MOV_TO_A, 1'b0, 9'd0};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    a_we  = 1'b1;
    a_src = A_REG;
    step_clk();
    check_regs("A_REG from X", 16'h1234, 16'h1234, 16'h5678, 16'h0000,
               SP_INIT, inst, 16'h0000, 4'b0000);

    // A_REG from Y (IR[9]=1), flags_we=0
    inst = {OP_MOV_TO_A, 1'b1, 9'd0};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    a_we  = 1'b1;
    a_src = A_REG;
    step_clk();
    check_regs("A_REG from Y", 16'h5678, 16'h1234, 16'h5678, 16'h0000,
               SP_INIT, inst, 16'h0000, 4'b0000);

    // R_ACC -> X (IR[9]=0)
    inst = {OP_MOV_FROM_A, 1'b0, 9'd0};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    r_we  = 1'b1;
    r_src = R_ACC;
    step_clk();
    check_regs("R_ACC -> X", 16'h5678, 16'h5678, 16'h5678, 16'h0000,
               SP_INIT, inst, 16'h0000, 4'b0000);

    // Load X=0x7FFF, Y=0x0001; move X -> A; R_ACC -> Y
    inst = {OP_LOAD, 1'b0, 9'd0};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    r_we       = 1'b1;
    r_src      = R_MEM;
    dmem_rdata = 16'h7FFF;
    step_clk();

    inst = {OP_LOAD, 1'b1, 9'd0};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    r_we       = 1'b1;
    r_src      = R_MEM;
    dmem_rdata = 16'h0001;
    step_clk();

    inst = {OP_MOV_TO_A, 1'b0, 9'd0};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    a_we  = 1'b1;
    a_src = A_REG;
    step_clk();

    // Verify R_ACC -> Y (before overwriting Y)
    inst = {OP_MOV_FROM_A, 1'b1, 9'd0};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    r_we  = 1'b1;
    r_src = R_ACC;
    step_clk();
    check_regs("R_ACC -> Y", 16'h7FFF, 16'h7FFF, 16'h7FFF, 16'h0000,
               SP_INIT, inst, 16'h0000, 4'b0000);

    // Reload Y=0x0001, then ALU_ADD (A + Y = 0x7FFF + 0x0001 = 0x8000, OCNZ=1010)
    inst = {OP_LOAD, 1'b1, 9'd0};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    r_we       = 1'b1;
    r_src      = R_MEM;
    dmem_rdata = 16'h0001;
    step_clk();

    inst = {OP_ADD, 1'b1, 9'd0};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    a_we     = 1'b1;
    a_src    = A_ALU;
    flags_we = 1'b1;
    alu_op   = ALU_ADD;
    step_clk();
    check_regs("ALU_ADD A+Y overflow", 16'h8000, 16'h7FFF, 16'h0001, 16'h0000,
               SP_INIT, inst, 16'h0000, 4'b1010);

    // FLAGS-only update (a_we=0, flags_we=1): CMP A=0x8000 vs Y=0x0001 -> 0x7FFF, O=1,C=0,N=0,Z=0
    inst = {OP_CMP, 1'b1, 9'd0};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    a_we     = 1'b0;
    flags_we = 1'b1;
    alu_op   = ALU_CMP;
    step_clk();
    check_regs("FLAGS-only ALU_CMP", 16'h8000, 16'h7FFF, 16'h0001, 16'h0000,
               SP_INIT, inst, 16'h0000, 4'b1000);

    // A-only update (a_we=1, flags_we=0): FLAGS must be strictly preserved
    inst = {OP_MOV_TO_A, 1'b1, 9'd0};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    a_we     = 1'b1;
    a_src    = A_REG;
    flags_we = 1'b0;
    step_clk();
    check_regs("A-only preserves FLAGS", 16'h0001, 16'h7FFF, 16'h0001, 16'h0000,
               SP_INIT, inst, 16'h0000, 4'b1000);

    // ALU_LSL using IR[3:0] as shamt (shamt = 4: 0x0001 << 4 = 0x0010, OCNZ=0000)
    inst = {OP_LSL, 1'b0, 9'd4};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    a_we     = 1'b1;
    a_src    = A_ALU;
    flags_we = 1'b1;
    alu_op   = ALU_LSL;
    step_clk();
    check_regs("ALU_LSL shamt=4", 16'h0010, 16'h7FFF, 16'h0001, 16'h0000,
               SP_INIT, inst, 16'h0000, 4'b0000);

    // Set FLAGS to 4'b0101 via ADD(0xFFFF + 0x0001) and verify later non-ALU ops preserve it
    inst = {OP_LOAD, 1'b0, 9'd0};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    r_we       = 1'b1;
    r_src      = R_MEM;
    dmem_rdata = 16'hFFFF;
    step_clk();
    inst = {OP_MOV_TO_A, 1'b0, 9'd0};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    a_we  = 1'b1;
    a_src = A_REG;
    step_clk();
    inst = {OP_ADD, 1'b1, 9'd0};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    a_we     = 1'b1;
    a_src    = A_ALU;
    flags_we = 1'b1;
    alu_op   = ALU_ADD;
    step_clk();
    check_regs("Set FLAGS=0101 (C+Z)", 16'h0000, 16'hFFFF, 16'h0001, 16'h0000,
               SP_INIT, inst, 16'h0000, 4'b0101);

    // dmem_wdata mux checks (WD_REG for X and Y, WD_PC)
    inst = {OP_STORE, 1'b0, 9'd5};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    wdata_src = WD_REG;
    #1;
    check_word("wdata_src WD_REG X", dmem_wdata, 16'hFFFF);

    inst = {OP_STORE, 1'b1, 9'd5};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    wdata_src = WD_REG;
    #1;
    check_word("wdata_src WD_REG Y", dmem_wdata, 16'h0001);

    // ------------------------------------------------------------------------
    // 5. PC sources (PC_INC, PC_TARGET, PC_MEM), PC boundaries (1023, 1024), WD_PC
    // ------------------------------------------------------------------------
    // PC_INC: 0 -> 1 (FLAGS stays 0101)
    @(negedge clk);
    clear_controls();
    pc_we  = 1'b1;
    pc_src = PC_INC;
    step_clk();
    check_regs("PC_INC 0->1", 16'h0000, 16'hFFFF, 16'h0001, 16'h0001,
               SP_INIT, inst, 16'h0000, 4'b0101);
    check_bit("PC=1 pc_ok", pc_ok, 1'b1);

    // WD_PC reflects current PC
    @(negedge clk);
    clear_controls();
    wdata_src = WD_PC;
    #1;
    check_word("wdata_src WD_PC", dmem_wdata, 16'h0001);

    // PC_TARGET: 1023 (valid max)
    inst = {OP_BRA, 10'd1023};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    pc_we  = 1'b1;
    pc_src = PC_TARGET;
    step_clk();
    check_regs("PC_TARGET 1023", 16'h0000, 16'hFFFF, 16'h0001, 16'd1023,
               SP_INIT, inst, 16'h0000, 4'b0101);
    check_bit("PC=1023 pc_ok", pc_ok, 1'b1);

    // PC_INC: 1023 -> 1024 (invalid; imem_addr wraps to 0 while pc_ok drops to 0)
    @(negedge clk);
    clear_controls();
    pc_we  = 1'b1;
    pc_src = PC_INC;
    step_clk();
    check_regs("PC_INC 1023->1024", 16'h0000, 16'hFFFF, 16'h0001, 16'd1024,
               SP_INIT, inst, 16'h0000, 4'b0101);
    check_bit("PC=1024 pc_ok", pc_ok, 1'b0);

    // PC_MEM: 1025 (invalid), 0xFFFF (invalid), 512 (valid)
    @(negedge clk);
    clear_controls();
    pc_we      = 1'b1;
    pc_src     = PC_MEM;
    dmem_rdata = 16'd1025;
    step_clk();
    check_bit("PC=1025 pc_ok", pc_ok, 1'b0);

    @(negedge clk);
    clear_controls();
    pc_we      = 1'b1;
    pc_src     = PC_MEM;
    dmem_rdata = 16'hFFFF;
    step_clk();
    check_bit("PC=FFFF pc_ok", pc_ok, 1'b0);

    @(negedge clk);
    clear_controls();
    pc_we      = 1'b1;
    pc_src     = PC_MEM;
    dmem_rdata = 16'd512;
    step_clk();
    check_regs("PC_MEM 512", 16'h0000, 16'hFFFF, 16'h0001, 16'd512,
               SP_INIT, inst, 16'h0000, 4'b0101);
    check_bit("PC=512 pc_ok", pc_ok, 1'b1);

    // ------------------------------------------------------------------------
    // 6. MAR address sources, direct boundaries (0, 511), stack boundaries (512, 1023),
    //    SP inc/dec, empty/full stack, and negative/positive stack-relative offsets
    // ------------------------------------------------------------------------
    // Direct data address 0 via MAR_ZEXT
    inst = {OP_LOAD, 1'b0, 9'd0};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    mar_we  = 1'b1;
    mar_src = MAR_ZEXT;
    step_clk();
    check_regs("MAR_ZEXT 0", 16'h0000, 16'hFFFF, 16'h0001, 16'd512,
               SP_INIT, inst, 16'd0, 4'b0101);

    // Direct data address 511 via MAR_ZEXT
    inst = {OP_STORE, 1'b0, 9'd511};
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    mar_we  = 1'b1;
    mar_src = MAR_ZEXT;
    step_clk();
    check_regs("MAR_ZEXT 511", 16'h0000, 16'hFFFF, 16'h0001, 16'd512,
               SP_INIT, inst, 16'd511, 4'b0101);

    // Empty stack (SP = 1024): check imm9 = 0, -1, +255 all rejected
    load_ir({OP_LDS, 1'b0, 9'd0});
    check_bit("EMPTY SP=1024 sp_cur_ok",  sp_cur_ok, 1'b0);
    check_bit("EMPTY SP=1024 sp_dec_ok",  sp_dec_ok, 1'b1);
    check_bit("EMPTY SP=1024 off=0",      sp_off_ok, 1'b0);

    load_ir({OP_LDS, 1'b0, 9'h1FF}); // -1 -> 1023, still < SP
    check_bit("EMPTY SP=1024 off=-1",     sp_off_ok, 1'b0);

    load_ir({OP_LDS, 1'b0, 9'h0FF}); // +255 -> 1279, > 1023
    check_bit("EMPTY SP=1024 off=+255",   sp_off_ok, 1'b0);

    // MAR_SP_DEC (1024 -> 1023) and SP_MAR (SP <= MAR = 1023)
    @(negedge clk);
    clear_controls();
    mar_we  = 1'b1;
    mar_src = MAR_SP_DEC;
    step_clk();
    check_regs("MAR_SP_DEC 1023", 16'h0000, 16'hFFFF, 16'h0001, 16'd512,
               SP_INIT, {OP_LDS, 1'b0, 9'h0FF}, 16'd1023, 4'b0101);

    @(negedge clk);
    clear_controls();
    sp_we  = 1'b1;
    sp_src = SP_MAR;
    step_clk();
    check_regs("SP_MAR 1023", 16'h0000, 16'hFFFF, 16'h0001, 16'd512,
               16'd1023, {OP_LDS, 1'b0, 9'h0FF}, 16'd1023, 4'b0101);
    check_bit("SP=1023 sp_cur_ok", sp_cur_ok, 1'b1);
    check_bit("SP=1023 sp_dec_ok", sp_dec_ok, 1'b1);

    // Stack-relative offsets at SP = 1023
    load_ir({OP_LDS, 1'b0, 9'd0});
    check_bit("SP=1023 off=0 ok", sp_off_ok, 1'b1);
    load_ir({OP_LDS, 1'b0, 9'd1});
    check_bit("SP=1023 off=+1 bad", sp_off_ok, 1'b0);
    load_ir({OP_LDS, 1'b0, 9'h1FF}); // -1
    check_bit("SP=1023 off=-1 bad", sp_off_ok, 1'b0);

    // MAR_SP_CUR check
    @(negedge clk);
    clear_controls();
    mar_we  = 1'b1;
    mar_src = MAR_SP_CUR;
    step_clk();
    check_word("MAR_SP_CUR 1023", mar_out, 16'd1023);

    // SP_INC: 1023 -> 1024 (empty stack restored)
    @(negedge clk);
    clear_controls();
    sp_we  = 1'b1;
    sp_src = SP_INC;
    step_clk();
    check_word("SP_INC 1023->1024", sp_out, 16'd1024);
    check_bit("SP=1024 restored sp_cur_ok", sp_cur_ok, 1'b0);
    check_bit("SP=1024 restored sp_dec_ok", sp_dec_ok, 1'b1);

    // Move SP to 1020 and verify negative/positive offsets including MAR_SP_OFF latch
    shift_sp_by_imm9(9'h1FC); // -4: 1024 -> 1020
    check_word("SP shifted to 1020", sp_out, 16'd1020);
    load_ir({OP_STS, 1'b0, 9'h1FF}); // -1 -> 1019 (< SP, inside 512..1023)
    check_bit("SP=1020 off=-1 bad", sp_off_ok, 1'b0);
    load_ir({OP_STS, 1'b0, 9'h100}); // -256 -> 764 (< SP, inside 512..1023)
    check_bit("SP=1020 off=-256 bad", sp_off_ok, 1'b0);
    load_ir({OP_STS, 1'b0, 9'd4});   // +4 -> 1024 (> 1023, lower 10b would wrap to 0)
    check_bit("SP=1020 off=+4 bad", sp_off_ok, 1'b0);
    load_ir({OP_STS, 1'b0, 9'd3});   // +3 -> 1023 (valid)
    check_bit("SP=1020 off=+3 ok", sp_off_ok, 1'b1);

    @(negedge clk);
    clear_controls();
    mar_we  = 1'b1;
    mar_src = MAR_SP_OFF;
    step_clk();
    check_word("MAR_SP_OFF 1020+3=1023", mar_out, 16'd1023);
    check_word("dmem_addr for 1023", {6'b0, dmem_addr}, 16'd1023);

    // Maximum positive offset (+255) boundary: SP=768 ok, SP=769 bad
    shift_sp_by_imm9(9'h104); // -252: 1020 -> 768
    check_word("SP shifted to 768", sp_out, 16'd768);
    load_ir({OP_LDS, 1'b0, 9'd255});
    check_bit("SP=768 off=+255 ok (1023)", sp_off_ok, 1'b1);

    @(negedge clk);
    clear_controls();
    sp_we  = 1'b1;
    sp_src = SP_INC;
    step_clk();
    check_word("SP=769", sp_out, 16'd769);
    check_bit("SP=769 off=+255 bad (1024)", sp_off_ok, 1'b0);

    // Return to 768 then step down to 513 and 512 (full stack)
    @(negedge clk);
    clear_controls();
    mar_we  = 1'b1;
    mar_src = MAR_SP_DEC;
    step_clk();
    @(negedge clk);
    clear_controls();
    sp_we  = 1'b1;
    sp_src = SP_MAR;
    step_clk();
    check_word("SP back to 768", sp_out, 16'd768);

    shift_sp_by_imm9(9'h101); // -255: 768 -> 513
    check_word("SP shifted to 513", sp_out, 16'd513);
    check_bit("SP=513 sp_cur_ok", sp_cur_ok, 1'b1);
    check_bit("SP=513 sp_dec_ok (512)", sp_dec_ok, 1'b1);

    // Decrement 513 -> 512 (full stack)
    @(negedge clk);
    clear_controls();
    mar_we  = 1'b1;
    mar_src = MAR_SP_DEC;
    step_clk();
    check_word("MAR_SP_DEC 512", mar_out, 16'd512);
    check_word("dmem_addr for 512", {6'b0, dmem_addr}, 16'd512);

    @(negedge clk);
    clear_controls();
    sp_we  = 1'b1;
    sp_src = SP_MAR;
    step_clk();
    check_word("SP_MAR 512 (full)", sp_out, 16'd512);
    check_bit("FULL SP=512 sp_cur_ok", sp_cur_ok, 1'b1);
    check_bit("FULL SP=512 sp_dec_ok (511)", sp_dec_ok, 1'b0);

    load_ir({OP_LDS, 1'b0, 9'd0});
    check_bit("FULL SP=512 off=0 ok", sp_off_ok, 1'b1);
    load_ir({OP_LDS, 1'b0, 9'h1FF}); // -1 -> 511
    check_bit("FULL SP=512 off=-1 bad (511)", sp_off_ok, 1'b0);

    // ------------------------------------------------------------------------
    // 7. Reset priority over simultaneous write enables (with X and Y selected)
    // ------------------------------------------------------------------------
    // Make A non-zero and FLAGS non-zero, then assert rst=1 with all write enables=1
    inst = {OP_ADD, 1'b1, 9'd0}; // IR[9]=1 selects Y
    load_ir(inst);
    @(negedge clk);
    clear_controls();
    a_we     = 1'b1;
    a_src    = A_ALU;
    flags_we = 1'b1;
    alu_op   = ALU_ADD;
    step_clk();
    check_word("Pre-reset A non-zero", a_out, 16'h0001);

    @(negedge clk);
    rst        = 1'b1;
    a_we       = 1'b1;
    a_src      = A_REG;
    r_we       = 1'b1;
    r_src      = R_MEM;
    pc_we      = 1'b1;
    pc_src     = PC_MEM;
    sp_we      = 1'b1;
    sp_src     = SP_INC;
    mar_we     = 1'b1;
    mar_src    = MAR_ZEXT;
    ir_we      = 1'b1;
    flags_we   = 1'b1;
    alu_op     = ALU_NOT;
    imem_rdata = 16'hCAFE;
    dmem_rdata = 16'hBEEF;
    step_clk();
    clear_controls();
    check_regs("RESET overrides all WEs (IR[9]=1)", 16'h0000, 16'h0000, 16'h0000,
               16'h0000, SP_INIT, 16'h0000, 16'h0000, 4'b0000);

    // Repeat with non-zero state and IR[9]=0 (X write-enable path)
    load_ir({OP_MOV_IMM, 1'b0, 9'h07F});
    @(negedge clk);
    clear_controls();
    r_we       = 1'b1;
    r_src      = R_SEXT;
    pc_we      = 1'b1;
    pc_src     = PC_INC;
    mar_we     = 1'b1;
    mar_src    = MAR_SP_DEC;
    step_clk();

    @(negedge clk);
    rst        = 1'b1;
    a_we       = 1'b1;
    a_src      = A_REG;
    r_we       = 1'b1;
    r_src      = R_MEM;
    pc_we      = 1'b1;
    pc_src     = PC_MEM;
    sp_we      = 1'b1;
    sp_src     = SP_MAR;
    mar_we     = 1'b1;
    mar_src    = MAR_SP_CUR;
    ir_we      = 1'b1;
    flags_we   = 1'b1;
    alu_op     = ALU_INC;
    imem_rdata = 16'hABCD;
    dmem_rdata = 16'h1234;
    step_clk();
    clear_controls();
    check_regs("RESET overrides all WEs (IR[9]=0)", 16'h0000, 16'h0000, 16'h0000,
               16'h0000, SP_INIT, 16'h0000, 16'h0000, 4'b0000);

    $display("PASS: tb_datapath (%0d/%0d checks passed)", pass_count, pass_count);
    $finish;
  end

endmodule : tb_datapath
