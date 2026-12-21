#!/usr/bin/env bash
# Compiles and executes Stage 3 memory subsystem testbenches using Verilator.
# Run from the project root directory:
#   bash sim/run_memory.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${ROOT_DIR}"

if ! command -v verilator >/dev/null 2>&1; then
    echo "ERROR: verilator not found in PATH" >&2
    exit 1
fi

echo "Using $(verilator --version)"

BUILD_IMEM="obj_dir/tb_instr_mem"
BUILD_DMEM="obj_dir/tb_data_mem"

mkdir -p "${BUILD_IMEM}" "${BUILD_DMEM}"

echo "=== Building tb_instr_mem ==="
verilator --binary -j 0 --Wall -Wno-TIMESCALEMOD -Wno-UNUSEDPARAM \
    --top-module tb_instr_mem \
    --Mdir "${BUILD_IMEM}" \
    -o Vtb_instr_mem \
    rtl/cpu_pkg.sv rtl/instr_mem.sv tb/tb_instr_mem.sv

echo "=== Building tb_data_mem ==="
verilator --binary -j 0 --Wall -Wno-TIMESCALEMOD -Wno-UNUSEDPARAM \
    --top-module tb_data_mem \
    --Mdir "${BUILD_DMEM}" \
    -o Vtb_data_mem \
    rtl/cpu_pkg.sv rtl/data_mem.sv tb/tb_data_mem.sv

echo "=== Running tb_instr_mem ==="
"./${BUILD_IMEM}/Vtb_instr_mem"

echo "=== Running tb_data_mem ==="
"./${BUILD_DMEM}/Vtb_data_mem"

echo "=== Stage 3 memory subsystem simulations completed ==="
