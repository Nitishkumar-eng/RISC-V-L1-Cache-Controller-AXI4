read_liberty build/cache/typ.lib
read_verilog build/cache/mapped.v
link_design l1_cache
source physical/constraints.sdc
report_checks -path_delay max -digits 5
