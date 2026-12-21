# From project root: vsim -c -do "do sim/run_cpu.do; quit -f"
onerror {quit -code 1 -f}
onbreak {quit -code 1 -f}
if {![file exists work]} {vlib work}
vmap work work
vlog -sv rtl/cpu_pkg.sv
vlog -sv rtl/alu.sv rtl/sign_ext_9to16.sv rtl/datapath.sv rtl/control_unit.sv
vlog -sv rtl/instr_mem.sv rtl/data_mem.sv rtl/cpu_top.sv
vlog -sv tb/tb_control_unit.sv tb/tb_cpu.sv
foreach bench {tb_control_unit tb_cpu} {
    vsim -voptargs=+acc -onfinish stop work.$bench
    run -all
    quit -sim
}
