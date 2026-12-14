# RV32I chip-level timing constraints.
#
# The clock is defined at the core-side output pin of the clk GPIO
# pad (u_pad_clk/IN), not on the clk_pad port (TD4 lesson: with a
# clock defined on the port, OpenSTA segfaults in report_power when
# clock activity propagates through the GPIO pad cell). The pad's
# PAD -> IN delay is a fixed sub-ns buffer delay, negligible against
# the 50 ns period (TT 20 MHz judgement, 2026-11-30 decision).
#
# Input/output delays are provisional learning-chip values (10 ns =
# 20% of period) for the asynchronous-ish IO (rst_n, uart_rx,
# gpio_in / uart_tx, gpio_out, gpio_oe); no external timing budget
# has been fixed. set_load mirrors the TD4 value.
create_clock -name clk -period 50.0 [get_pins u_pad_clk/IN]
set_input_delay 10.0 -clock clk [get_ports {rst_n_pad uart_rx_pad gpio_in_pad[0] gpio_in_pad[1] gpio_in_pad[2] gpio_in_pad[3] gpio_in_pad[4] gpio_in_pad[5] gpio_in_pad[6] gpio_in_pad[7]}]
set_output_delay 10.0 -clock clk [get_ports {uart_tx_pad gpio_out_pad[0] gpio_out_pad[1] gpio_out_pad[2] gpio_out_pad[3] gpio_out_pad[4] gpio_out_pad[5] gpio_out_pad[6] gpio_out_pad[7] gpio_oe_pad[0] gpio_oe_pad[1] gpio_oe_pad[2] gpio_oe_pad[3] gpio_oe_pad[4] gpio_oe_pad[5] gpio_oe_pad[6] gpio_oe_pad[7]}]
set_load 0.033442 [get_ports {uart_tx_pad gpio_out_pad[0] gpio_out_pad[1] gpio_out_pad[2] gpio_out_pad[3] gpio_out_pad[4] gpio_out_pad[5] gpio_out_pad[6] gpio_out_pad[7] gpio_oe_pad[0] gpio_oe_pad[1] gpio_oe_pad[2] gpio_oe_pad[3] gpio_oe_pad[4] gpio_oe_pad[5] gpio_oe_pad[6] gpio_oe_pad[7]}]
