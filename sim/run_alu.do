# ModelSim script to compile and run Stage 2 unit testbenches
# (rtl/cpu_pkg.sv, rtl/alu.sv, rtl/sign_ext_9to16.sv, tb/tb_alu.sv, tb/tb_sign_ext.sv).
#
# Run from the project root directory:
#   Batch: vsim -c -do "do sim/run_alu.do; quit -f"
#   GUI:   do sim/run_alu.do

onerror {quit -code 1 -f}
onbreak {quit -code 1 -f}
if {![file exists work]} {vlib work}
vmap work work

# 1. Compile package first
vlog -sv rtl/cpu_pkg.sv

# 2. Compile RTL modules
vlog -sv rtl/alu.sv
vlog -sv rtl/sign_ext_9to16.sv

# 3. Compile testbenches
vlog -sv tb/tb_alu.sv
vlog -sv tb/tb_sign_ext.sv

# 4. Run ALU testbench
vsim -onfinish stop work.tb_alu
run -all
quit -sim

# 5. Run sign-extension testbench
vsim -onfinish stop work.tb_sign_ext
run -all
quit -sim
