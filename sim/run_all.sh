#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
verilator --version
build_root=${BUILD_DIR:-obj_dir}

run_tb() {
    local top=$1
    shift
    local build="$build_root/$top"
    mkdir -p "$build"
    echo "=== $top ==="
    verilator --binary --timing -j 4 --Wall -Wno-TIMESCALEMOD -Wno-UNUSEDPARAM \
        --top-module "$top" --Mdir "$build" rtl/cpu_pkg.sv "$@" "tb/$top.sv"
    "$build/V$top"
}

datapath=(rtl/alu.sv rtl/sign_ext_9to16.sv rtl/datapath.sv)
cpu=("${datapath[@]}" rtl/control_unit.sv rtl/instr_mem.sv rtl/data_mem.sv rtl/cpu_top.sv)
run_tb tb_alu rtl/alu.sv
run_tb tb_sign_ext rtl/sign_ext_9to16.sv
run_tb tb_instr_mem rtl/instr_mem.sv
run_tb tb_data_mem rtl/data_mem.sv
run_tb tb_datapath "${datapath[@]}"
run_tb tb_control_unit rtl/control_unit.sv
run_tb tb_cpu -Wno-PINCONNECTEMPTY "${cpu[@]}"
run_tb tb_cpu_integration -Wno-PINCONNECTEMPTY "${cpu[@]}"

echo '=== All eight testbenches passed ==='
