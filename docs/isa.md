# 16-Bit General Purpose Processor — ISA Specification

> **Scope:** Instruction set and programmer's model for the SystemVerilog processor. See [architecture.md](architecture.md) for implementation details and the [README](../README.md) for verification status.

---

## 1. Programmer's Model & Reset State

### 1.1 Architectural Registers

All general-purpose and pointer registers are 16 bits wide. Reset is **active-high synchronous** (`rst`) and takes priority over normal FSM execution: while `rst` is asserted, instruction-memory read requests (`imem_re`) and data-memory writes (`dmem_we`) are suppressed.

| Register | Width | Reset Value | Purpose |
|---|---:|---|---|
| `A` | 16 | `16'h0000` | Accumulator (implicit ALU source 1 and ALU destination) |
| `X` | 16 | `16'h0000` | General-purpose register (`r = 0`) |
| `Y` | 16 | `16'h0000` | General-purpose register (`r = 1`) |
| `PC` | 16 | `16'h0000` | Program Counter (word address into Instruction Memory; valid `0..1023`) |
| `SP` | 16 | `16'h0400` (`1024`) | Stack Pointer (full-descending; points to top occupied word when non-empty) |
| `FLAGS` | 4 | `4'b0000` | Status flags `{O, C, N, Z}` (see Section 4) |

Memories are **not** cleared by `rst` (contents are preserved) so ModelSim testbenches can preload `.hex` images before deasserting reset and synthesis can infer standard RAM blocks.

### 1.2 Memory Map (Harvard Architecture)

| Memory | Depth × Width | Word Addresses | Usage |
|---|---:|---|---|
| Instruction Memory (`IMEM`) | 1024 × 16-bit | `0x000–0x3FF` (`0–1023`) | Read-only program storage during execution |
| Data Memory (`DMEM`) — Data | 512 × 16-bit | `0x000–0x1FF` (`0–511`) | General/global data (`LOAD`, `STORE`) |
| Data Memory (`DMEM`) — Stack | 512 × 16-bit | `0x200–0x3FF` (`512–1023`) | Downward-growing stack (`PUSH`, `POP`, `JMP`, `RET`, `LDS`, `STS`) |

> **Stack address invariant:** Every valid stack word address `addr` satisfies `512 ≤ addr ≤ 1023` (`addr[15:9] == 7'b0000_001`). Additionally, `LDS` and `STS` require the effective address to lie within the currently allocated stack (`SP ≤ eff ≤ 1023`); this check does **not** provide per-frame memory isolation.

---

## 2. Instruction Formats

All instructions are 16 bits wide.

### Format A — General (Arithmetic, Logic, Shift/Rotate, Memory, Stack, Auxiliary)

```text
 15  14  13  12  11  10 |  9 |  8   7   6   5   4   3   2   1   0
+-----------------------+----+-----------------------------------+
|      opcode[5:0]      | r  |            imm9[8:0]              |
+-----------------------+----+-----------------------------------+
```

- `opcode[5:0]` (`IR[15:10]`): 6-bit operation code (up to 64 opcodes).
- `r` (`IR[9]`): register selector (`0` = `X`, `1` = `Y`). Notation below: `R[r]`.
- `imm9[8:0]` (`IR[8:0]`): 9-bit immediate, interpreted per instruction as:
  - Sign-extended 16-bit integer `sext(imm9) = {{7{imm9[8]}}, imm9}` (range `-256..+255`) for `MOV r, imm9` (`OP_MOV_IMM`), `LDS`, `STS`. For `LDS`/`STS`, because offsets below `SP` fail the allocated-stack check, directly accessible stack-frame offsets are limited to `0..+255` (maximum positive offset `255`).
  - Zero-extended 16-bit direct data address `zext(imm9) = {7'b0, imm9}` (range `0..511`) for `LOAD`, `STORE`.
  - Shift/rotate count `shamt = imm9[3:0]` (unsigned `0..15`; `imm9[8:4]` canonically `0`) for `LSR`, `LSL`, `RSR`, `RSL`.
  - Unused (canonically `0`) for all other Format A instructions.

### Format B — Branch / Call / Return

```text
 15  14  13  12  11  10 |  9   8   7   6   5   4   3   2   1   0
+-----------------------+----------------------------------------+
|      opcode[5:0]      |              addr10[9:0]               |
+-----------------------+----------------------------------------+
```

