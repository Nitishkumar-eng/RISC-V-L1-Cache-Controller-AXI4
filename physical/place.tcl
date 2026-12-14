set pd /OpenROAD-flow-scripts/flow/platforms/nangate45
read_lef $pd/lef/NangateOpenCellLibrary.tech.lef
read_lef $pd/lef/NangateOpenCellLibrary.macro.mod.lef
read_liberty build/cache/typ.lib
read_verilog build/cache/mapped.v
link_design l1_cache
source physical/constraints.sdc
initialize_floorplan -utilization 35 -aspect_ratio 1.0 -core_space 10 -site FreePDK45_38x28_10R_NP_162NW_34O
make_tracks
place_pins -hor_layers metal3 -ver_layers metal4
set_wire_rc -signal -layer metal3
set_wire_rc -clock -layer metal5
global_placement -density 0.55
estimate_parasitics -placement
repair_design
detailed_placement
check_placement -verbose
estimate_parasitics -placement
report_design_area
report_checks -path_delay max -digits 5
report_worst_slack -max
write_def build/cache/l1.def
