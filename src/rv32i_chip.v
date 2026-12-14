// rv32i_chip.v -- RV32I chip top: rv32i_soc_top inside a sky130_ef_io
// pad ring (QFN32-class, learning use; spec: pad-ring-spec-draft.md,
// approved 2026-12-14).
//
// For the LibreLane Chip flow (see chip/config.yaml). The pad cells are
// instantiated flat in this module (instance names are referenced by
// the PAD_NORTH/SOUTH/EAST/WEST lists in the flow config) and are
// blackboxes at synthesis time (chip/pad_stubs.v); the flow binds them
// to the PDK LEF/GDS views. Pattern follows td4_chip.v (TD4 precedent,
// DRC 0 on 2026-12-02).
//
// Pad plan:
//   - 28 signal pads (sky130_ef_io__gpiov2_pad_wrapped), side
//     assignment unchanged from librelane/pin_order.cfg (7 per side):
//       N: gpio_in[0..6]   E: gpio_in[7], gpio_out[0..5]
//       S: gpio_out[6..7], gpio_oe[0..4]
//       W: gpio_oe[5..7], clk, rst_n, uart_rx, uart_tx
//     Inputs : DM=001 (input only), OE_N=1, INP_DIS=0.
//     Outputs: DM=110 (strong drive), OE_N=0, INP_DIS=1.
//     GPIO stays separated (in/out/oe pads); no bidirectional pads.
//   - 16 power pads: one set {VCCD, VSSD, VDDIO, VSSIO} at each
//     corner, split across the two sides meeting there (2026-11-30
//     decision). QFN32 bonds only 4 of them, one per supply, spread
//     over the four sides: N=VDDIO (u_pad_vddio_ne), E=VSSD
//     (u_pad_vssd_ne), S=VSSIO (u_pad_vssio_sw), W=VCCD
//     (u_pad_vccd_sw). The unbonded pads still serve as ESD clamps
//     and ring-bus distribution via abutment.
//   - H-domain controls tied to each pad's own TIE_HI_ESD (TD4 style);
//     analog mux disabled; supply pins are pg_pins connected by
//     PDN_MACRO_CONNECTIONS global connections in chip/config.yaml,
//     never wired here. Only the power pads' bond terminals (*_PAD)
//     carry the VPWR/VGND/vddio/vssio nets into the design.
//
// Top-level ports are the bond terminals: each connects only to its
// pad's PAD pin (PAD_PLACE_IO_TERMINALS stamps the BTerms there).

