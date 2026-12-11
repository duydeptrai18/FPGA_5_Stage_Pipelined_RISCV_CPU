# Usage: do simulate_sv.do dma dma_tb
set design $1
set testbench $2

quit -sim
if {![file isdirectory work]} {vlib work}

vlog -sv "${design}.sv" "${testbench}.sv"
vsim -voptargs=+acc "work.${testbench}"
add wave -r "sim:/${testbench}/*"
run -all
