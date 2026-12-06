// ------------------------------------------------------------------
// rv32i_prefix_adder.v -- 32-bit Kogge-Stone prefix adder (Verilog-2005)
//
//   {cout, sum} = a + b + cin
//
// Experiment (2026-11-30): drop-in replacement for the behavioural
// '+'/'-' in the EX stage of rv32i_core.v.  Synthesis of the plain
// operators produced a ripple carry chain (~19 sky130 maj3 gates,
// ~7.5 ns at TT) on the critical path
//   SRAM data out -> load align/sign-extend -> forwarding mux ->
//   EX adder -> EX/MEM register.
// A Kogge-Stone network computes all carries in log2(32) = 5 prefix
// levels (spans 1, 2, 4, 8, 16) instead of a 32-deep ripple.
//
// Subtraction is done by the caller as a + ~b + 1 (cin = 1); for a
// subtraction, cout = 1 means "no borrow" (a >= b, unsigned).
// ------------------------------------------------------------------
`timescale 1ns / 1ps
module rv32i_prefix_adder (
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire        cin,
    output wire [31:0] sum,
    output wire        cout
);
    // Bit generate / propagate
    wire [31:0] g0 = a & b;
    wire [31:0] p0 = a ^ b;

    // Prefix levels.  Group combine for bit i at span s:
    //   G = Gprev[i] | (Pprev[i] & Gprev[i-s])
    //   P = Pprev[i] & Pprev[i-s]
    // For i < s the lower group is the identity (G = 0, P = 1), hence
    // the zero fill in the shifted generate vectors and the ones fill
    // in the shifted propagate vectors.
    wire [31:0] g1 = g0 | (p0 & (g0 << 1));
    wire [31:0] p1 =      p0 & ((p0 << 1) | 32'h0000_0001);
    wire [31:0] g2 = g1 | (p1 & (g1 << 2));
    wire [31:0] p2 =      p1 & ((p1 << 2) | 32'h0000_0003);
    wire [31:0] g3 = g2 | (p2 & (g2 << 4));
    wire [31:0] p3 =      p2 & ((p2 << 4) | 32'h0000_000f);
    wire [31:0] g4 = g3 | (p3 & (g3 << 8));
    wire [31:0] p4 =      p3 & ((p3 << 8) | 32'h0000_00ff);
    wire [31:0] g5 = g4 | (p4 & (g4 << 16));
    wire [31:0] p5 =      p4 & ((p4 << 16) | 32'h0000_ffff);

    // Carry into bit i (i >= 1) is the group carry out of bits [i-1:0]
    // after the last prefix level; carry into bit 0 is cin.
    wire [31:0] carry = {(g5[30:0] | (p5[30:0] & {31{cin}})), cin};

    assign sum  = p0 ^ carry;
    assign cout = g5[31] | (p5[31] & cin);
endmodule