- `opcode[5:0]` (`IR[15:10]`): 6-bit operation code.
- `addr10[9:0]` (`IR[9:0]`): absolute 10-bit target word address in `IMEM` (`0..1023`), zero-extended to `{6'b0, addr10}` for `BRZ`, `BRN`, `BRC`, `BRO`, `BRA`, and `JMP`. Unused (canonically `0`) for `RET`.

---

## 3. Complete Opcode Table & Instruction Semantics

### 3.1 Opcode Map Summary

There are **34 defined machine opcodes**: 27 mandatory, 3 requested auxiliary (`PUSH`, `POP`, `HLT`), and 4 minimal format-completion opcodes (the two additional `MOV` register-transfer encodings `OP_MOV_TO_A` and `OP_MOV_FROM_A`, plus `LDS` and `STS` — see Section 7 for rationale). All three `MOV` encodings share the single `MOV` assembly mnemonic. The remaining 30 opcodes are reserved and treated as illegal instructions.

| Group | Opcode (Bin) | Hex | Mnemonic | Format | Assembly Syntax | Exact Semantics (excluding flag math; see §4) | Updates `FLAGS`? |
|---|---|---|---|---|---|---|---|
| **Arithmetic** | `000000` | `0x00` | `ADD` | A | `ADD r` | `A ← A + R[r]` | Yes (`O,C,N,Z`) |
| | `000001` | `0x01` | `SUB` | A | `SUB r` | `A ← A - R[r]` | Yes (`O,C,N,Z`) |
| | `000010` | `0x02` | `MUL` | A | `MUL r` | `A ← (signed(A) × signed(R[r]))[15:0]` | Yes (`O,C,N,Z`) |
| | `000011` | `0x03` | `DIV` | A | `DIV r` | `A ← trunc(signed(A) / signed(R[r]))` (§5.3) | Yes (`O,C,N,Z`) |
| | `000100` | `0x04` | `MOD` | A | `MOD r` | `A ← signed(A) % signed(R[r])` (§5.3) | Yes (`O,C,N,Z`) |
| | `000101` | `0x05` | `INC` | A | `INC` | `A ← A + 1` | Yes (`O,C,N,Z`) |
| | `000110` | `0x06` | `DEC` | A | `DEC` | `A ← A - 1` | Yes (`O,C,N,Z`) |
| **Logic** | `001000` | `0x08` | `AND` | A | `AND r` | `A ← A & R[r]` | Yes (`O,C,N,Z`) |
| | `001001` | `0x09` | `OR` | A | `OR r` | `A ← A \| R[r]` | Yes (`O,C,N,Z`) |
| | `001010` | `0x0A` | `XOR` | A | `XOR r` | `A ← A ^ R[r]` | Yes (`O,C,N,Z`) |
| | `001011` | `0x0B` | `NOT` | A | `NOT` | `A ← ~A` | Yes (`O,C,N,Z`) |
| **Shift & Rotate** | `001100` | `0x0C` | `LSR` | A | `LSR shamt` | `A ← A >> imm9[3:0]` (logical, zero-fill) | Yes (`O,C,N,Z`) |
| | `001101` | `0x0D` | `LSL` | A | `LSL shamt` | `A ← A << imm9[3:0]` (logical, zero-fill) | Yes (`O,C,N,Z`) |
| | `001110` | `0x0E` | `RSR` | A | `RSR shamt` | `A ← rotr16(A, imm9[3:0])` | Yes (`O,C,N,Z`) |
| | `001111` | `0x0F` | `RSL` | A | `RSL shamt` | `A ← rotl16(A, imm9[3:0])` | Yes (`O,C,N,Z`) |
| **Data Transfer** | `010000` | `0x10` | `MOV` (`OP_MOV_IMM`) | A | `MOV r, imm9` | `R[r] ← sext(imm9)` | No |
| | `010001` | `0x11` | `MOV` (`OP_MOV_TO_A`) | A | `MOV A, r` | `A ← R[r]` | No |
| | `010010` | `0x12` | `MOV` (`OP_MOV_FROM_A`) | A | `MOV r, A` | `R[r] ← A` | No |
| | `010011` | `0x13` | `LOAD` | A | `LOAD r, addr9` | `R[r] ← DMEM[zext(imm9)]` (`0..511`) | No |
| | `010100` | `0x14` | `STORE` | A | `STORE r, addr9` | `DMEM[zext(imm9)] ← R[r]` (`0..511`) | No |
| | `010101` | `0x15` | `LDS` | A | `LDS r, imm9` | `eff = SP + sext(imm9)`; check `SP ≤ eff ≤ 1023`; `R[r] ← DMEM[eff[9:0]]` | No |
| | `010110` | `0x16` | `STS` | A | `STS r, imm9` | `eff = SP + sext(imm9)`; check `SP ≤ eff ≤ 1023`; `DMEM[eff[9:0]] ← R[r]` | No |
| **Compare & Test** | `011000` | `0x18` | `CMP` | A | `CMP r` | Compute `A - R[r]`, discard result (`A` unchanged) | Yes (`O,C,N,Z`) |
| | `011001` | `0x19` | `TST` | A | `TST r` | Compute `A & R[r]`, discard result (`A` unchanged) | Yes (`O,C,N,Z`) |
| **Branch** | `100000` | `0x20` | `BRZ` | B | `BRZ addr10` | If `Z == 1`, `PC ← {6'b0, addr10}` | No |
| | `100001` | `0x21` | `BRN` | B | `BRN addr10` | If `N == 1`, `PC ← {6'b0, addr10}` | No |
| | `100010` | `0x22` | `BRC` | B | `BRC addr10` | If `C == 1`, `PC ← {6'b0, addr10}` | No |
| | `100011` | `0x23` | `BRO` | B | `BRO addr10` | If `O == 1`, `PC ← {6'b0, addr10}` | No |
| | `100100` | `0x24` | `BRA` | B | `BRA addr10` | `PC ← {6'b0, addr10}` | No |
| **Procedure** | `101000` | `0x28` | `JMP` | B | `JMP addr10` | Check `SP-1` in stack; `SP ← SP-1`; `DMEM[SP[9:0]] ← PC_next`; `PC ← {6'b0, addr10}` | No |
| | `101001` | `0x29` | `RET` | B | `RET` | Check `SP` in stack; `PC ← DMEM[SP[9:0]]`; `SP ← SP+1` | No |
| **Auxiliary** | `110000` | `0x30` | `PUSH` | A | `PUSH r` | Check `SP-1` in stack; `SP ← SP-1`; `DMEM[SP[9:0]] ← R[r]` | No |
| | `110001` | `0x31` | `POP` | A | `POP r` | Check `SP` in stack; `R[r] ← DMEM[SP[9:0]]`; `SP ← SP+1` | No |
| | `111111` | `0x3F` | `HLT` | A | `HLT` | Halt CPU (`halted ← 1`, `halt_cause ← 2'b00`) until `rst` | No |

