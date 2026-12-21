# From project root: vsim -c -do "do sim/run_all.do; quit -code 0 -f"
onerror {quit -code 1 -f}
onbreak {quit -code 1 -f}
if {![file exists work]} {vlib work}
vmap work work
vlog -sv rtl/cpu_pkg.sv
vlog -sv rtl/alu.sv rtl/sign_ext_9to16.sv rtl/instr_mem.sv rtl/data_mem.sv
vlog -sv rtl/datapath.sv rtl/control_unit.sv rtl/cpu_top.sv
set benches {tb_alu tb_sign_ext tb_instr_mem tb_data_mem tb_datapath tb_control_unit tb_cpu tb_cpu_integration}
foreach bench $benches {vlog -sv tb/$bench.sv}
foreach bench $benches {
    echo "=== $bench ==="
    vsim -voptargs=+acc -onfinish stop work.$bench
    run -all
    quit -sim
}
echo "=== All eight testbenches completed ==="
