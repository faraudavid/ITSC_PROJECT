#!/usr/bin/env bash
# Compiles and executes Stage 4 datapath unit testbench using Verilator.
# Run from the project root directory:
#   bash sim/run_datapath.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${ROOT_DIR}"

if ! command -v verilator >/dev/null 2>&1; then
    echo "ERROR: verilator not found in PATH" >&2
    exit 1
fi

echo "Using $(verilator --version)"

BUILD_DP="obj_dir/tb_datapath"
mkdir -p "${BUILD_DP}"

echo "=== Building tb_datapath ==="
verilator --binary -j 0 --Wall -Wno-TIMESCALEMOD -Wno-UNUSEDPARAM \
    --top-module tb_datapath \
    --Mdir "${BUILD_DP}" \
    -o Vtb_datapath \
    rtl/cpu_pkg.sv rtl/alu.sv rtl/sign_ext_9to16.sv rtl/datapath.sv tb/tb_datapath.sv

echo "=== Running tb_datapath ==="
"./${BUILD_DP}/Vtb_datapath"

echo "=== Stage 4 datapath simulation completed ==="
