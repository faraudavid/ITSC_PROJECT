# 16-Bit General Purpose Processor — Architecture Specification

> **Scope:** Architecture specification for the delivered SystemVerilog design. Companion document: [isa.md](isa.md).
> See the [README](../README.md) for verified simulation results and portability limits.

---

## 1. Architecture Overview

The processor uses a **simple accumulator-based Harvard architecture** controlled by a **multi-cycle finite-state machine (FSM)**:

- **Separate memories:** `1024 × 16-bit` Instruction Memory (`IMEM`) and `1024 × 16-bit` Data Memory (`DMEM`, with addresses `512–1023` reserved for the downward-growing stack).
- **Synchronous memory interfaces:** Both `IMEM` and `DMEM` register their read data on `posedge clk` (1-cycle read latency). The interfaces are designed to allow block RAM inference; mapping depends on the synthesis tool and target.
- **Top-level decomposition:** `cpu_top` connects `control_unit`, `datapath` (containing `alu` and `sign_ext_9to16`), `instr_mem`, and `data_mem`.
- **No unnecessary pipelining, caches, or bus abstractions:** Every instruction retires cleanly before the next fetch begins.

### Top-Level External Ports (`cpu_top`)

| Port | Dir | Width | Description |
|---|---|---:|---|
| `clk` | in | 1 | System clock (rising-edge triggered) |
| `rst` | in | 1 | Active-high synchronous reset |
| `halted` | out | 1 | Asserted continuously once FSM enters `S_HALT` |
| `halt_cause` | out | 2 | `2'b00` = normal/`HLT`, `2'b01` = stack error, `2'b10` = illegal opcode, `2'b11` = `PC` out of bounds |

---

## 2. Reset Behaviour & Initial State

Reset (`rst`) is **active-high and synchronous** (`always_ff @(posedge clk)`), and **takes priority over normal FSM execution** in every state. While `rst == 1'b1`, the Control Unit suppresses instruction-memory read requests (`imem_re = 1'b0`), data-memory writes (`dmem_we = 1'b0`), and all register write enables. On the rising clock edge when `rst == 1'b1`:

| Element | Reset Value | Scope |
|---|---|---|
| `A`, `X`, `Y` | `16'h0000` | Architectural |
| `PC` | `16'h0000` | Architectural (`IMEM[0]` fetched first) |
| `SP` | `16'h0400` (`1024`) | Architectural (full-descending empty stack) |
| `FLAGS` (`{O,C,N,Z}`) | `4'b0000` | Architectural |
| `IR` | `16'h0000` | Internal |
| `MAR` | `16'h0000` | Internal |
| `state` | `S_FETCH` | Control FSM |
| `halted` | `1'b0` | Status output |
| `halt_cause` | `2'b00` | Status output |
| `IMEM`, `DMEM` | *Unchanged* | Contents preserved (`$readmemh` preloaded images stay intact) |

> **Simulation note:** No default ROM fill is guaranteed. A zero-filled word executes as `ADD X`. Normal test paths deliberately reach `HLT` (`16'hFC00`); fault test paths may end at a fault instead. The integration bench fills unspecified words with `HLT` before loading each image.

---

## 3. Datapath Design

### 3.1 Block Diagram