module rv32i_chip (
    inout        clk_pad,
    inout        rst_n_pad,
    inout        uart_rx_pad,
    inout        uart_tx_pad,
    inout [7:0]  gpio_in_pad,
    inout [7:0]  gpio_out_pad,
    inout [7:0]  gpio_oe_pad
);

    // Supply and ring nets
    wire VPWR;
    wire VGND;
    wire vddio;
    wire vssio;
    wire amuxbus_a;
    wire amuxbus_b;

    // Core-side signals (pad IN/OUT pins; IN is pad -> core,
    // OUT is core -> pad, per the cell liberty)
    wire       clk_core;
    wire       rst_n_core;
    wire       uart_rx_core;
    wire       uart_tx_core;
    wire [7:0] gpio_in_core;
    wire [7:0] gpio_out_core;
    wire [7:0] gpio_oe_core;

    rv32i_soc_top u_soc (
        .clk      (clk_core),
        .rst_n    (rst_n_core),
        .uart_rx  (uart_rx_core),
        .uart_tx  (uart_tx_core),
        .gpio_in  (gpio_in_core),
        .gpio_out (gpio_out_core),
        .gpio_oe  (gpio_oe_core)
    );

    // ---------------------------------------------------------------
    // Signal pads: inputs (DM=001)
    // ---------------------------------------------------------------

    wire tie_hi_clk, tie_lo_clk;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_clk (
        .PAD (clk_pad), .OUT (1'b0), .IN (clk_core),
        .OE_N (1'b1), .INP_DIS (1'b0), .DM (3'b001),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_clk), .ENABLE_INP_H (tie_hi_clk),
        .ENABLE_VDDA_H (tie_hi_clk), .ENABLE_VSWITCH_H (tie_hi_clk),
        .HLD_H_N (tie_hi_clk),
        .TIE_HI_ESD (tie_hi_clk), .TIE_LO_ESD (tie_lo_clk),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_rst_n, tie_lo_rst_n;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_rst_n (
        .PAD (rst_n_pad), .OUT (1'b0), .IN (rst_n_core),
        .OE_N (1'b1), .INP_DIS (1'b0), .DM (3'b001),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_rst_n), .ENABLE_INP_H (tie_hi_rst_n),
        .ENABLE_VDDA_H (tie_hi_rst_n), .ENABLE_VSWITCH_H (tie_hi_rst_n),
        .HLD_H_N (tie_hi_rst_n),
        .TIE_HI_ESD (tie_hi_rst_n), .TIE_LO_ESD (tie_lo_rst_n),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_uart_rx, tie_lo_uart_rx;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_uart_rx (
        .PAD (uart_rx_pad), .OUT (1'b0), .IN (uart_rx_core),
        .OE_N (1'b1), .INP_DIS (1'b0), .DM (3'b001),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_uart_rx), .ENABLE_INP_H (tie_hi_uart_rx),
        .ENABLE_VDDA_H (tie_hi_uart_rx), .ENABLE_VSWITCH_H (tie_hi_uart_rx),
        .HLD_H_N (tie_hi_uart_rx),
        .TIE_HI_ESD (tie_hi_uart_rx), .TIE_LO_ESD (tie_lo_uart_rx),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_in0, tie_lo_gpio_in0;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_in0 (
        .PAD (gpio_in_pad[0]), .OUT (1'b0), .IN (gpio_in_core[0]),
        .OE_N (1'b1), .INP_DIS (1'b0), .DM (3'b001),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_in0), .ENABLE_INP_H (tie_hi_gpio_in0),
        .ENABLE_VDDA_H (tie_hi_gpio_in0), .ENABLE_VSWITCH_H (tie_hi_gpio_in0),
        .HLD_H_N (tie_hi_gpio_in0),
        .TIE_HI_ESD (tie_hi_gpio_in0), .TIE_LO_ESD (tie_lo_gpio_in0),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_in1, tie_lo_gpio_in1;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_in1 (
        .PAD (gpio_in_pad[1]), .OUT (1'b0), .IN (gpio_in_core[1]),
        .OE_N (1'b1), .INP_DIS (1'b0), .DM (3'b001),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_in1), .ENABLE_INP_H (tie_hi_gpio_in1),
        .ENABLE_VDDA_H (tie_hi_gpio_in1), .ENABLE_VSWITCH_H (tie_hi_gpio_in1),
        .HLD_H_N (tie_hi_gpio_in1),
        .TIE_HI_ESD (tie_hi_gpio_in1), .TIE_LO_ESD (tie_lo_gpio_in1),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_in2, tie_lo_gpio_in2;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_in2 (
        .PAD (gpio_in_pad[2]), .OUT (1'b0), .IN (gpio_in_core[2]),
        .OE_N (1'b1), .INP_DIS (1'b0), .DM (3'b001),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_in2), .ENABLE_INP_H (tie_hi_gpio_in2),
        .ENABLE_VDDA_H (tie_hi_gpio_in2), .ENABLE_VSWITCH_H (tie_hi_gpio_in2),
        .HLD_H_N (tie_hi_gpio_in2),
        .TIE_HI_ESD (tie_hi_gpio_in2), .TIE_LO_ESD (tie_lo_gpio_in2),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_in3, tie_lo_gpio_in3;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_in3 (
        .PAD (gpio_in_pad[3]), .OUT (1'b0), .IN (gpio_in_core[3]),
        .OE_N (1'b1), .INP_DIS (1'b0), .DM (3'b001),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_in3), .ENABLE_INP_H (tie_hi_gpio_in3),
        .ENABLE_VDDA_H (tie_hi_gpio_in3), .ENABLE_VSWITCH_H (tie_hi_gpio_in3),
        .HLD_H_N (tie_hi_gpio_in3),
        .TIE_HI_ESD (tie_hi_gpio_in3), .TIE_LO_ESD (tie_lo_gpio_in3),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_in4, tie_lo_gpio_in4;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_in4 (
        .PAD (gpio_in_pad[4]), .OUT (1'b0), .IN (gpio_in_core[4]),
        .OE_N (1'b1), .INP_DIS (1'b0), .DM (3'b001),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_in4), .ENABLE_INP_H (tie_hi_gpio_in4),
        .ENABLE_VDDA_H (tie_hi_gpio_in4), .ENABLE_VSWITCH_H (tie_hi_gpio_in4),
        .HLD_H_N (tie_hi_gpio_in4),
        .TIE_HI_ESD (tie_hi_gpio_in4), .TIE_LO_ESD (tie_lo_gpio_in4),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_in5, tie_lo_gpio_in5;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_in5 (
        .PAD (gpio_in_pad[5]), .OUT (1'b0), .IN (gpio_in_core[5]),
        .OE_N (1'b1), .INP_DIS (1'b0), .DM (3'b001),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_in5), .ENABLE_INP_H (tie_hi_gpio_in5),
        .ENABLE_VDDA_H (tie_hi_gpio_in5), .ENABLE_VSWITCH_H (tie_hi_gpio_in5),
        .HLD_H_N (tie_hi_gpio_in5),
        .TIE_HI_ESD (tie_hi_gpio_in5), .TIE_LO_ESD (tie_lo_gpio_in5),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_in6, tie_lo_gpio_in6;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_in6 (
        .PAD (gpio_in_pad[6]), .OUT (1'b0), .IN (gpio_in_core[6]),
        .OE_N (1'b1), .INP_DIS (1'b0), .DM (3'b001),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_in6), .ENABLE_INP_H (tie_hi_gpio_in6),
        .ENABLE_VDDA_H (tie_hi_gpio_in6), .ENABLE_VSWITCH_H (tie_hi_gpio_in6),
        .HLD_H_N (tie_hi_gpio_in6),
        .TIE_HI_ESD (tie_hi_gpio_in6), .TIE_LO_ESD (tie_lo_gpio_in6),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_in7, tie_lo_gpio_in7;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_in7 (
        .PAD (gpio_in_pad[7]), .OUT (1'b0), .IN (gpio_in_core[7]),
        .OE_N (1'b1), .INP_DIS (1'b0), .DM (3'b001),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_in7), .ENABLE_INP_H (tie_hi_gpio_in7),
        .ENABLE_VDDA_H (tie_hi_gpio_in7), .ENABLE_VSWITCH_H (tie_hi_gpio_in7),
        .HLD_H_N (tie_hi_gpio_in7),
        .TIE_HI_ESD (tie_hi_gpio_in7), .TIE_LO_ESD (tie_lo_gpio_in7),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    // ---------------------------------------------------------------
    // Signal pads: outputs (DM=110)
    // ---------------------------------------------------------------

    wire tie_hi_uart_tx, tie_lo_uart_tx;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_uart_tx (
        .PAD (uart_tx_pad), .OUT (uart_tx_core), .IN (),
        .OE_N (1'b0), .INP_DIS (1'b1), .DM (3'b110),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_uart_tx), .ENABLE_INP_H (tie_hi_uart_tx),
        .ENABLE_VDDA_H (tie_hi_uart_tx), .ENABLE_VSWITCH_H (tie_hi_uart_tx),
        .HLD_H_N (tie_hi_uart_tx),
        .TIE_HI_ESD (tie_hi_uart_tx), .TIE_LO_ESD (tie_lo_uart_tx),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_out0, tie_lo_gpio_out0;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_out0 (
        .PAD (gpio_out_pad[0]), .OUT (gpio_out_core[0]), .IN (),
        .OE_N (1'b0), .INP_DIS (1'b1), .DM (3'b110),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_out0), .ENABLE_INP_H (tie_hi_gpio_out0),
        .ENABLE_VDDA_H (tie_hi_gpio_out0), .ENABLE_VSWITCH_H (tie_hi_gpio_out0),
        .HLD_H_N (tie_hi_gpio_out0),
        .TIE_HI_ESD (tie_hi_gpio_out0), .TIE_LO_ESD (tie_lo_gpio_out0),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_out1, tie_lo_gpio_out1;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_out1 (
        .PAD (gpio_out_pad[1]), .OUT (gpio_out_core[1]), .IN (),
        .OE_N (1'b0), .INP_DIS (1'b1), .DM (3'b110),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_out1), .ENABLE_INP_H (tie_hi_gpio_out1),
        .ENABLE_VDDA_H (tie_hi_gpio_out1), .ENABLE_VSWITCH_H (tie_hi_gpio_out1),
        .HLD_H_N (tie_hi_gpio_out1),
        .TIE_HI_ESD (tie_hi_gpio_out1), .TIE_LO_ESD (tie_lo_gpio_out1),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_out2, tie_lo_gpio_out2;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_out2 (
        .PAD (gpio_out_pad[2]), .OUT (gpio_out_core[2]), .IN (),
        .OE_N (1'b0), .INP_DIS (1'b1), .DM (3'b110),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_out2), .ENABLE_INP_H (tie_hi_gpio_out2),
        .ENABLE_VDDA_H (tie_hi_gpio_out2), .ENABLE_VSWITCH_H (tie_hi_gpio_out2),
        .HLD_H_N (tie_hi_gpio_out2),
        .TIE_HI_ESD (tie_hi_gpio_out2), .TIE_LO_ESD (tie_lo_gpio_out2),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_out3, tie_lo_gpio_out3;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_out3 (
        .PAD (gpio_out_pad[3]), .OUT (gpio_out_core[3]), .IN (),
        .OE_N (1'b0), .INP_DIS (1'b1), .DM (3'b110),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_out3), .ENABLE_INP_H (tie_hi_gpio_out3),
        .ENABLE_VDDA_H (tie_hi_gpio_out3), .ENABLE_VSWITCH_H (tie_hi_gpio_out3),
        .HLD_H_N (tie_hi_gpio_out3),
        .TIE_HI_ESD (tie_hi_gpio_out3), .TIE_LO_ESD (tie_lo_gpio_out3),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_out4, tie_lo_gpio_out4;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_out4 (
        .PAD (gpio_out_pad[4]), .OUT (gpio_out_core[4]), .IN (),
        .OE_N (1'b0), .INP_DIS (1'b1), .DM (3'b110),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_out4), .ENABLE_INP_H (tie_hi_gpio_out4),
        .ENABLE_VDDA_H (tie_hi_gpio_out4), .ENABLE_VSWITCH_H (tie_hi_gpio_out4),
        .HLD_H_N (tie_hi_gpio_out4),
        .TIE_HI_ESD (tie_hi_gpio_out4), .TIE_LO_ESD (tie_lo_gpio_out4),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_out5, tie_lo_gpio_out5;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_out5 (
        .PAD (gpio_out_pad[5]), .OUT (gpio_out_core[5]), .IN (),
        .OE_N (1'b0), .INP_DIS (1'b1), .DM (3'b110),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_out5), .ENABLE_INP_H (tie_hi_gpio_out5),
        .ENABLE_VDDA_H (tie_hi_gpio_out5), .ENABLE_VSWITCH_H (tie_hi_gpio_out5),
        .HLD_H_N (tie_hi_gpio_out5),
        .TIE_HI_ESD (tie_hi_gpio_out5), .TIE_LO_ESD (tie_lo_gpio_out5),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_out6, tie_lo_gpio_out6;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_out6 (
        .PAD (gpio_out_pad[6]), .OUT (gpio_out_core[6]), .IN (),
        .OE_N (1'b0), .INP_DIS (1'b1), .DM (3'b110),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_out6), .ENABLE_INP_H (tie_hi_gpio_out6),
        .ENABLE_VDDA_H (tie_hi_gpio_out6), .ENABLE_VSWITCH_H (tie_hi_gpio_out6),
        .HLD_H_N (tie_hi_gpio_out6),
        .TIE_HI_ESD (tie_hi_gpio_out6), .TIE_LO_ESD (tie_lo_gpio_out6),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_out7, tie_lo_gpio_out7;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_out7 (
        .PAD (gpio_out_pad[7]), .OUT (gpio_out_core[7]), .IN (),
        .OE_N (1'b0), .INP_DIS (1'b1), .DM (3'b110),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_out7), .ENABLE_INP_H (tie_hi_gpio_out7),
        .ENABLE_VDDA_H (tie_hi_gpio_out7), .ENABLE_VSWITCH_H (tie_hi_gpio_out7),
        .HLD_H_N (tie_hi_gpio_out7),
        .TIE_HI_ESD (tie_hi_gpio_out7), .TIE_LO_ESD (tie_lo_gpio_out7),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_oe0, tie_lo_gpio_oe0;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_oe0 (
        .PAD (gpio_oe_pad[0]), .OUT (gpio_oe_core[0]), .IN (),
        .OE_N (1'b0), .INP_DIS (1'b1), .DM (3'b110),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_oe0), .ENABLE_INP_H (tie_hi_gpio_oe0),
        .ENABLE_VDDA_H (tie_hi_gpio_oe0), .ENABLE_VSWITCH_H (tie_hi_gpio_oe0),
        .HLD_H_N (tie_hi_gpio_oe0),
        .TIE_HI_ESD (tie_hi_gpio_oe0), .TIE_LO_ESD (tie_lo_gpio_oe0),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_oe1, tie_lo_gpio_oe1;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_oe1 (
        .PAD (gpio_oe_pad[1]), .OUT (gpio_oe_core[1]), .IN (),
        .OE_N (1'b0), .INP_DIS (1'b1), .DM (3'b110),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_oe1), .ENABLE_INP_H (tie_hi_gpio_oe1),
        .ENABLE_VDDA_H (tie_hi_gpio_oe1), .ENABLE_VSWITCH_H (tie_hi_gpio_oe1),
        .HLD_H_N (tie_hi_gpio_oe1),
        .TIE_HI_ESD (tie_hi_gpio_oe1), .TIE_LO_ESD (tie_lo_gpio_oe1),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_oe2, tie_lo_gpio_oe2;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_oe2 (
        .PAD (gpio_oe_pad[2]), .OUT (gpio_oe_core[2]), .IN (),
        .OE_N (1'b0), .INP_DIS (1'b1), .DM (3'b110),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_oe2), .ENABLE_INP_H (tie_hi_gpio_oe2),
        .ENABLE_VDDA_H (tie_hi_gpio_oe2), .ENABLE_VSWITCH_H (tie_hi_gpio_oe2),
        .HLD_H_N (tie_hi_gpio_oe2),
        .TIE_HI_ESD (tie_hi_gpio_oe2), .TIE_LO_ESD (tie_lo_gpio_oe2),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_oe3, tie_lo_gpio_oe3;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_oe3 (
        .PAD (gpio_oe_pad[3]), .OUT (gpio_oe_core[3]), .IN (),
        .OE_N (1'b0), .INP_DIS (1'b1), .DM (3'b110),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_oe3), .ENABLE_INP_H (tie_hi_gpio_oe3),
        .ENABLE_VDDA_H (tie_hi_gpio_oe3), .ENABLE_VSWITCH_H (tie_hi_gpio_oe3),
        .HLD_H_N (tie_hi_gpio_oe3),
        .TIE_HI_ESD (tie_hi_gpio_oe3), .TIE_LO_ESD (tie_lo_gpio_oe3),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_oe4, tie_lo_gpio_oe4;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_oe4 (
        .PAD (gpio_oe_pad[4]), .OUT (gpio_oe_core[4]), .IN (),
        .OE_N (1'b0), .INP_DIS (1'b1), .DM (3'b110),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_oe4), .ENABLE_INP_H (tie_hi_gpio_oe4),
        .ENABLE_VDDA_H (tie_hi_gpio_oe4), .ENABLE_VSWITCH_H (tie_hi_gpio_oe4),
        .HLD_H_N (tie_hi_gpio_oe4),
        .TIE_HI_ESD (tie_hi_gpio_oe4), .TIE_LO_ESD (tie_lo_gpio_oe4),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_oe5, tie_lo_gpio_oe5;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_oe5 (
        .PAD (gpio_oe_pad[5]), .OUT (gpio_oe_core[5]), .IN (),
        .OE_N (1'b0), .INP_DIS (1'b1), .DM (3'b110),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_oe5), .ENABLE_INP_H (tie_hi_gpio_oe5),
        .ENABLE_VDDA_H (tie_hi_gpio_oe5), .ENABLE_VSWITCH_H (tie_hi_gpio_oe5),
        .HLD_H_N (tie_hi_gpio_oe5),
        .TIE_HI_ESD (tie_hi_gpio_oe5), .TIE_LO_ESD (tie_lo_gpio_oe5),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_oe6, tie_lo_gpio_oe6;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_oe6 (
        .PAD (gpio_oe_pad[6]), .OUT (gpio_oe_core[6]), .IN (),
        .OE_N (1'b0), .INP_DIS (1'b1), .DM (3'b110),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_oe6), .ENABLE_INP_H (tie_hi_gpio_oe6),
        .ENABLE_VDDA_H (tie_hi_gpio_oe6), .ENABLE_VSWITCH_H (tie_hi_gpio_oe6),
        .HLD_H_N (tie_hi_gpio_oe6),
        .TIE_HI_ESD (tie_hi_gpio_oe6), .TIE_LO_ESD (tie_lo_gpio_oe6),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    wire tie_hi_gpio_oe7, tie_lo_gpio_oe7;
    sky130_ef_io__gpiov2_pad_wrapped u_pad_gpio_oe7 (
        .PAD (gpio_oe_pad[7]), .OUT (gpio_oe_core[7]), .IN (),
        .OE_N (1'b0), .INP_DIS (1'b1), .DM (3'b110),
        .VTRIP_SEL (1'b0), .IB_MODE_SEL (1'b0), .SLOW (1'b0),
        .HLD_OVR (1'b0), .ANALOG_EN (1'b0), .ANALOG_SEL (1'b0),
        .ANALOG_POL (1'b0), .ENABLE_VDDIO (1'b1),
        .ENABLE_H (tie_hi_gpio_oe7), .ENABLE_INP_H (tie_hi_gpio_oe7),
        .ENABLE_VDDA_H (tie_hi_gpio_oe7), .ENABLE_VSWITCH_H (tie_hi_gpio_oe7),
        .HLD_H_N (tie_hi_gpio_oe7),
        .TIE_HI_ESD (tie_hi_gpio_oe7), .TIE_LO_ESD (tie_lo_gpio_oe7),
        .IN_H (), .PAD_A_ESD_0_H (), .PAD_A_ESD_1_H (), .PAD_A_NOESD_H (),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    // ---------------------------------------------------------------
    // Power pads: one set {vccd, vssd, vddio, vssio} per corner
    // ---------------------------------------------------------------

    // NW corner set (north side + west side)
    sky130_ef_io__vccd_lvc_clamped_pad u_pad_vccd_nw (
        .VCCD_PAD (VPWR),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );
    sky130_ef_io__vssd_lvc_clamped_pad u_pad_vssd_nw (
        .VSSD_PAD (VGND),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );
    sky130_ef_io__vddio_hvc_clamped_pad u_pad_vddio_nw (
        .VDDIO_PAD (vddio),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );
    sky130_ef_io__vssio_hvc_clamped_pad u_pad_vssio_nw (
        .VSSIO_PAD (vssio),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    // NE corner set (north side + east side)
    sky130_ef_io__vddio_hvc_clamped_pad u_pad_vddio_ne (
        .VDDIO_PAD (vddio),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );
    sky130_ef_io__vssio_hvc_clamped_pad u_pad_vssio_ne (
        .VSSIO_PAD (vssio),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );
    sky130_ef_io__vccd_lvc_clamped_pad u_pad_vccd_ne (
        .VCCD_PAD (VPWR),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );
    sky130_ef_io__vssd_lvc_clamped_pad u_pad_vssd_ne (
        .VSSD_PAD (VGND),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    // SE corner set (east side + south side)
    sky130_ef_io__vddio_hvc_clamped_pad u_pad_vddio_se (
        .VDDIO_PAD (vddio),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );
    sky130_ef_io__vssio_hvc_clamped_pad u_pad_vssio_se (
        .VSSIO_PAD (vssio),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );
    sky130_ef_io__vccd_lvc_clamped_pad u_pad_vccd_se (
        .VCCD_PAD (VPWR),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );
    sky130_ef_io__vssd_lvc_clamped_pad u_pad_vssd_se (
        .VSSD_PAD (VGND),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

    // SW corner set (south side + west side)
    sky130_ef_io__vddio_hvc_clamped_pad u_pad_vddio_sw (
        .VDDIO_PAD (vddio),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );
    sky130_ef_io__vssio_hvc_clamped_pad u_pad_vssio_sw (
        .VSSIO_PAD (vssio),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );
    sky130_ef_io__vccd_lvc_clamped_pad u_pad_vccd_sw (
        .VCCD_PAD (VPWR),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );
    sky130_ef_io__vssd_lvc_clamped_pad u_pad_vssd_sw (
        .VSSD_PAD (VGND),
        .AMUXBUS_A (amuxbus_a), .AMUXBUS_B (amuxbus_b)
    );

endmodule
