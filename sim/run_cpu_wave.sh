#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

build=obj_dir/tb_cpu_wave
vcd="$build/cpu.vcd"
mkdir -p "$build"
verilator --version
verilator --binary --timing --trace-vcd -j 4 --Wall \
    -Wno-TIMESCALEMOD -Wno-UNUSEDPARAM -Wno-PINCONNECTEMPTY \
    --top-module tb_cpu --Mdir "$build" \
    rtl/cpu_pkg.sv rtl/alu.sv rtl/sign_ext_9to16.sv rtl/datapath.sv \
    rtl/control_unit.sv rtl/instr_mem.sv rtl/data_mem.sv rtl/cpu_top.sv tb/tb_cpu.sv
rm -f -- "$vcd"
"$build/Vtb_cpu" "+vcd=$vcd"
test -s "$vcd" || { echo "No waveform generated: $vcd" >&2; exit 1; }
printf 'Waveform: %s/%s\n' "$PWD" "$vcd"
