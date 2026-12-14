#!/bin/bash
set -euo pipefail
mkdir -p build/cache
python3 tb/model.py 1 2 1
src="${UVM_HOME:-uvm-core}/src"
verilator-cli -MAKEFLAGS "CFG_CXXFLAGS_PCH_I=-include OPT_FAST=-O0" \
  --binary --timing --assert -j 2 -Wno-fatal --top-module top --Mdir build/cache/obj \
  +define+UVM_NO_DPI "+incdir+$src" +incdir+tb "$src/uvm_pkg.sv" \
  rtl/l1_cache.sv tb/ram.sv tb/uvm.sv
build/cache/obj/Vtop | tee build/cache/uvm.log
grep -F 'requests=1335 hits=542 evictions=423' build/cache/uvm.log
grep -Eq 'UVM_ERROR *: *0$' build/cache/uvm.log
grep -Eq 'UVM_FATAL *: *0$' build/cache/uvm.log
build/cache/obj/Vtop +corrupt >build/cache/corrupt.log
grep -Eq 'UVM_ERROR *: *1$' build/cache/corrupt.log
grep -Eq 'UVM_FATAL *: *0$' build/cache/corrupt.log
grep 'CACHE_MISMATCH.*access 3 ' build/cache/corrupt.log