> `PC_next` in `JMP` denotes the address of the instruction immediately following `JMP` (`call_addr + 1`), because `PC` is incremented during `S_FETCH`.

**Reserved / Illegal opcodes:** `0x07`, `0x17`, `0x1A–0x1F`, `0x25–0x27`, `0x2A–0x2F`, `0x32–0x3E`. Decoding any reserved opcode in `S_DECODE` halts the processor with `halt_cause = 2'b10` without rolling back `PC` (`PC` remains at `inst_addr + 1`, already incremented during `S_FETCH`); all other registers, flags, and memory remain unchanged.

### 3.2 Canonical Unused Operand Bits

| Format | Instructions | `r` / `addr10` Field | `imm9` (`IR[8:0]`) |
|---|---|---|---|
| A | `ADD`, `SUB`, `MUL`, `DIV`, `MOD`, `AND`, `OR`, `XOR`, `CMP`, `TST`, `MOV A, r` (`OP_MOV_TO_A`), `MOV r, A` (`OP_MOV_FROM_A`), `PUSH`, `POP` | `r` (`IR[9]`): used (`0=X`, `1=Y`) | Ignored (assemble as `0`) |
| A | `INC`, `DEC`, `NOT`, `HLT` | `r` (`IR[9]`): ignored (assemble as `0`) | Ignored (assemble as `0`) |
| A | `LSR`, `LSL`, `RSR`, `RSL` | `r` (`IR[9]`): ignored (assemble as `0`) | `imm9[3:0]` = `shamt`; `imm9[8:4]` ignored (assemble as `0`) |
| A | `MOV r, imm9` (`OP_MOV_IMM`), `LDS`, `STS` | `r` (`IR[9]`): used (`0=X`, `1=Y`) | Signed 9-bit immediate (`-256..+255`; `0..+255` valid for `LDS`/`STS`) |
| A | `LOAD`, `STORE` | `r` (`IR[9]`): used (`0=X`, `1=Y`) | Unsigned 9-bit direct address (`0..511`) |
| B | `BRZ`, `BRN`, `BRC`, `BRO`, `BRA`, `JMP` | `addr10` (`IR[9:0]`): used (`0..1023`) | — |
| B | `RET` | `addr10` (`IR[9:0]`): ignored (assemble as `0`) | — |

