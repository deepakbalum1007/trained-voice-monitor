# Initial 10 MHz block-level timing assumptions. SDC times are in ns.
create_clock -name core_clk -period 100.0 [get_ports clk]
set_clock_uncertainty 1.0 [get_clocks core_clk]

# Inputs come from synchronous logic in the same clock domain.
# Reset and flush are synchronous in the RTL; do not false-path them.
set data_inputs [remove_from_collection [all_inputs] [get_ports clk]]
set_input_delay 10.0 -clock core_clk $data_inputs
set_input_transition 0.1 $data_inputs
set_output_delay 10.0 -clock core_clk [all_outputs]

# Initial output load assumption: 0.01 pF (10 fF) per output.
# Replace with the real receiver/load specification for final timing checks.
set_load 0.01 [all_outputs]
