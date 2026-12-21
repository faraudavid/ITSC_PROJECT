# ModelSim script to compile and run Stage 4 datapath unit testbench
# (rtl/cpu_pkg.sv, rtl/alu.sv, rtl/sign_ext_9to16.sv, rtl/datapath.sv,
#  tb/tb_datapath.sv).
#
# Run from the project root directory:
#   Batch: vsim -c -do "do sim/run_datapath.do; quit -f"
#   GUI:   do sim/run_datapath.do

onerror {quit -code 1 -f}
onbreak {quit -code 1 -f}
if {![file exists work]} {vlib work}
vmap work work

# 1. Compile package first
vlog -sv rtl/cpu_pkg.sv

# 2. Compile RTL modules
vlog -sv rtl/alu.sv
vlog -sv rtl/sign_ext_9to16.sv
vlog -sv rtl/datapath.sv

# 3. Compile testbench
vlog -sv tb/tb_datapath.sv

# 4. Run datapath testbench
vsim -onfinish stop work.tb_datapath
run -all
quit -sim
