# 16-bit General Purpose Processor

A SystemVerilog implementation of a 16-bit accumulator-based CPU with 34 legal opcodes and a six-state, multi-cycle controller. The [ISA](docs/isa.md) defines the encodings, flags and calling convention. The [architecture specification](docs/architecture.md) contains the datapath block diagram, the FSM diagram, control tables and cycle counts.

## Project layout

| Path | Contents |
| --- | --- |
| `rtl/cpu_pkg.sv` | Shared opcode, ALU, flag, state and selector definitions |
| `rtl/cpu_top.sv`, `rtl/control_unit.sv`, `rtl/datapath.sv` | CPU wrapper, instruction sequencing, registers and address checks |
| `rtl/alu.sv`, `rtl/sign_ext_9to16.sv` | Arithmetic/logic and immediate sign extension |
| `rtl/instr_mem.sv`, `rtl/data_mem.sv` | Registered instruction ROM and single-port data RAM |
| `tb/tb_*.sv` | Six unit benches, the smoke bench, and the program/fault integration bench |
| `tb/programs/` | 18 assembly/hex pairs, the smoke program, and a memory initialization fixture |
| `sim/` | Verilator and ModelSim/Questa runners and a dedicated waveform runner |

## Architecture summary

`cpu_top` exposes `clk`, `rst`, `halted`, and `halt_cause`. It connects the controller and datapath to separate 1024 × 16-bit instruction and data memories. `IMEM_INIT_FILE` and `DMEM_INIT_FILE` are optional `$readmemh` images; an empty filename does not initialize memory. The datapath holds `A`, `X`, `Y`, `PC`, `SP`, and `FLAGS={O,C,N,Z}`, plus internal `IR` and `MAR`.

The FSM fetches and increments PC in `S_FETCH`, latches the fetched instruction in `S_DECODE`, and executes it in `S_EXEC`. Memory instructions latch a validated address into MAR before `S_MEM`. Loads, pops, and returns use the registered DMEM result in `S_WB`. Stores finish in `S_MEM`. The CPU stays in `S_HALT` until reset; halt causes are `00` (HLT), `01` (stack fault), `10` (illegal opcode), and `11` (invalid PC).

Reset is synchronous and active high. It clears the registers and halt status, sets SP to 1024, and suppresses instruction reads and writes to registers and DMEM while asserted. Memory contents are preserved. DMEM addresses 0–511 are for direct data access; 512–1023 form the full-descending stack. `JMP` pushes the already incremented PC, and `RET` restores PC and increments SP. `LDS`/`STS` check that the address lies in the allocated stack, not that it belongs to a particular frame.

## Compile and simulate

The verified environment was **Fedora Linux 45 with Verilator 5.046**. The Bash runners require Verilator, GNU Make, and a C++ compiler with coroutine support for `--timing`. Run from the repository root:

```bash
./sim/run_all.sh                     # Build and run all eight benches
./sim/run_cpu.sh                     # Build and run the controller and CPU smoke benches
```

The scripts compile `cpu_pkg.sv` before dependent modules, select the testbench top, and run from the project root so relative hex paths resolve. The full runner defaults to `obj_dir/`. To rebuild without reusing or deleting existing artifacts:

```bash
mkdir -p obj_dir
BUILD_DIR="$(mktemp -d obj_dir/clean.XXXXXX)" ./sim/run_all.sh
```

For a standalone build, compile `rtl/cpu_pkg.sv` first, then the remaining `rtl/*.sv` modules without duplicating the package, and select `cpu_top` as the top. Supply an instruction image for execution, and initialize any data that the program reads before writing it.

### ModelSim / Questa

From the project root:

```bash
vsim -c -do 'do sim/run_all.do; quit -code 0 -f'
```

Focused `.do` scripts are also provided for ALU/sign extension, memories, datapath and controller/smoke tests. The CPU scripts request hierarchical visibility for testbench observation. The scripts were reviewed statically; **ModelSim/Questa compatibility is unverified** because `vsim` was not available for the delivery audit.

### Smoke waveform in GTKWave