```mermaid
flowchart LR
    subgraph MEM["Harvard Memories (1024 x 16-bit each)"]
        IMEM["IMEM (sync read)"]
        DMEM["DMEM (sync R/W; stack 512..1023)"]
    end

    subgraph CTRL["Control Unit"]
        CU["6-State FSM & Decoder"]
    end

    subgraph DP["Datapath"]
        PC["PC (16b) & pc_next (+1)"]
        IR["IR (16b)"]
        SP["SP (16b), sp_inc (+1), sp_dec (-1)"]
        MAR["MAR (16b)"]
        SEXT["Sign Extender (9b -> 16b)"]
        REG["X (16b), Y (16b) + r Mux"]
        ACC["A (16b) Accumulator"]
        ALU["16-bit ALU"]
        FLG["FLAGS {O,C,N,Z} (4b)"]
        ADDR["Address Calc (SP + sext, zext)"]
        WD["DMEM write-data mux"]
    end

    PC -->|"PC[9:0]"| IMEM
    IMEM -->|"imem_rdata"| IR
    IMEM -->|"dec_opcode = imem_rdata[15:10]"| CU
    IR -->|"ir_opcode = IR[15:10]"| CU
    IR -->|"r [9]"| REG
    IR -->|"imm9 [8:0]"| SEXT
    IR -->|"imm9 [8:0]"| ADDR
    IR -->|"shamt [3:0]"| ALU
    IR -->|"addr10 [9:0]"| PC

    SEXT -->|"sext_imm"| REG
    SEXT -->|"sext_imm"| ADDR
    SP --> ADDR
    ADDR -->|"eff_addr"| MAR
    SP -->|"SP or sp_dec"| MAR
    MAR -->|"MAR (sp_dec)"| SP
    MAR -->|"MAR[9:0]"| DMEM

    REG -->|"reg_r_val"| ALU
    REG -->|"reg_r_val"| ACC
    REG -->|"reg_r_val"| WD
    PC -->|"already incremented PC (return address)"| WD
    WD -->|"dmem_wdata"| DMEM

    ACC -->|"A"| ALU
    ALU -->|"alu_result"| ACC
    ALU -->|"alu_flags"| FLG
    FLG -->|"flags[3:0]"| CU

    ACC -->|"A"| REG
    DMEM -->|"dmem_rdata"| REG
    DMEM -->|"dmem_rdata"| PC

    PC -->|"pc_ok"| CU
    ADDR -->|"sp_off_ok"| CU
    SP -->|"sp_dec_ok, sp_cur_ok"| CU
    CU -.->|"control signals"| DP
    CU -.->|"imem_re"| IMEM
    CU -.->|"dmem_we"| DMEM
```

### 3.2 Registers (Architectural + Internal)

| Register | Width | Purpose |
|---|---:|---|
| `A` | 16 | Accumulator; feeds `ALU.a` and receives ALU results or `R[r]` (`MOV A, r` / `OP_MOV_TO_A`) |
| `X`, `Y` | 16 each | General-purpose registers selected by `IR[9]` (`0 = X`, `1 = Y`) |
| `PC` | 16 | Program Counter; feeds `imem_addr = PC[9:0]` |
| `SP` | 16 | Stack Pointer; reset to `16'h0400` (`1024`) |
| `FLAGS` | 4 | `{O, C, N, Z}`; updated strictly on `flags_we` |
| `IR` | 16 | Internal Instruction Register; latches `imem_rdata` in `S_DECODE` so control/datapath fields stay stable across later states |
| `MAR` | 16 | Internal Memory Address Register; latches the validated effective `DMEM` address in `S_EXEC` and drives `dmem_addr = MAR[9:0]` during `S_MEM` |

No separate `MDR` register is needed because `DMEM` already registers `dmem_rdata` on `posedge clk` during `S_MEM`, making it directly available throughout `S_WB`.

### 3.3 Combinational Units & Derived Signals

| Unit / Signal | Expression | Purpose |
|---|---|---|
| `sign_ext_9to16` | `{{7{IR[8]}}, IR[8:0]}` | 9-bit signed immediate to 16-bit (`MOV r, imm9` / `OP_MOV_IMM`, `LDS`, `STS`) |
| `zext_imm` | `{7'b0, IR[8:0]}` | Direct data address `0..511` (`LOAD`, `STORE`) |
| `target_addr` | `{6'b0, IR[9:0]}` | Absolute instruction target `0..1023` (`BR*`, `JMP`) |
| `reg_r_val` | `IR[9] ? Y : X` | Read mux for `X`/`Y` |
| `pc_next` | `PC + 16'd1` | Next sequential instruction address |
| `sp_dec` | `SP - 16'd1` | Pre-decremented address for `PUSH` / `JMP` |
| `sp_inc` | `SP + 16'd1` | Post-incremented `SP` for `POP` / `RET` |
| `sp_off` | `SP + sext_imm` | Stack-relative address for `LDS` / `STS` |
| `pc_ok` | `PC[15:10] == 6'b000000` | True iff `0 ≤ PC ≤ 1023` |
| `sp_off_ok` | `(sp_off >= SP) && (sp_off[15:9] == 7'b0000_001)` | True iff `SP ≤ sp_off ≤ 1023` and `sp_off ≥ 512` (allocated stack only; no per-frame isolation) |
| `sp_dec_ok` | `sp_dec[15:9] == 7'b0000_001` | True iff `512 ≤ sp_dec ≤ 1023` |
| `sp_cur_ok` | `SP[15:9] == 7'b0000_001` | True iff `512 ≤ SP ≤ 1023` |