Hardware ignores unused operand bits (does not fault on non-zero unused bits); assemblers and hand-encoded test programs should set them to `0`.

---

## 4. Flag Register & Exact Flag Behaviour

### 4.1 Flag Register Layout

| Bit | Name | Meaning |
|---:|---|---|
| `FLAGS[3]` | `O` | Signed overflow (commonly called `V` in literature; named `O` here to match `BRO`) |
| `FLAGS[2]` | `C` | Carry / borrow (unsigned) / last bit shifted or rotated out |
| `FLAGS[1]` | `N` | Negative (`result[15]`) |
| `FLAGS[0]` | `Z` | Zero (`result == 16'h0000`) |

Only arithmetic, logic, shift/rotate, compare, and test instructions update `FLAGS`. Data transfer, branch, procedure, stack, and `HLT` instructions **strictly preserve** all 4 bits of `FLAGS`. Across procedure calls (`JMP`/`RET`), `FLAGS` are **caller-saved** and may be modified by the callee.

### 4.2 Per-Instruction Flag Formulas

Let `res` denote the 16-bit ALU output (even when discarded by `CMP`/`TST`), and `s = imm9[3:0]` for shifts/rotates.

| Instruction(s) | `Z` | `N` | `C` | `O` |
|---|---|---|---|---|
| `ADD` (`t = {1'b0,A} + {1'b0,B}`) | `res == 0` | `res[15]` | `t[16]` (carry-out) | `(A[15] == B[15]) && (res[15] != A[15])` |
| `INC` (`B = 16'h0001`) | `res == 0` | `res[15]` | `A == 16'hFFFF` | `A == 16'h7FFF` |
| `SUB`, `CMP` (`t = {1'b0,A} - {1'b0,B}`) | `res == 0` | `res[15]` | `t[16]` (**borrow**: `unsigned(A) < unsigned(B)`) | `(A[15] != B[15]) && (res[15] != A[15])` |
| `DEC` (`B = 16'h0001`) | `res == 0` | `res[15]` | `A == 16'h0000` (**borrow**) | `A == 16'h8000` |
| `MUL` (`p = $signed(A) * $signed(B)`, 32b) | `res == 0` | `res[15]` | `0` | `p != {{16{res[15]}}, res}` |
| `DIV` (normal) | `res == 0` | `res[15]` | `0` | `0` |
| `DIV` (`B == 0`; `res = 16'h0000`) | `1` | `0` | `0` | `1` |
| `DIV` (`A == -32768 && B == -1`; `res = 16'h8000`) | `0` | `1` | `0` | `1` |
| `MOD` (normal) | `res == 0` | `res[15]` | `0` | `0` |
| `MOD` (`B == 0`; `res = 16'h0000`) | `1` | `0` | `0` | `1` |
| `MOD` (`A == -32768 && B == -1`; `res = 16'h0000`) | `1` | `0` | `0` | `0` |
| `AND`, `OR`, `XOR`, `NOT`, `TST` | `res == 0` | `res[15]` | `0` | `0` |
| `LSL` (`s == 0`; `res = A`) | `res == 0` | `res[15]` | `0` | `0` |
| `LSL` (`1 ≤ s ≤ 15`) | `res == 0` | `res[15]` | `A[16 - s]` (last bit shifted out) | `0` |
| `LSR` (`s == 0`; `res = A`) | `res == 0` | `res[15]` | `0` | `0` |
| `LSR` (`1 ≤ s ≤ 15`) | `res == 0` | `res[15]` | `A[s - 1]` (last bit shifted out) | `0` |
| `RSL` (`s == 0`; `res = A`) | `res == 0` | `res[15]` | `0` | `0` |
| `RSL` (`1 ≤ s ≤ 15`) | `res == 0` | `res[15]` | `res[0]` (last bit rotated from bit 15 to 0) | `0` |
| `RSR` (`s == 0`; `res = A`) | `res == 0` | `res[15]` | `0` | `0` |
| `RSR` (`1 ≤ s ≤ 15`) | `res == 0` | `res[15]` | `res[15]` (last bit rotated from bit 0 to 15) | `0` |
| `MOV` (`OP_MOV_IMM`, `OP_MOV_TO_A`, `OP_MOV_FROM_A`), `LOAD`, `STORE`, `LDS`, `STS`, `BR*`, `JMP`, `RET`, `PUSH`, `POP`, `HLT` | Unchanged | Unchanged | Unchanged | Unchanged |