```bash
./sim/run_cpu_wave.sh
gtkwave obj_dir/tb_cpu_wave/cpu.vcd
```

The runner compiles `tb_cpu` with VCD tracing, executes the same self-checking smoke test, and requires a nonempty VCD. Ordinary regressions do not request a dump. In GTKWave, expand `tb_cpu.dut` and add `clk`, `rst`, `halted`, `halt_cause`, `u_control.state`, the datapath `pc_out`, `ir_out`, `a_out`, `x_out`, and `y_out`, and the top-level `flags`, `dmem_we`, `dmem_addr`, `dmem_wdata`, and `dmem_rdata`. Use hexadecimal radix for data and addresses. Look for the write of `fff9` to `1ff`, the subsequent load, and the normal halt followed by reset (`FLAGS: 0010 → 0000`).

## Verified delivery results

All eight benches were built in a fresh directory and executed with Verilator 5.046 on Fedora Linux 45.

| Testbench | Result |
| --- | --- |
| `tb_alu` | 101/101 checks |
| `tb_sign_ext` | 512/512 vectors |
| `tb_instr_mem` | 24/24 checks |
| `tb_data_mem` | 64/64 checks |
| `tb_datapath` | 83/83 checks |
| `tb_control_unit` | 621 cycle checks, including 34 legal and 30 reserved encodings |
| `tb_cpu` | Normal halt in 26 cycles; `A = X = Y = DMEM[511] = fff9`; FLAGS reset checked |
| `tb_cpu_integration` | 18/18 programs; 34/34 legal opcodes retired |

The dedicated VCD run also passed the smoke test, generated a nonempty trace, and the trace was parsed with `vcd2fst`.

### Instruction and program coverage

| Program(s) | What is checked |
| --- | --- |
| `arithmetic` | `ADD`, `SUB`, `MUL`, `DIV`, `MOD`, `INC`, `DEC`: each intermediate accumulator result and flags. The ALU unit bench separately checks overflow, zero divisors and signed edge cases. |
| `logic_shift_rotate` | `AND`, `OR`, `XOR`, `NOT`, `LSR`, `LSL`, `RSR`, `RSL`: intermediate results and flags, including shifted-out bits. |
| `compare_test` | `CMP` and `TST` change flags without changing A. |
| `branches`, `sum_1_to_5` | `BRZ`, `BRN`, `BRC`, `BRO` each taken and not taken, `BRA` target, and a loop producing 15. |
| `direct_memory`, `smoke_test` | All three `MOV` encodings; `LOAD`/`STORE` at 0 and 511; transfer results, write data and final state. |
| `lifo`, `add2`, `nested_calls` | `PUSH`/`POP` LIFO and SP restoration; `JMP`/`RET` return addresses; `add2(10,20)` returns 30 through the stack. `outer(7)` calls `inner(7,9)`, receives 16 from the inner return slot, and returns 17 through its own slot. Both calls pass arguments on the stack and restore X/Y before caller cleanup. |
| `fault_*`, `halt_last_address`, `reset_pending_write` | Illegal opcode; empty/full stack; negative and too-high stack offsets; PC fall-through and corrupt return target; `HLT` at 1023; pending store canceled and nonzero FLAGS cleared. |

The integration bench checks expected write addresses/data in order and compares all of DMEM. Stack overflow commits 512 pushes and rejects the 513th. The corrupt `RET` test writes the bad address by instruction, not by forcing PC. Timed runs and final register checks distinguish expected halts from early stops. Recursion is not exercised; nested nonrecursive calls are.

## Synthesis and delivery limits

The RTL was reviewed, **not synthesized**. The controller/datapath use edge-triggered registers and combinational defaults; RAMs use synchronous read/write templates and are not cleared by CPU reset. String parameters and `initial $readmemh` support depend on the target and tool; check ROM/RAM initialization and inference on the intended device. Combinational signed `DIV`/`MOD` may dominate area or timing; `MUL` mapping also depends on the target. No timing closure, device fit, formal verification, or hardware execution is claimed.
