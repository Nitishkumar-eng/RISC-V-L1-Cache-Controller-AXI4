#!/bin/bash
# Run after make cache-synth and make cache-edge. The netlist has fixed parameters.
set -euo pipefail
yosys -ql build/cache/cell-models.log -p 'read_liberty -ignore_miss_func -ignore_miss_dir -ignore_miss_data_latch build/cache/typ.lib; write_verilog -noattr build/cache/cells.v'
iverilog -g2012 -DEDGE_L1 -Itb -s system_tb -o build/cache/gate edge/cpu/*.sv edge/ip/*.sv edge/*.sv build/cache/{cells,mapped}.v tb/ram.sv edge/sim/system_tb.sv
vvp build/cache/gate >build/cache/gate.log
grep '^PASS L1' build/cache/gate.log
grep '^PASS Edge SoC' build/cache/gate.log