> **Why separate address adders instead of reusing the ALU?** Keeping `pc_next`, `sp_dec`, `sp_inc`, and `sp_off` as simple 1-line expressions in `datapath.sv` keeps `alu.sv` strictly focused on ISA operations (`a`, `b`, `shamt`, `alu_op` → `result`, `flags`), eliminates extra ALU input muxes, and makes it impossible for address math to accidentally corrupt `FLAGS`.

### 3.4 16-Bit ALU (`alu.sv`)

Purely combinational module implementing all 17 flag-updating operations:

| Input / Output | Width | Description |
|---|---:|---|
| `a` | 16 | Connected to accumulator `A` |
| `b` | 16 | Connected to `reg_r_val` (`X` or `Y`) |
| `shamt` | 4 | Connected to `IR[3:0]` |
| `alu_op` | 5 | Operation select (`cpu_pkg::alu_op_t`: 17 ops — `ADD`, `SUB`, `MUL`, `DIV`, `MOD`, `INC`, `DEC`, `AND`, `OR`, `XOR`, `NOT`, `LSR`, `LSL`, `RSR`, `RSL`, `CMP`, `TST`) |
| `result` | 16 | Result written to `A` (ignored for `CMP`/`TST`) |
| `flags` | 4 | Computed `{O, C, N, Z}` (see [isa.md §4.2](isa.md#42-per-instruction-flag-formulas)) |

> **Synthesis note for `DIV`/`MOD`:** Using explicit zero and `INT16_MIN / -1` guards around `$signed(a) / $signed(b)` and `$signed(a) % $signed(b)` keeps `alu.sv` simple, readable, and synthesizable. If a future FPGA target fails timing on a single-cycle 16-bit divider path, `DIV`/`MOD` can later be split into a multi-cycle iterative divider without changing the ISA or `cpu_top` ports.

### 3.5 Register Writeback Multiplexers

| Register | Write Enable | Source Select (`enum`) | Candidate Sources |
|---|---|---|---|
| `A` | `a_we` | `a_src` (1b) | `A_ALU` (`alu_result`), `A_REG` (`reg_r_val`) |
| `X` / `Y` | `r_we` (selects `X` if `~IR[9]`, `Y` if `IR[9]`) | `r_src` (2b) | `R_SEXT` (`sext_imm`), `R_ACC` (`A`), `R_MEM` (`dmem_rdata`) |
| `PC` | `pc_we` | `pc_src` (2b) | `PC_INC` (`pc_next`), `PC_TARGET` (`target_addr`), `PC_MEM` (`dmem_rdata`) |
| `SP` | `sp_we` | `sp_src` (1b) | `SP_MAR` (`MAR`, holding `sp_dec`), `SP_INC` (`sp_inc`) |
| `MAR` | `mar_we` | `mar_src` (2b) | `MAR_ZEXT` (`zext_imm`), `MAR_SP_OFF` (`sp_off`), `MAR_SP_DEC` (`sp_dec`), `MAR_SP_CUR` (`SP`) |
| `IR` | `ir_we` | — | `imem_rdata` |
| `FLAGS` | `flags_we` | — | `alu_flags` |

Data Memory write data mux:
- `dmem_addr = MAR[9:0]`
- `dmem_wdata = (wdata_src == WD_PC) ? PC : reg_r_val` (`WD_PC` used only by `JMP` to push `PC_next`).

### 3.6 Memory Timing Contract

- **`instr_mem.sv`:** Single synchronous read port: on `posedge clk`, if `imem_re` is high (and `rst` is low), `imem_rdata <= mem[imem_addr]`. While `rst == 1'b1`, `imem_re` is forced low so no read request occurs and memory contents are preserved.
- **`data_mem.sv`:** Single synchronous read/write port: on `posedge clk`, if `dmem_we` is high (and `rst` is low), `mem[dmem_addr] <= dmem_wdata`; else `dmem_rdata <= mem[dmem_addr]`. There is no data-memory read enable: reads can occur in reset or idle cycles, but only `S_WB` consumes the result for a load, pop, or return. Reset suppresses writes and preserves memory contents. Read and write never occur simultaneously.

---

## 4. Control Unit FSM (`control_unit.sv`)

### 4.1 State Encoding & Diagram

6 states (`typedef enum logic [2:0] state_t`): `S_FETCH`, `S_DECODE`, `S_EXEC`, `S_MEM`, `S_WB`, `S_HALT`.

```mermaid
stateDiagram-v2
    [*] --> S_FETCH : synchronous reset
    S_FETCH --> S_DECODE : pc_ok = 1
    S_FETCH --> S_HALT : pc_ok = 0 (cause=11)

    S_DECODE --> S_HALT : HLT (cause=00) or illegal (cause=10)
    S_DECODE --> S_EXEC : valid non-HLT opcode

    S_EXEC --> S_FETCH : ALU, CMP, TST, MOV, BR*
    S_EXEC --> S_MEM : LOAD, STORE, LDS/STS/PUSH/POP/JMP/RET (bounds ok)
    S_EXEC --> S_HALT : LDS/STS/PUSH/POP/JMP/RET (bounds err, cause=01)

    S_MEM --> S_FETCH : STORE, STS, PUSH, JMP
    S_MEM --> S_WB : LOAD, LDS, POP, RET

    S_WB --> S_FETCH : LOAD, LDS, POP, RET

    S_HALT --> S_HALT : hold until rst
```

Reset overrides every transition in the diagram: it suppresses enables while asserted and selects `S_FETCH` at the rising edge, including from `S_HALT`.

### 4.2 State-by-State Actions & Control Signals

All write enables (`ir_we`, `a_we`, `r_we`, `pc_we`, `sp_we`, `mar_we`, `flags_we`, `imem_re`, `dmem_we`) default to `1'b0` in every state unless listed below. When `rst == 1'b1`, reset overrides all states: every enable (including `imem_re` and `dmem_we`) is forced to `1'b0`, registers load their reset values, and `state <= S_FETCH` on `posedge clk`.

| State | Active Instruction(s) | Asserted Controls & Transfers | Next State |
|---|---|---|---|
| `S_FETCH` | All (`pc_ok == 1`) | `imem_re = 1`, `pc_we = 1`, `pc_src = PC_INC` (`imem_rdata <= IMEM[PC[9:0]]`, `PC <= PC + 1`) | `S_DECODE` |
| `S_FETCH` | Fault (`pc_ok == 0`) | `halted <= 1`, `halt_cause <= 2'b11` (no `IMEM` read, `PC` unchanged) | `S_HALT` |
| `S_DECODE` | `HLT` (`dec_opcode == 0x3F`) | `ir_we = 1`, `halted <= 1`, `halt_cause <= 2'b00` (`PC` remains `hlt_addr + 1`) | `S_HALT` |
| `S_DECODE` | Illegal `dec_opcode` | `ir_we = 1`, `halted <= 1`, `halt_cause <= 2'b10` (`PC` remains `inst_addr + 1`; no rollback) | `S_HALT` |
| `S_DECODE` | All other valid opcodes | `ir_we = 1` (`IR <= imem_rdata`) | `S_EXEC` |
| `S_EXEC` | `ADD, SUB, MUL, DIV, MOD, INC, DEC, AND, OR, XOR, NOT, LSR, LSL, RSR, RSL` | `alu_op` set, `a_we = 1`, `a_src = A_ALU`, `flags_we = 1` | `S_FETCH` |
| `S_EXEC` | `CMP`, `TST` | `alu_op = ALU_CMP`/`ALU_TST`, `flags_we = 1` (`a_we = 0`) | `S_FETCH` |
| `S_EXEC` | `MOV r, imm9` (`OP_MOV_IMM`) | `r_we = 1`, `r_src = R_SEXT` | `S_FETCH` |
| `S_EXEC` | `MOV A, r` (`OP_MOV_TO_A`) | `a_we = 1`, `a_src = A_REG` | `S_FETCH` |
| `S_EXEC` | `MOV r, A` (`OP_MOV_FROM_A`) | `r_we = 1`, `r_src = R_ACC` | `S_FETCH` |
| `S_EXEC` | `BRZ`, `BRN`, `BRC`, `BRO`, `BRA` | If condition true: `pc_we = 1`, `pc_src = PC_TARGET` | `S_FETCH` |
| `S_EXEC` | `LOAD`, `STORE` | `mar_we = 1`, `mar_src = MAR_ZEXT` | `S_MEM` |
| `S_EXEC` | `LDS`, `STS` | If `sp_off_ok`: `mar_we = 1`, `mar_src = MAR_SP_OFF` → `S_MEM`; else `halted <= 1`, `halt_cause <= 2'b01` (`PC` remains `inst_addr + 1`; no rollback) → `S_HALT` | `S_MEM` / `S_HALT` |
| `S_EXEC` | `PUSH`, `JMP` | If `sp_dec_ok`: `mar_we = 1`, `mar_src = MAR_SP_DEC` → `S_MEM`; else `halted <= 1`, `halt_cause <= 2'b01` (`PC` remains `inst_addr + 1`; no rollback) → `S_HALT` | `S_MEM` / `S_HALT` |
| `S_EXEC` | `POP`, `RET` | If `sp_cur_ok`: `mar_we = 1`, `mar_src = MAR_SP_CUR` → `S_MEM`; else `halted <= 1`, `halt_cause <= 2'b01` (`PC` remains `inst_addr + 1`; no rollback) → `S_HALT` | `S_MEM` / `S_HALT` |
| `S_MEM` | `STORE`, `STS` | `dmem_we = 1`, `wdata_src = WD_REG` | `S_FETCH` |
| `S_MEM` | `PUSH` | `dmem_we = 1`, `wdata_src = WD_REG`, `sp_we = 1`, `sp_src = SP_MAR` | `S_FETCH` |
| `S_MEM` | `JMP` | `dmem_we = 1`, `wdata_src = WD_PC`, `sp_we = 1`, `sp_src = SP_MAR`, `pc_we = 1`, `pc_src = PC_TARGET` | `S_FETCH` |
| `S_MEM` | `LOAD`, `LDS`, `POP`, `RET` | `dmem_we = 0` (`dmem_rdata <= DMEM[MAR[9:0]]`) | `S_WB` |
| `S_WB` | `LOAD`, `LDS` | `r_we = 1`, `r_src = R_MEM` | `S_FETCH` |
| `S_WB` | `POP` | `r_we = 1`, `r_src = R_MEM`, `sp_we = 1`, `sp_src = SP_INC` | `S_FETCH` |
| `S_WB` | `RET` | `pc_we = 1`, `pc_src = PC_MEM`, `sp_we = 1`, `sp_src = SP_INC` | `S_FETCH` |
| `S_HALT` | Halted | All write enables `0`; `halted` stays `1`; `halt_cause` latched | `S_HALT` |

### 4.3 Branch Condition Logic

Evaluated combinationally inside `control_unit.sv` during `S_EXEC` using `flags = {O, C, N, Z}`:

- `BRZ`: `flags[0]` (`Z == 1`)
- `BRN`: `flags[1]` (`N == 1`)
- `BRC`: `flags[2]` (`C == 1`)
- `BRO`: `flags[3]` (`O == 1`)
- `BRA`: `1'b1` (unconditional)

### 4.4 Cycle Count (CPI) per Instruction

| Instruction Class | State Sequence | Cycles |
|---|---|---:|
| ALU, `CMP`, `TST`, `MOV` (`OP_MOV_IMM`, `OP_MOV_TO_A`, `OP_MOV_FROM_A`), `BR*` | `S_FETCH → S_DECODE → S_EXEC → S_FETCH` | **3** |
| `STORE`, `STS`, `PUSH`, `JMP` | `S_FETCH → S_DECODE → S_EXEC → S_MEM → S_FETCH` | **4** |
| `LOAD`, `LDS`, `POP`, `RET` | `S_FETCH → S_DECODE → S_EXEC → S_MEM → S_WB → S_FETCH` | **5** |
| `HLT`, illegal opcode | `S_FETCH → S_DECODE → S_HALT` | **2** (halts) |
| `PC` out of range | `S_FETCH → S_HALT` | **1** (halts) |
| Stack bounds error | `S_FETCH → S_DECODE → S_EXEC → S_HALT` | **3** (halts) |

### 4.5 Corner-Case Verification Check

- **Branch taken vs. not taken:** `S_FETCH` advances `PC` to `branch_addr + 1`. If taken in `S_EXEC`, `PC` is overwritten with `{6'b0, addr10}`; if not taken, `PC` remains `branch_addr + 1`.
- **`JMP` / `RET` pairing:** In `S_MEM` of `JMP`, `PC` still holds `call_addr + 1` (set in `S_FETCH`), so `wdata_src = WD_PC` writes `call_addr + 1` to `DMEM[SP-1]` on the same rising edge that updates `SP <= MAR` and `PC <= target_addr`. On `RET`, `S_WB` restores `PC <= call_addr + 1` and increments `SP <= SP + 1`.
- **`PC` on faults (no rollback):** If `pc_ok == 0` in `S_FETCH`, the CPU halts before reading `IMEM` or incrementing `PC`, leaving `PC` at the faulting address. For faults detected in `S_DECODE` (illegal opcode) or `S_EXEC` (stack overflow, stack underflow, or `LDS`/`STS` out-of-bounds), `PC` was already incremented during `S_FETCH` and remains at `inst_addr + 1` (no `PC` rollback is implemented).
- **`HLT` at address `1023`:** `S_FETCH` succeeds (`pc_ok == 1` for `1023`), increments `PC` to `1024`, and `S_DECODE` transitions cleanly to `S_HALT` with `halt_cause == 2'b00` (no spurious `pc_err`).
- **Corrupted `RET` target:** If `RET` loads a value `≥ 1024` into `PC` during `S_WB`, the next `S_FETCH` sees `pc_ok == 0` and halts safely with `halt_cause == 2'b11` before reading `IMEM`.
- **Single-cycle `S_DECODE` opcode inspection:** `control_unit` reads `dec_opcode = imem_rdata[15:10]` in `S_DECODE` (before `IR` updates at the clock edge) and `ir_opcode = IR[15:10]` in `S_EXEC`/`S_MEM`/`S_WB`, avoiding an extra wait cycle while keeping `IR` cleanly registered.

---

## 5. Delivered Implementation and Verification

```text
ITSC_Project/
├── README.md
├── docs/
│   ├── isa.md                 # Complete ISA specification
│   └── architecture.md        # Datapath, FSM, and project structure specification
├── rtl/
│   ├── cpu_pkg.sv             # Shared constants (MEM_DEPTH, STACK_BASE, SP_INIT), opcode/ALU/FSM enums
│   ├── alu.sv                 # 16-bit combinational ALU and {O, C, N, Z} flag logic
│   ├── sign_ext_9to16.sv      # 9-bit to 16-bit sign extension unit
│   ├── instr_mem.sv           # 1024 x 16-bit synchronous-read instruction memory ($readmemh init)
│   ├── data_mem.sv            # 1024 x 16-bit synchronous R/W data memory (optional $readmemh init)
│   ├── control_unit.sv        # 6-state multi-cycle FSM and instruction decoder
│   ├── datapath.sv            # Registers (A, X, Y, PC, SP, IR, MAR, FLAGS), muxes, addr/bounds logic
│   └── cpu_top.sv             # Top-level Harvard processor wrapper
├── tb/
│   ├── tb_*.sv                # Eight unit and integration testbenches
│   ├── tb_cpu.sv              # Smoke program and reset check
│   ├── tb_cpu_integration.sv  # Demonstrations, fault tests, and opcode coverage
│   └── programs/              # Assembly listings and .hex program images
└── sim/
    ├── run_all.sh             # Full Verilator regression
    ├── run_all.do             # ModelSim/Questa regression script
    ├── run_cpu_wave.sh        # Verilator VCD capture for the CPU smoke test
    └── ...                    # Focused test runners
```

The unit benches check the ALU, sign extension, registered memory timing, datapath and controller independently. The integration bench executes all legal opcodes on `cpu_top`, verifies the documented `add2(10,20)` stack frame and nested calls, and checks fault and reset behavior. Recursion is not exercised by the delivered programs. See the [README coverage table](../README.md#instruction-and-program-coverage) for the mapping from requirements to executable tests.
