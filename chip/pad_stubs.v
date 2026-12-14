// pad_stubs.v -- blackbox declarations for the sky130_ef_io pad cells
// instantiated by rv32i_chip.v, used only for the pre-synthesis in
// synth_chip.ys. Port names, directions and widths are copied from the
// PDK Verilog models (sky130_fd_io/verilog/sky130_ef_io.v) so the
// synthesized netlist matches the LEF pin lists exactly. The LibreLane
// Chip flow binds the instances to the PDK LEF/GDS views; these stubs
// never reach the layout.
//
// Exception: the gpiov2_pad_wrapped stub omits the ten supply pins
// (VCCD, VSSD, VDDIO, ...). Those are pg_pins in the cell liberty, so
// the flow's netlist checker rejects them as module ports; they are
// connected by global connections instead (see src/rv32i_chip.v).

(* blackbox *)
module sky130_ef_io__gpiov2_pad_wrapped (
    output wire IN,
    output wire IN_H,
    output wire TIE_HI_ESD,
    output wire TIE_LO_ESD,
    input  wire OUT,
    input  wire OE_N,
    input  wire HLD_H_N,
    input  wire ENABLE_H,
    input  wire ENABLE_INP_H,
    input  wire ENABLE_VDDA_H,
    input  wire ENABLE_VSWITCH_H,
    input  wire ENABLE_VDDIO,
    input  wire INP_DIS,
    input  wire IB_MODE_SEL,
    input  wire VTRIP_SEL,
    input  wire SLOW,
    input  wire HLD_OVR,
    input  wire ANALOG_EN,
    input  wire ANALOG_SEL,
    input  wire ANALOG_POL,
    input  wire [2:0] DM,
    inout  wire PAD,
    inout  wire PAD_A_NOESD_H,
    inout  wire PAD_A_ESD_0_H,
    inout  wire PAD_A_ESD_1_H,
    inout  wire AMUXBUS_A,
    inout  wire AMUXBUS_B
);
endmodule

(* blackbox *)
module sky130_ef_io__vccd_lvc_clamped_pad (
    inout wire AMUXBUS_A,
    inout wire AMUXBUS_B,
    inout wire VCCD_PAD,
    inout wire VSSA,
    inout wire VDDA,
    inout wire VSWITCH,
    inout wire VDDIO_Q,
    inout wire VCCHIB,
    inout wire VDDIO,
    inout wire VCCD,
    inout wire VSSIO,
    inout wire VSSD,
    inout wire VSSIO_Q
);
endmodule

(* blackbox *)
module sky130_ef_io__vssd_lvc_clamped_pad (
    inout wire AMUXBUS_A,
    inout wire AMUXBUS_B,
    inout wire VSSD_PAD,
    inout wire VSSA,
    inout wire VDDA,
    inout wire VSWITCH,
    inout wire VDDIO_Q,
    inout wire VCCHIB,
    inout wire VDDIO,
    inout wire VCCD,
    inout wire VSSIO,
    inout wire VSSD,
    inout wire VSSIO_Q
);
endmodule

(* blackbox *)
module sky130_ef_io__vddio_hvc_clamped_pad (
    inout wire AMUXBUS_A,
    inout wire AMUXBUS_B,
    inout wire VDDIO_PAD,
    inout wire VSSA,
    inout wire VDDA,
    inout wire VSWITCH,
    inout wire VDDIO_Q,
    inout wire VCCHIB,
    inout wire VDDIO,
    inout wire VCCD,
    inout wire VSSIO,
    inout wire VSSD,
    inout wire VSSIO_Q
);
endmodule

(* blackbox *)
module sky130_ef_io__vssio_hvc_clamped_pad (
    inout wire AMUXBUS_A,
    inout wire AMUXBUS_B,
    inout wire VSSIO_PAD,
    inout wire VSSA,
    inout wire VDDA,
    inout wire VSWITCH,
    inout wire VDDIO_Q,
    inout wire VCCHIB,
    inout wire VDDIO,
    inout wire VCCD,
    inout wire VSSIO,
    inout wire VSSD,
    inout wire VSSIO_Q
);
endmodule
