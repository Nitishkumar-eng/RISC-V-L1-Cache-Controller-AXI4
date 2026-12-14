.DEFAULT_GOAL := test
.PHONY: test clean
test: cache-test cache-edge
	diff -u reports/matrix.csv build/cache/matrix.csv
	python3 wave.py
	diff -u reports/dirty.svg build/cache/dirty.svg

clean:
	rm -rf build
.PHONY: cache-test cache-edge cache-synth cache-uvm
cache-test:
	python3 tb/matrix.py

cache-edge:
	mkdir -p build/cache
	python3 tb/integrate.py
	iverilog -g2012 -DEDGE_L1 -Itb -s system_tb -o build/cache/edge edge/cpu/*.sv edge/ip/*.sv edge/*.sv rtl/*.sv tb/ram.sv edge/sim/system_tb.sv
	vvp build/cache/edge > build/cache/edge.log || { cat build/cache/edge.log; exit 1; }
	grep '^PASS L1' build/cache/edge.log
	grep '^PASS Edge SoC' build/cache/edge.log
	yosys -ql build/cache/edge-check.log -p 'read_verilog -sv -DEDGE_L1 edge/cpu/*.sv edge/ip/*.sv edge/*.sv rtl/*.sv; hierarchy -check -top edge_soc; proc; opt; check -assert; stat'

cache-synth:
	bash physical/map.sh

cache-uvm:
	bash tb/uvm.sh

.PHONY: cache-place
cache-place: cache-synth
	bash physical/place.sh