> **Borrow convention note:** `SUB`, `CMP`, and `DEC` use the **borrow convention** (`C = 1` when an unsigned borrow occurs, i.e., `unsigned(A) < unsigned(B)`). This directly matches bit `[16]` of `{1'b0, A} - {1'b0, B}` in SystemVerilog and makes `BRC` immediately usable as "branch if unsigned less than" after `CMP`.

### 4.3 Interpreting `CMP r` Results

| Relation | Condition |
|---|---|
| `A == R[r]` | `Z == 1` |
| `A != R[r]` | `Z == 0` |
| `unsigned(A) < unsigned(R[r])` | `C == 1` |
| `unsigned(A) >= unsigned(R[r])` | `C == 0` |
| `signed(A) < signed(R[r])` | `N != O` |
| `signed(A) >= signed(R[r])` | `N == O` |

(Since there are no fused `BRLT`/`BRGE` opcodes, signed `<` / `>=` can be tested with a short `BRN`/`BRO` sequence when overflow is possible, or simply `BRN` when operands are known not to overflow.)

---

## 5. Signedness & Arithmetic Edge Cases

### 5.1 Default Signedness

- Data words are 16-bit **two's complement** integers (`-32768..+32767`, `16'h8000..16'h7FFF`).
- `ADD`, `SUB`, `INC`, `DEC`, and `CMP` produce identical bit patterns for signed and unsigned operands; `C` reports unsigned carry/borrow and `O` reports signed overflow.
- `MUL`, `DIV`, and `MOD` are strictly **signed two's complement** (consistent with the 9-to-16-bit sign extension unit).
- `AND`, `OR`, `XOR`, `NOT`, `TST`, `LSR`, `LSL`, `RSR`, and `RSL` operate on raw 16-bit patterns (unsigned).

### 5.2 Multiplication (`MUL`)

- Computes the full 32-bit signed product `p = $signed(A) * $signed(R[r])`.
- Writes only the low 16 bits `p[15:0]` to `A` (no upper-product register exists).
- Sets `O = 1` iff the exact 32-bit product lies outside `[-32768, +32767]` (i.e., `p[31:16] != {16{p[15]}}`).
- Examples:
  - `(-1) × 1 = -1` (`p = 32'hFFFF_FFFF`, `res = 16'hFFFF`, `N=1, Z=0, C=0, O=0`).
  - `(-32768) × (-1) = +32768` (`p = 32'h0000_8000`, `res = 16'h8000`, `N=1, Z=0, C=0, O=1`).
  - `200 × 200 = 40000` (`p = 32'h0000_9C40`, `res = 16'h9C40`, `N=1, Z=0, C=0, O=1`).

### 5.3 Division & Modulo (`DIV`, `MOD`)

- **Division rounding:** Truncates toward zero (matches C and SystemVerilog `$signed(A) / $signed(B)`).
- **Remainder sign:** Satisfies `A == (A / B) * B + (A % B)`; non-zero remainders carry the sign of the dividend `A` (e.g., `-7 / 3 = -2`, `-7 % 3 = -1`; `7 / -3 = -2`, `7 % -3 = 1`).
- **Divide / modulo by zero (`R[r] == 0`):** Does **not** trap or propagate `X`. Returns `res = 16'h0000` with `O = 1, C = 0, Z = 1, N = 0`, allowing software to detect the error via `BRO`.
- **Signed overflow (`A == -32768`, `R[r] == -1`):**
  - `DIV`: returns wrapped `res = 16'h8000` (`-32768`) with `O = 1, C = 0, Z = 0, N = 1`.
  - `MOD`: returns exact remainder `res = 16'h0000` with `O = 0, C = 0, Z = 1, N = 0`.

