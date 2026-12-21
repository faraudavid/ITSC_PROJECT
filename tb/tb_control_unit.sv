`timescale 1ns/1ps
module tb_control_unit;
  import cpu_pkg::*;
  logic clk;
  logic rst, pc_ok, sp_off_ok, sp_dec_ok, sp_cur_ok;
  logic [5:0] dec_opcode, ir_opcode;
  logic [FLAG_WIDTH-1:0] flags;
  logic ir_we, a_we, r_we, pc_we, sp_we, mar_we, flags_we, imem_re, dmem_we;
  logic halted;
  halt_cause_t halt_cause;
  alu_op_t alu_op;
  a_src_t a_src;
  r_src_t r_src;
  pc_src_t pc_src;
  sp_src_t sp_src;
  mar_src_t mar_src;
  wdata_src_t wdata_src;
  int checks, legal, illegal;
  control_unit dut (.*);
  initial begin
    clk = 0;
    forever #5 clk = ~clk;
  end

  // Compare every enable, including those that must stay low.
  localparam logic [8:0] IR=1, ACC=2, REG_W=4, PC=8, SP=16, MAR=32,
                         FL=64, FETCH=128, STORE=256;
  wire [8:0] enables = {dmem_we, imem_re, flags_we, mar_we, sp_we, pc_we, r_we, a_we, ir_we};

  task automatic check_cycle(input state_t s, input logic [8:0] mask,
                             input halt_cause_t cause = HALT_NORMAL);
    #1;
    if (dut.state !== s || enables !== mask || halted !== (s == S_HALT) || halt_cause !== cause)
      $fatal(1, "dec=%h ir=%h state=%d/%d enables=%b/%b halted=%b cause=%b/%b",
             dec_opcode, ir_opcode, dut.state, s, enables, mask, halted, halt_cause, cause);
    if ($isunknown({alu_op,a_src,r_src,pc_src,sp_src,mar_src,wdata_src}))
      $fatal(1, "Unknown control selector");
    checks++;
  endtask

  task automatic reset_cpu;
    rst = 1;
    #1;
    if (enables !== 0) $fatal(1, "Reset failed to suppress %b", enables);
    @(negedge clk);
    check_cycle(S_FETCH, 0);
    rst = 0;
  endtask

  task automatic check_halt(input halt_cause_t cause);
    repeat (3) begin
      @(negedge clk);
      check_cycle(S_HALT, 0, cause);
      pc_ok = 1;
      dec_opcode = OP_ADD;
      ir_opcode = OP_STORE;
    end
    reset_cpu();
  endtask

  task automatic decode(input logic [5:0] op);
    check_cycle(S_FETCH, FETCH | PC);
    if (pc_src !== PC_INC) $fatal(1, "Missing PC increment");
    @(negedge clk);
    dec_opcode = op;
    ir_opcode = (op == OP_HLT) ? OP_ADD : OP_HLT;
    pc_ok = (op != OP_HLT); // HLT at the last valid address
    check_cycle(S_DECODE, IR);
  endtask

  task automatic execute_op(input logic [5:0] op);
    decode(op);
    @(negedge clk);
    ir_opcode = op;
    dec_opcode = OP_HLT;
  endtask

  task automatic branch_test(input opcode_t op, input logic [3:0] f, input bit take);
    flags = f;
    execute_op(op);
    check_cycle(S_EXEC, take ? PC : 9'd0);
    if (take && pc_src !== PC_TARGET) $fatal(1, "Branch target op=%h", op);
    @(negedge clk);
  endtask

  task automatic memory_test(input opcode_t op, input mar_src_t addr,
                             input bit fault, input bit cancel);
    // Isolate the relevant validity input from both unrelated inputs.
    sp_off_ok = (addr == MAR_SP_OFF) ^ fault;
    sp_dec_ok = (addr == MAR_SP_DEC) ^ fault;
    sp_cur_ok = (addr == MAR_SP_CUR) ^ fault;
    execute_op(op);
    if (fault) begin
      check_cycle(S_EXEC, 0);
      check_halt(HALT_STACK);
      return;
    end
    check_cycle(S_EXEC, MAR);
    if (mar_src !== addr) $fatal(1, "MAR source op=%h", op);
    @(negedge clk);
    case (op)
      OP_STORE, OP_STS, OP_PUSH, OP_JMP: begin
        check_cycle(S_MEM, STORE | ((op == OP_JMP) ? (SP | PC) : (op == OP_PUSH ? SP : 9'd0)));
        if (wdata_src !== (op == OP_JMP ? WD_PC : WD_REG) ||
            (sp_we && sp_src !== SP_MAR) || (pc_we && pc_src !== PC_TARGET))
          $fatal(1, "Write path op=%h", op);
        if (cancel) reset_cpu();
        else @(negedge clk);
      end
      default: begin
        check_cycle(S_MEM, 0);
        @(negedge clk);
        case (op)
          OP_RET: check_cycle(S_WB, PC | SP);
          OP_POP: check_cycle(S_WB, REG_W | SP);
          default: check_cycle(S_WB, REG_W);
        endcase
        if ((sp_we && sp_src !== SP_INC) || (pc_we && pc_src !== PC_MEM) ||
            (r_we && r_src !== R_MEM)) $fatal(1, "Writeback op=%h", op);
        @(negedge clk);
      end
    endcase
    check_cycle(S_FETCH, FETCH | PC);
  endtask

  initial begin
    checks = 0;
    legal = 0;
    illegal = 0;
    pc_ok = 1;
    flags = 0;
    sp_off_ok = 0;
    sp_dec_ok = 0;
    sp_cur_ok = 0;
    dec_opcode = OP_ADD;
    ir_opcode = OP_ADD;
    reset_cpu();
    pc_ok = 0;
    check_cycle(S_FETCH, 0);
    check_halt(HALT_PC);

    for (int i = 0; i < 64; i++) begin
      opcode_t op;
      op = opcode_t'(i);
      legal++;
      case (op)
        OP_ADD, OP_SUB, OP_MUL, OP_DIV, OP_MOD, OP_INC, OP_DEC,
        OP_AND, OP_OR, OP_XOR, OP_NOT, OP_LSR, OP_LSL, OP_RSR, OP_RSL,
        OP_CMP, OP_TST: begin
          // Package ALU enum is dense, unlike the machine encodings.
          alu_op_t expected;
          expected = alu_op_t'(i < 7 ? i : (i < 16 ? i-1 : i-9));
          execute_op(op);
          check_cycle(S_EXEC, (op == OP_CMP || op == OP_TST) ? FL : (FL | ACC));
          if (alu_op !== expected || a_src !== A_ALU) $fatal(1, "ALU select op=%h", op);
          @(negedge clk);
        end
        OP_MOV_IMM, OP_MOV_TO_A, OP_MOV_FROM_A: begin
          execute_op(op);
          check_cycle(S_EXEC, op == OP_MOV_TO_A ? ACC : REG_W);
          if ((a_we && a_src !== A_REG) || (r_we && r_src !== (op == OP_MOV_IMM ? R_SEXT : R_ACC)))
            $fatal(1, "MOV source op=%h", op);
          @(negedge clk);
        end
        OP_BRZ, OP_BRN, OP_BRC, OP_BRO: begin
          for (int f = 0; f < 16; f++) branch_test(op, f[3:0], f[i-32]);
        end
        OP_BRA: branch_test(op, 0, 1);
        OP_LOAD, OP_STORE, OP_LDS, OP_STS, OP_PUSH, OP_JMP, OP_POP, OP_RET: begin
          mar_src_t addr;
          case (op)
            OP_LOAD, OP_STORE: addr = MAR_ZEXT;
            OP_LDS, OP_STS: addr = MAR_SP_OFF;
            OP_PUSH, OP_JMP: addr = MAR_SP_DEC;
            default: addr = MAR_SP_CUR;
          endcase
          memory_test(op, addr, 0, 0);
          if (addr != MAR_ZEXT) memory_test(op, addr, 1, 0);
          if (op == OP_STORE || op == OP_STS || op == OP_PUSH || op == OP_JMP)
            memory_test(op, addr, 0, 1);
        end
        OP_HLT: begin
          decode(op);
          check_halt(HALT_NORMAL);
        end
        default: begin
          illegal++;
          legal--;
          decode(op);
          check_halt(HALT_ILLEGAL);
        end
      endcase
      check_cycle(S_FETCH, FETCH | PC);
    end
    if (legal != 34 || illegal != 30) $fatal(1, "Incomplete opcode coverage");
    $display("PASS: tb_control_unit (%0d cycle checks, 34 legal, 30 reserved)", checks);
    $finish;
  end
endmodule : tb_control_unit
