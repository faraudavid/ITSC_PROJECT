`timescale 1ns/1ps
module tb_cpu_integration;
  import cpu_pkg::*;

  localparam int TIMEOUT_CYCLES = 5000;
  typedef logic [DATA_WIDTH-1:0] word_t;
  typedef logic [FLAG_WIDTH-1:0] flags_t;
  typedef struct packed {
    logic [ADDR_WIDTH-1:0] addr;
    word_t data;
  } write_t;

  logic clk, rst, halted;
  halt_cause_t halt_cause;
  cpu_top dut (.*);

  wire word_t a = dut.u_datapath.a_out;
  wire word_t x = dut.u_datapath.x_out;
  wire word_t y = dut.u_datapath.y_out;
  wire word_t pc = dut.u_datapath.pc_out;
  wire word_t sp = dut.u_datapath.sp_out;
  wire word_t ir = dut.u_datapath.ir_out;
  wire flags_t flags = dut.flags;
  wire state_t state = dut.u_control.state;

  string program_name;
  int cycles, passed, expected_writes, observed_writes;
  write_t write_trace [MEM_DEPTH];
  word_t expected_mem [MEM_DEPTH];
  bit [63:0] retired;
  bit [3:0] taken, not_taken;
  // ISA §3.1 legal encoding bitmap, independent of the controller's decoder.
  localparam bit [63:0] LEGAL = 64'h8003_031f_037f_ff7f;

  initial begin
    clk = 0;
    forever #5 clk = ~clk;
  end

  task automatic check_registers(input word_t exp_a, exp_x, exp_y, exp_pc, exp_sp,
                                 input flags_t exp_flags);
    if ({a,x,y,pc,sp,flags} !== {exp_a,exp_x,exp_y,exp_pc,exp_sp,exp_flags})
      $fatal(1, "FAIL [%s] A/X/Y/PC/SP/FLAGS got %h/%h/%h/%h/%h/%b, expected %h/%h/%h/%h/%h/%b",
             program_name, a,x,y,pc,sp,flags, exp_a,exp_x,exp_y,exp_pc,exp_sp,exp_flags);
  endtask

  task automatic load_program(input string name);
    int file_handle;
    string path;
    program_name = name;
    path = {"tb/programs/", name, ".hex"};
    rst = 1;
    @(negedge clk);
    check_registers(0, 0, 0, 0, SP_INIT, 0);
    if (halted !== 0 || halt_cause !== HALT_NORMAL || dut.imem_re !== 0 || dut.dmem_we !== 0)
      $fatal(1, "FAIL [%s] reset status or memory enables", program_name);
    file_handle = $fopen(path, "r");
    if (file_handle == 0) $fatal(1, "FAIL [%s] unable to open %s", program_name, path);
    $fclose(file_handle);
    for (int i = 0; i < MEM_DEPTH; i++) begin
      // Only memory initialization is hierarchical; no register is driven by the TB.
      dut.u_imem.mem[i] = 16'hfc00;
      expected_mem[i] = 16'ha000 + word_t'(i);
      dut.u_dmem.mem[i] = expected_mem[i];
    end
    $readmemh(path, dut.u_imem.mem);
    cycles = 0;
    expected_writes = 0;
    observed_writes = 0;
  endtask

  task automatic expect_write(input int address, input word_t value);
    if (address < 0 || address >= MEM_DEPTH || expected_writes >= MEM_DEPTH)
      $fatal(1, "FAIL [%s] invalid expected write address/count", program_name);
    write_trace[expected_writes] = {ADDR_WIDTH'(address), value};
    expected_writes++;
    expected_mem[address] = value;
  endtask

  task automatic check_memory;
    if (observed_writes != expected_writes)
      $fatal(1, "FAIL [%s] committed writes=%0d expected=%0d",
             program_name, observed_writes, expected_writes);
    for (int i = 0; i < MEM_DEPTH; i++)
      if (dut.u_dmem.mem[i] !== expected_mem[i])
        $fatal(1, "FAIL [%s] DMEM[%0d]=%04h expected %04h",
               program_name, i, dut.u_dmem.mem[i], expected_mem[i]);
  endtask

  task automatic check_alu(input logic [5:0] op, input word_t exp_a, input flags_t exp_flags);
    if ({a, flags} !== {exp_a, exp_flags})
      $fatal(1, "FAIL [%s] op=%02h A/FLAGS=%h/%b expected %h/%b",
             program_name, op, a, flags, exp_a, exp_flags);
  endtask

  // Expected intermediate results prevent inverse operations from hiding one another.
  task automatic check_alu_steps(input logic [5:0] op);
    case (program_name)
      "arithmetic": case (op)
        OP_ADD: check_alu(op, 16'hfffc, 4'b0010);
        OP_SUB: check_alu(op, 16'hfff9, 4'b0010);
        OP_MUL: check_alu(op, 16'hffeb, 4'b0010);
        OP_DIV: check_alu(op, 16'hfff9, 4'b0010);
        OP_MOD: check_alu(op, 16'hffff, 4'b0010);
        OP_INC: check_alu(op, 16'h0000, 4'b0101);
        OP_DEC: check_alu(op, 16'hffff, 4'b0110);
        default: ;
      endcase
      "logic_shift_rotate": case (op)
        OP_AND: check_alu(op, 16'h0018, 4'b0000);
        OP_OR:  check_alu(op, 16'h003c, 4'b0000);
        OP_XOR: check_alu(op, 16'h0066, 4'b0000);
        OP_NOT: check_alu(op, 16'hff99, 4'b0010);
        OP_LSR: check_alu(op, 16'h7fcc, 4'b0100);
        OP_LSL: check_alu(op, 16'hff98, 4'b0010);
        OP_RSR: check_alu(op, 16'h8ff9, 4'b0110);
        OP_RSL: check_alu(op, 16'hff98, 4'b0010);
        default: ;
      endcase
      "compare_test": case (op)
        OP_CMP: check_alu(op, 16'd5, 4'b0110);
        OP_TST: check_alu(op, 16'd5, 4'b0001);
        default: ;
      endcase
      default: ;
    endcase
  endtask

  // Called on a falling edge (or 1 ns later for reset release). Capture the
  // controls that will be sampled at the next rising edge and inspect results
  // at the following falling edge. Count only instructions that retired.
  task automatic tick;
    state_t previous_state;
    logic [5:0] op;
    word_t fallthrough, target;
    logic [1:0] branch_index;
    if (cycles >= TIMEOUT_CYCLES)
      $fatal(1, "FAIL [%s] timeout after %0d cycles, PC=%h IR=%h", program_name, cycles, pc, ir);
    previous_state = state;
    op = ir[15:10];
    fallthrough = pc;
    target = {{(DATA_WIDTH-ADDR_WIDTH){1'b0}}, ir[ADDR_WIDTH-1:0]};
    if ((halted || (pc >= word_t'(MEM_DEPTH))) && dut.imem_re !== 0)
      $fatal(1, "FAIL [%s] unexpected IMEM read with PC=%h halted=%b", program_name, pc, halted);
    if (dut.dmem_we !== 0) begin
      if (dut.dmem_we !== 1 || observed_writes >= expected_writes ||
          {dut.dmem_addr, dut.dmem_wdata} !== write_trace[observed_writes])
        $fatal(1, "FAIL [%s] unexpected write #%0d at DMEM[%0d]=%h, PC=%h",
               program_name, observed_writes+1, dut.dmem_addr, dut.dmem_wdata, pc);
      observed_writes++;
    end
    @(negedge clk);
    cycles++;

    if ((previous_state inside {S_EXEC, S_MEM, S_WB}) && state == S_FETCH) begin
      retired[op] = 1;
      check_alu_steps(op);
      // Observe each return before the caller's POP instructions overwrite X.
      if (program_name == "nested_calls" && op == OP_RET) begin
        case (fallthrough)
          16'h002b: check_registers(16, 70, 90, 16'h0016, 1016, 0); // inner -> outer
          16'h0020: check_registers(17, 42, 84, 16'h0007, 1022, 0); // outer -> main
          default: $fatal(1, "FAIL [%s] unexpected RET at %h", program_name, fallthrough-1);
        endcase
      end
      if (previous_state == S_EXEC && op inside {OP_BRZ, OP_BRN, OP_BRC, OP_BRO, OP_BRA}) begin
        if (op == OP_BRA && pc !== target)
          $fatal(1, "FAIL [%s] BRA from %h: PC=%h expected %h", program_name, fallthrough-1, pc, target);
        if (op != OP_BRA && target != fallthrough) begin
          branch_index = 2'(op - OP_BRZ);
          if (pc === target) taken[branch_index] = 1;
          else if (pc === fallthrough) not_taken[branch_index] = 1;
          else $fatal(1, "FAIL [%s] invalid conditional branch PC=%h", program_name, pc);
          // In the dedicated program all early branches must fall through;
          // all later ones must take the target. Neither path is inferred from DUT FLAGS.
          if (program_name == "branches" && pc !== ((fallthrough <= 7) ? fallthrough : target))
            $fatal(1, "FAIL [%s] incorrect branch outcome at %h", program_name, fallthrough-1);
        end
      end
    end else if (previous_state == S_DECODE && halted === 1 &&
                 halt_cause === HALT_NORMAL && ir[15:10] === OP_HLT) begin
      retired[OP_HLT] = 1;
    end
  endtask

  task automatic finish_program(input word_t exp_a, exp_x, exp_y, exp_pc, exp_sp,
                                 input flags_t exp_flags, input halt_cause_t cause = HALT_NORMAL);
    int halt_cycle;
    rst = 0;
    #1;
    while (halted !== 1) tick();
    halt_cycle = cycles;
    // Include two hold cycles so late writes or state changes are also detected.
    repeat (3) begin
      if (halted !== 1 || halt_cause !== cause)
        $fatal(1, "FAIL [%s] halted=%b cause=%b expected=%b, PC=%h IR=%h",
               program_name, halted, halt_cause, cause, pc, ir);
      check_registers(exp_a, exp_x, exp_y, exp_pc, exp_sp, exp_flags);
      if (cycles < halt_cycle+2) tick();
    end
    check_memory();
    passed++;
    $display("PASS [%s] cycles=%0d cause=%b writes=%0d", program_name, halt_cycle, cause, observed_writes);
  endtask

  task automatic reset_pending_write;
    load_program("reset_pending_write");
    expect_write(0, 42);
    rst = 0;
    #1;
    // Wait for the second STORE to request its write, then cancel before posedge.
    while (!(observed_writes == 1 && dut.dmem_we === 1)) begin
      if (halted !== 0) $fatal(1, "FAIL [%s] halted before pending STORE", program_name);
      tick();
    end
    check_registers(16'hffff, 42, 7, 5, SP_INIT, 4'b0010);
    if (state !== S_MEM || ir !== 16'h5200 || dut.dmem_addr !== 0 || dut.dmem_wdata !== 7)
      $fatal(1, "FAIL [%s] wrong pending write", program_name);
    check_memory();
    rst = 1;
    #1;
    if (dut.dmem_we !== 0 || dut.imem_re !== 0)
      $fatal(1, "FAIL [%s] reset did not suppress memory enables before posedge", program_name);
    repeat (2) @(negedge clk);
    check_registers(0, 0, 0, 0, SP_INIT, 0);
    if (state !== S_FETCH || halted !== 0 || halt_cause !== HALT_NORMAL)
      $fatal(1, "FAIL [%s] reset did not restore CPU status", program_name);
    check_memory();
    passed++;
    $display("PASS [%s] pending STORE canceled, FLAGS 0010 -> 0000, DMEM[0] remains 42", program_name);
  endtask

  initial begin
    passed = 0;
    retired = 0;
    taken = 0;
    not_taken = 0;

    load_program("arithmetic");
    finish_program(16'hffff, 16'hfff9, 3, 11, SP_INIT, 4'b0110);
    load_program("logic_shift_rotate");
    finish_program(16'hff98, 16'h005a, 16'h003c, 12, SP_INIT, 4'b0010);
    load_program("compare_test");
    finish_program(5, 5, 8, 6, SP_INIT, 4'b0001);
    load_program("branches");
    finish_program(16'h7fff, 1, 0, 25, SP_INIT, 4'b1000);
    if (taken != 4'b1111 || not_taken != 4'b1111)
      $fatal(1, "FAIL [branches] taken=%b not_taken=%b", taken, not_taken);
    load_program("sum_1_to_5");
    finish_program(15, 0, 15, 12, SP_INIT, 4'b0001);

    load_program("direct_memory");
    expect_write(0, 255);
    expect_write(511, 16'hff00);
    finish_program(255, 16'hff00, 255, 9, SP_INIT, 0);
    load_program("lifo");
    expect_write(1023, 11);
    expect_write(1022, 22);
    finish_program(0, 22, 11, 7, SP_INIT, 0);
    load_program("add2");
    expect_write(1023, 0);   // return slot
    expect_write(1022, 20);  // arg2
    expect_write(1021, 10);  // arg1
    expect_write(1020, 7);   // return PC
    expect_write(1019, 10);  // saved X
    expect_write(1018, 0);   // saved Y
    expect_write(1023, 30);  // written by callee
    finish_program(30, 30, 0, 11, SP_INIT, 0);
    load_program("nested_calls");
    expect_write(1023, 0);        // outer return slot
    expect_write(1022, 7);        // outer arg1
    expect_write(1021, 16'h0007); // return PC to main
    expect_write(1020, 42);       // main's saved X
    expect_write(1019, 84);       // main's saved Y
    expect_write(1018, 0);        // inner return slot
    expect_write(1017, 9);        // inner arg2
    expect_write(1016, 7);        // inner arg1
    expect_write(1015, 16'h0016); // return PC to outer
    expect_write(1014, 70);       // outer's saved X
    expect_write(1013, 90);       // outer's saved Y
    expect_write(1018, 16);       // inner result
    expect_write(1023, 17);       // outer result
    finish_program(17, 17, 84, 16'h000b, SP_INIT, 0);

    // Coverage is from normal programs only. Faults and canceled writes cannot fill gaps.
    if (retired != LEGAL || $countones(retired) != 34)
      $fatal(1, "FAIL [opcode coverage] missing=%h unexpected=%h", LEGAL & ~retired, retired & ~LEGAL);
    $display("PASS [opcode coverage] %0d/34 retired; all four conditional branches taken and not taken",
             $countones(retired));

    load_program("fault_illegal");
    finish_program(16'hffff, 3, 0, 3, SP_INIT, 4'b0010, HALT_ILLEGAL);
    load_program("fault_underflow");
    finish_program(16'hffff, 0, 42, 3, SP_INIT, 4'b0010, HALT_STACK);
    load_program("fault_overflow");
    for (int addr = int'(STACK_TOP); addr >= int'(STACK_BASE); addr--) expect_write(addr, 90);
    finish_program(0, 90, 0, 3, STACK_BASE, 4'b0001, HALT_STACK);
    load_program("fault_negative_offset");
    expect_write(1023, 7);
    finish_program(0, 7, 42, 4, STACK_TOP, 0, HALT_STACK);
    load_program("fault_high_offset");
    expect_write(1023, 7);
    finish_program(0, 7, 42, 4, STACK_TOP, 0, HALT_STACK);
    load_program("fault_pc_fallthrough");
    finish_program(1, 0, 0, 1024, SP_INIT, 0, HALT_PC);
    load_program("fault_corrupt_return");
    expect_write(1023, 1);
    expect_write(1023, 16'hffff);
    finish_program(0, 16'hffff, 0, 16'hffff, SP_INIT, 0, HALT_PC);
    load_program("halt_last_address");
    finish_program(0, 0, 0, 1024, SP_INIT, 0);
    reset_pending_write();

    $display("PASS: tb_cpu_integration (%0d programs, 34/34 opcodes retired)", passed);
    $finish;
  end
endmodule : tb_cpu_integration