### 5.4 Shifts & Rotates (`LSR`, `LSL`, `RSR`, `RSL`)

- Shift count `s = imm9[3:0]` is unsigned `0..15`.
- Rotates are pure **16-bit rotates** (not 17-bit rotate-through-carry):
  - `RSL`: `(A << s) | (A >> (16 - s))`
  - `RSR`: `(A >> s) | (A << (16 - s))`
- When `s == 0`, `res = A`, `C = 0`, `O = 0`, `Z = (A == 0)`, `N = A[15]`.
- `LSR` always fills MSBs with `0` (logical right shift; no arithmetic right shift instruction is defined).

### 5.5 Constructing Arbitrary 16-Bit Constants

Because `imm9` is 9 bits signed (`-256..+255`), every unsigned 8-bit byte `0x00..0xFF` is non-negative and fits directly in `imm9`. Any 16-bit constant `0xHHLL` can be loaded into `A` in 5 instructions:

```text
MOV X, 0x0HH    ; X <- 0x00HH (OP_MOV_IMM, non-negative 9-bit imm)
MOV A, X        ; A <- 0x00HH (OP_MOV_TO_A)
LSL 8           ; A <- 0xHH00
MOV X, 0x0LL    ; X <- 0x00LL (OP_MOV_IMM)
OR  X           ; A <- 0xHHLL
```

### 5.6 Testing `A` with `TST`

`TST r` computes `A & R[r]` and updates flags without modifying `A`. To test whether `A == 0` or `A < 0` using `TST`, load `-1` (`16'hFFFF`, `imm9 = 9'h1FF`) into `X` or `Y` and execute `TST r`.

### 5.7 Memory Bounds & Control-Flow Faults

Errors halt the processor immediately in `S_HALT` (`halted = 1`) **without** writing out-of-bounds memory, rolling back `PC`, or altering `FLAGS`:

| Condition | `halt_cause` | Behavior |
|---|---|---|
| Normal `HLT` | `2'b00` | Detected in `S_DECODE`; stops with `PC = hlt_addr + 1` (incremented during `S_FETCH`) |
| Stack overflow (`PUSH`/`JMP` when `SP - 1` not in `512..1023`, i.e., `SP == 512`) | `2'b01` | Detected in `S_EXEC`; halts with `PC = inst_addr + 1` (no rollback); `DMEM` and `SP` unchanged |
| Stack underflow (`POP`/`RET` when `SP` not in `512..1023`, i.e., `SP == 1024`) | `2'b01` | Detected in `S_EXEC`; halts with `PC = inst_addr + 1` (no rollback; `RET` does not load `PC` from memory); `DMEM`, `SP`, and `R[r]` unchanged |
| Stack-relative out-of-bounds (`LDS`/`STS` when `SP + sext(imm9)` is outside `[SP, 1023]`, including when `SP == 1024` or offset is negative) | `2'b01` | Detected in `S_EXEC`; halts with `PC = inst_addr + 1` (no rollback); `DMEM` and `R[r]` unchanged |
| Illegal/reserved opcode | `2'b10` | Detected in `S_DECODE`; halts with `PC = inst_addr + 1` (already incremented during `S_FETCH`, no rollback); all other registers, `FLAGS`, and `DMEM` unchanged |
| `PC` out of range (`PC[15:10] != 0` on `S_FETCH`, e.g., fall-through past `1023` or bad `RET`) | `2'b11` | Detected in `S_FETCH`; halts before reading `IMEM` or incrementing `PC` |

`LOAD` and `STORE` zero-extend `imm9`, so their effective addresses are structurally guaranteed to lie within `0..511` and can never corrupt the stack (`512..1023`). Note that the `LDS`/`STS` check enforces allocated stack bounds (`SP ≤ effective_address ≤ 1023`) only; it does **not** provide per-frame memory isolation between callers and callees.

---

## 6. Stack Calling Convention

### 6.1 Stack Discipline

