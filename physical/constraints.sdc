create_clock -name core -period 10.0 [get_ports clk]
set_clock_uncertainty 0.10 [get_clocks core]
set inputs [get_ports {req wr reset addr* wdata* mask* awready wready bvalid bresp* arready m_rdata* rvalid rlast rresp*}]
set_input_delay 0.5 -clock core $inputs
set_input_transition 0.05 $inputs
set_output_delay 0.5 -clock core [all_outputs]
set_load 5 [all_outputs]
