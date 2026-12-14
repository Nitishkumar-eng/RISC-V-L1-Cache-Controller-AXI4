#!/bin/bash
set -euo pipefail
mkdir -p build/cache
lib=build/cache/typ.lib
if [[ ! -s $lib ]]; then
    curl -fsSL --retry 3 https://raw.githubusercontent.com/The-OpenROAD-Project/OpenROAD-flow-scripts/master/flow/platforms/nangate45/lib/NangateOpenCellLibrary_typical.lib -o "$lib"
fi
echo "8d540a4d4cf6d09d27c87ad067857a9c0c2eeb023ab7a56e058cd3113db4e9b1  $lib" | sha256sum -c -
yosys -ql build/cache/map.log -p "read_verilog -sv rtl/l1_cache.sv; synth -top l1_cache -noabc; dfflibmap -liberty $lib; abc -liberty $lib -constr physical/abc.constr -D 6000; read_liberty -lib $lib; clean -purge; check -assert -mapped; splitnets; stat -liberty $lib; write_verilog -simple-lhs -noattr -noexpr -nohex -nodec build/cache/mapped.v"
sta -no_init -exit physical/sta.tcl >build/cache/path.rpt 2>&1
grep 'Chip area' build/cache/map.log
if grep -Ei '^Error|No paths found' build/cache/path.rpt; then exit 1; fi
grep 'slack (MET)' build/cache/path.rpt