- **Full-descending stack** occupying `DMEM[512..1023]`.
- `SP` resets to `1024` (`16'h0400`, empty stack).
- `PUSH` / `JMP`: pre-decrement `SP ← SP - 1`, then store word at `DMEM[SP[9:0]]`.
- `POP` / `RET`: read word from `DMEM[SP[9:0]]`, then post-increment `SP ← SP + 1`.
- `LDS` / `STS`: require `SP ≤ effective_address ≤ 1023` (within the currently allocated stack; no per-frame memory isolation is enforced by hardware).
- Maximum capacity: **512 words** (`SP == 512` means full).

### 6.2 Call Frame Layout & Responsibilities

To support arbitrary argument counts, return values, and **recursion** without using global memory:

- **Return value slot:** Before pushing arguments, the **caller** pushes one placeholder word (`0`) per return value (1 slot for standard scalar return; 0 slots for void procedures).
- **Arguments:** **Caller** pushes arguments **right-to-left** (`argN`, …, `arg2`, `arg1`), so `arg1` is closest to the return address.
- **Call (`JMP`):** Pushes `ret_addr` (`PC_next`).
- **Register and flag preservation:**
  - `X` and `Y` are **callee-saved**: if a callee modifies `X` or `Y`, it pushes them on entry and pops them in reverse order before `RET`.
  - `A` is **caller-saved** (scratch accumulator).
  - `FLAGS` (`{O, C, N, Z}`) are **caller-saved**: procedures may freely modify `FLAGS` and are not required to preserve them across `JMP`/`RET`.
- **Local variables (optional):** Callee may `PUSH` initial values for `L` local words after saving `X`/`Y`, and must `POP` them before restoring `Y`/`X` and executing `RET`.
- **Direct offset limit:** Because `LDS`/`STS` use a signed 9-bit immediate (`sext(imm9)`), directly accessible stack-frame offsets relative to `SP` are limited to `0..+255` (maximum positive value **`255`** words above `SP`).
- **Stack cleanup:** **Caller** pops all `N` arguments (discarding them), then pops the return value(s).

With `k` words pushed by the callee (`k = saved_regs + locals`) and `N` arguments:

```text
High Address (1023)
  +------------------+
  | ...              |
  +------------------+
  | return slot      |  <- SP + (k + N + 1)   (written by callee via STS)
  +------------------+
  | argN             |  <- SP + (k + N)
  | ...              |
  | arg2             |  <- SP + (k + 2)
  | arg1             |  <- SP + (k + 1)       (always SP + 1 on entry)
  +------------------+
  | ret_addr         |  <- SP + k             (pushed by JMP)
  +------------------+
  | saved X (opt.)   |  <- SP + 1             (example: k = 2)
  | saved Y (opt.)   |  <- SP + 0   <-- SP
  +------------------+
Low Address (512)
```

### 6.3 Worked Example: `add2(10, 20)` Returning `30`

Assuming initial `SP = 1024`:

```text
; --- Caller ---
        MOV  X, 0       ; X = 0
        PUSH X          ; DMEM[1023] = 0   (return slot), SP = 1023
        MOV  X, 20      ; arg2 = 20
        PUSH X          ; DMEM[1022] = 20  (arg2),        SP = 1022
        MOV  X, 10      ; arg1 = 10
        PUSH X          ; DMEM[1021] = 10  (arg1),        SP = 1021
        JMP  add2       ; DMEM[1020] = ret_addr,          SP = 1020
ret_addr:
        POP  X          ; discard arg1,                   SP = 1022
        POP  X          ; discard arg2,                   SP = 1023
        POP  X          ; X = DMEM[1023] = 30 (result),   SP = 1024
        HLT

; --- Callee: add2(arg1, arg2) -> return slot ---
add2:
        PUSH X          ; DMEM[1019] = saved X (10),      SP = 1019
        PUSH Y          ; DMEM[1018] = saved Y,           SP = 1018  (k = 2)
        LDS  X, 3       ; X = DMEM[1021] = arg1 (10)
        LDS  Y, 4       ; Y = DMEM[1022] = arg2 (20)
        MOV  A, X       ; A = 10
        ADD  Y          ; A = 30 (updates FLAGS)
        MOV  X, A       ; X = 30
        STS  X, 5       ; DMEM[1023] = 30 (return slot)
        POP  Y          ; restore Y,                      SP = 1019
        POP  X          ; restore X (10),                 SP = 1020
        RET             ; PC = DMEM[1020] (ret_addr),     SP = 1021
```

