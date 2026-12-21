# ModelSim script to compile and run Stage 3 memory subsystem testbenches
# (rtl/cpu_pkg.sv, rtl/instr_mem.sv, rtl/data_mem.sv,
#  tb/tb_instr_mem.sv, tb/tb_data_mem.sv).
#
# Run from the project root directory:
#   Batch: vsim -c -do "do sim/run_memory.do; quit -f"
#   GUI:   do sim/run_memory.do

onerror {quit -code 1 -f}
onbreak {quit -code 1 -f}
if {![file exists work]} {vlib work}
vmap work work

# 1. Compile package first
vlog -sv rtl/cpu_pkg.sv

# 2. Compile RTL memory modules
vlog -sv rtl/instr_mem.sv
vlog -sv rtl/data_mem.sv

# 3. Compile testbenches
vlog -sv tb/tb_instr_mem.sv
vlog -sv tb/tb_data_mem.sv

# 4. Run instruction memory testbench
vsim -onfinish stop work.tb_instr_mem
run -all
quit -sim

# 5. Run data memory testbench
vsim -onfinish stop work.tb_data_mem
run -all
quit -sim
