#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
verilator --version

run_tb() {
    local top=$1
    shift
    local build="obj_dir/$top"
    mkdir -p "$build"
    # Datapath observation ports are intentionally open on the four-port CPU.
    verilator --binary --timing -j 4 --Wall -Wno-TIMESCALEMOD -Wno-UNUSEDPARAM \
        -Wno-PINCONNECTEMPTY --top-module "$top" --Mdir "$build" \
        rtl/cpu_pkg.sv rtl/control_unit.sv "$@" "tb/$top.sv"
    "$build/V$top"
}

run_tb tb_control_unit
run_tb tb_cpu rtl/alu.sv rtl/sign_ext_9to16.sv rtl/datapath.sv \
    rtl/instr_mem.sv rtl/data_mem.sv rtl/cpu_top.sv