On `RET`, `SP` becomes `1021`, so the first `POP X` reads `DMEM[1021]` (`arg1`) and increments `SP` to `1022`; the second `POP X` reads `DMEM[1022]` (`arg2`) and increments `SP` to `1023`; the third `POP X` reads `DMEM[1023]` (`30`) and increments `SP` to `1024`. `Y` is preserved and no global memory is touched.

---

## 7. Summary of Design Decisions (Unspecified Behaviour)

| Topic | Decision Chosen | Rationale |
|---|---|---|
| Three `MOV` opcodes (`OP_MOV_IMM`, `OP_MOV_TO_A`, `OP_MOV_FROM_A`) | Unified under the `MOV` mnemonic (`0x10`: `MOV r, imm9`; `0x11`: `MOV A, r`; `0x12`: `MOV r, A`) | Required to move data between `A` and `X`/`Y` (since `LOAD`/`STORE` only touch `X`/`Y` and ALU writes `A`) without reserving magic values inside `imm9`. |
| Extra opcodes `LDS`, `STS` | Added alongside `LOAD`/`STORE` (`DMEM[0..511]`); validated to `SP ≤ eff ≤ 1023` (max direct offset `+255`; no per-frame isolation) | Required for reentrant/recursive multi-parameter stack access beneath `ret_addr`, cleanly using the 9-to-16 sign extension unit and keeping data vs. stack strictly partitioned. |
| Binary/unary ALU operands | Binary: `A ← A op R[r]`; unary (`INC`/`DEC`/`NOT`): `A ← op A`; shift/rotate: `A` by `imm9[3:0]` | Pure accumulator semantics; keeps ALU output bus strictly feeding `A` and avoids duplicating 9 immediate-mode opcodes. |
| `CMP` and `TST` operands | `CMP`: `A - R[r]`; `TST`: `A & R[r]` (flags only) | Mirrors `SUB`/`AND` cleanly; both use the same ALU paths with writeback suppressed. |
| `SUB`/`CMP`/`DEC` Carry | Borrow convention (`C = 1` if `unsigned(A) < unsigned(B)`) | Matches `{1'b0, A} - {1'b0, B}` bit `[16]` directly; `DEC 0` sets `C = 1` symmetrically with `INC 0xFFFF`. |
| `MUL`, `DIV`, `MOD` signedness | Signed two's complement; `MUL` keeps low 16 bits; `DIV` truncates toward zero; `MOD` keeps dividend sign | Consistent with 9-to-16 sign extension and standard SystemVerilog/C semantics. |
| `DIV`/`MOD` by zero & `INT16_MIN/-1` | Deterministic results with `O = 1` (except `INT16_MIN % -1` → `0`, `O = 0`); no `X` propagation | Synthesizable, predictable, software-detectable via `BRO`. |
| `RSL`/`RSR` mode & `shamt == 0` | 16-bit pure rotate (not through-carry); `shamt = 0` yields `res = A`, `C = 0`, `O = 0` | Simplest hardware; avoids depending on previous `C`. |
| Shift/rotate `O` flag | Always cleared to `0` | Avoids inconsistent `shamt == 1` vs `shamt > 1` special cases. |
| Branch / call target mode | Absolute 10-bit address `{6'b0, addr10}` | Reaches entire 1024-word `IMEM` directly with zero adder overhead. |
| Stack discipline & `SP_INIT` | Full-descending; `SP` resets to `1024` (`0x0400`) | Standard convention; `SP` points directly at the top word and every valid stack slot satisfies `addr[15:9] == 7'b0000_001`. |
| Stack/PC/opcode faults | Halt in `S_HALT` with `halt_cause` status output; no memory corruption, flag change, or `PC` rollback | Safe, deterministic debugging in ModelSim without altering the 4-bit architectural `FLAGS` register or adding rollback hardware (`PC` stays at `inst_addr + 1` for `S_DECODE`/`S_EXEC` faults). |
| Unused bits in Formats A/B | Ignored by hardware; canonically `0` in assembly (`RET` uses Format B with `IR[9:0] = 0`) | Keeps decode logic minimal while maintaining clean encodings. |
| Reset polarity & RAM init | Active-high synchronous `rst` overrides FSM, suppresses `imem_re`/`dmem_we`, and preserves memories | FPGA-friendly, avoids spurious memory activity during reset, and supports `$readmemh` preloading in ModelSim. |
