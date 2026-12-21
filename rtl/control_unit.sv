// Six-state controller (docs/architecture.md section 4).
module control_unit
  import cpu_pkg::*;
(
  input  logic clk, rst,
  input  logic [5:0] dec_opcode, ir_opcode,
  input  logic [FLAG_WIDTH-1:0] flags,
  input  logic pc_ok, sp_off_ok, sp_dec_ok, sp_cur_ok,
  output logic imem_re, dmem_we,
  output logic ir_we, a_we, r_we, pc_we, sp_we, mar_we, flags_we,
  output alu_op_t alu_op,
  output a_src_t a_src,
  output r_src_t r_src,
  output pc_src_t pc_src,
  output sp_src_t sp_src,
  output mar_src_t mar_src,
  output wdata_src_t wdata_src,
  output logic halted,
  output halt_cause_t halt_cause
);
  state_t state, next_state;
  halt_cause_t next_cause;

  assign halted = (state == S_HALT);

  always_ff @(posedge clk) begin
    if (rst) begin
      state <= S_FETCH;
      halt_cause <= HALT_NORMAL;
    end else begin
      state <= next_state;
      halt_cause <= next_cause;
    end
  end

  always_comb begin
    next_state = S_FETCH;
    next_cause = halt_cause;
    imem_re = 0;
    dmem_we = 0;
    ir_we = 0;
    a_we = 0;
    r_we = 0;
    pc_we = 0;
    sp_we = 0;
    mar_we = 0;
    flags_we = 0;
    alu_op = ALU_ADD;
    a_src = A_ALU;
    r_src = R_SEXT;
    pc_src = PC_INC;
    sp_src = SP_MAR;
    mar_src = MAR_ZEXT;
    wdata_src = WD_REG;

    // Neither RAM has a reset input. Suppress requests before the reset edge.
    if (!rst) begin
      case (state)
        S_FETCH: begin
          if (pc_ok) begin
            imem_re = 1;
            pc_we = 1;
            next_state = S_DECODE;
          end else begin
            next_state = S_HALT;
            next_cause = HALT_PC;
          end
        end

        S_DECODE: begin
          // IR still holds the previous instruction until this cycle ends.
          ir_we = 1;
          case (dec_opcode)
            OP_ADD, OP_SUB, OP_MUL, OP_DIV, OP_MOD, OP_INC, OP_DEC,
            OP_AND, OP_OR, OP_XOR, OP_NOT, OP_LSR, OP_LSL, OP_RSR, OP_RSL,
            OP_CMP, OP_TST, OP_MOV_IMM, OP_MOV_TO_A, OP_MOV_FROM_A,
            OP_BRZ, OP_BRN, OP_BRC, OP_BRO, OP_BRA, OP_LOAD, OP_STORE,
            OP_LDS, OP_STS, OP_PUSH, OP_POP, OP_JMP, OP_RET: next_state = S_EXEC;
            OP_HLT: begin
              next_state = S_HALT;
              next_cause = HALT_NORMAL;
            end
            default: begin
              next_state = S_HALT;
              next_cause = HALT_ILLEGAL;
            end
          endcase
        end

        S_EXEC: begin
          case (ir_opcode)
            OP_MOV_IMM: r_we = 1;
            OP_MOV_TO_A: begin
              a_we = 1;
              a_src = A_REG;
            end
            OP_MOV_FROM_A: begin
              r_we = 1;
              r_src = R_ACC;
            end
            OP_BRZ, OP_BRN, OP_BRC, OP_BRO, OP_BRA: begin
              pc_we = (ir_opcode == OP_BRA) ||
                      (ir_opcode == OP_BRZ && flags[FLAG_Z]) ||
                      (ir_opcode == OP_BRN && flags[FLAG_N]) ||
                      (ir_opcode == OP_BRC && flags[FLAG_C]) ||
                      (ir_opcode == OP_BRO && flags[FLAG_O]);
              if (pc_we) pc_src = PC_TARGET;
            end
            OP_LOAD, OP_STORE, OP_LDS, OP_STS, OP_PUSH, OP_JMP, OP_POP, OP_RET: begin
              case (ir_opcode)
                OP_LDS, OP_STS:  begin mar_src = MAR_SP_OFF; mar_we = sp_off_ok; end
                OP_PUSH, OP_JMP: begin mar_src = MAR_SP_DEC; mar_we = sp_dec_ok; end
                OP_POP, OP_RET:  begin mar_src = MAR_SP_CUR; mar_we = sp_cur_ok; end
                default: mar_we = 1; // Direct address is always in the data half.
              endcase
              if (mar_we) next_state = S_MEM;
              else begin
                next_state = S_HALT;
                next_cause = HALT_STACK;
              end
            end
            default: begin
              // Only ALU instructions remain after decode and the cases above.
              flags_we = 1;
              case (ir_opcode)
                OP_ADD: alu_op = ALU_ADD;
                OP_SUB: alu_op = ALU_SUB;
                OP_MUL: alu_op = ALU_MUL;
                OP_DIV: alu_op = ALU_DIV;
                OP_MOD: alu_op = ALU_MOD;
                OP_INC: alu_op = ALU_INC;
                OP_DEC: alu_op = ALU_DEC;
                OP_AND: alu_op = ALU_AND;
                OP_OR:  alu_op = ALU_OR;
                OP_XOR: alu_op = ALU_XOR;
                OP_NOT: alu_op = ALU_NOT;
                OP_LSR: alu_op = ALU_LSR;
                OP_LSL: alu_op = ALU_LSL;
                OP_RSR: alu_op = ALU_RSR;
                OP_RSL: alu_op = ALU_RSL;
                OP_CMP: alu_op = ALU_CMP;
                OP_TST: alu_op = ALU_TST;
                default: begin
                  flags_we = 0;
                  next_state = S_HALT;
                  next_cause = HALT_ILLEGAL;
                end
              endcase
              a_we = flags_we && ir_opcode != OP_CMP && ir_opcode != OP_TST;
            end
          endcase
        end

        S_MEM: begin
          case (ir_opcode)
            OP_LOAD, OP_LDS, OP_POP, OP_RET: next_state = S_WB;
            OP_STORE, OP_STS: dmem_we = 1;
            OP_PUSH, OP_JMP: begin
              dmem_we = 1;
              sp_we = 1;
              if (ir_opcode == OP_JMP) begin
                // RAM samples the incremented PC before PC takes the target.
                wdata_src = WD_PC;
                pc_we = 1;
                pc_src = PC_TARGET;
              end
            end
            default: begin
              next_state = S_HALT;
              next_cause = HALT_ILLEGAL;
            end
          endcase
        end

        S_WB: begin
          // Registered RAM output is now available.
          if (ir_opcode == OP_POP || ir_opcode == OP_RET) begin
            sp_we = 1;
            sp_src = SP_INC;
          end
          case (ir_opcode)
            OP_LOAD, OP_LDS, OP_POP: begin
              r_we = 1;
              r_src = R_MEM;
            end
            OP_RET: begin
              pc_we = 1;
              pc_src = PC_MEM;
            end
            default: begin
              next_state = S_HALT;
              next_cause = HALT_ILLEGAL;
            end
          endcase
        end

        S_HALT: next_state = S_HALT;
        default: begin
          next_state = S_HALT;
          next_cause = HALT_ILLEGAL;
        end
      endcase
    end
  end
endmodule : control_unit
