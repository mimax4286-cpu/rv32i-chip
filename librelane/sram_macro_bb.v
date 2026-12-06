// sram_macro_bb.v -- Verilog header (blackbox declaration) for the
// OpenRAM SRAM macro sky130_sram_2kbyte_1rw1r_32x512_8.
//
// Purpose: the MACROS "vh" view in librelane/config.yaml, used by
// LibreLane's Verilator.Lint step. The lint step blackboxes macros
// from their vh/pnl/nl views; the PDK behavioural model cannot be
// used as the nl view because the Yosys-generated blackbox drops the
// model's parameters, and src/rv32i_sram.v instantiates the macro
// with #(.VERBOSE(0)) (Verilator: PINNOTFOUND). This header declares
// exactly the model's ports and parameters (copied from
// sky130A/libs.ref/sky130_sram_macros/verilog/
// sky130_sram_2kbyte_1rw1r_32x512_8.v) with no internals.
//
// Simulation and synthesis do NOT use this file: RTL simulation uses
// the PDK behavioural model (Makefile SRAM_MODEL) and synthesis uses
// the liberty/LEF/GDS views (tools/yosys_synth.sh, MACROS lib/lef/gds).
module sky130_sram_2kbyte_1rw1r_32x512_8(
`ifdef USE_POWER_PINS
    vccd1, vssd1,
`endif
    clk0,csb0,web0,wmask0,addr0,din0,dout0,
    clk1,csb1,addr1,dout1
  );
  parameter NUM_WMASKS = 4;
  parameter DATA_WIDTH = 32;
  parameter ADDR_WIDTH = 9;
  parameter RAM_DEPTH = 1 << ADDR_WIDTH;
  parameter DELAY = 3;
  parameter VERBOSE = 1;
  parameter T_HOLD = 1;
`ifdef USE_POWER_PINS
  inout vccd1;
  inout vssd1;
`endif
  input clk0;
  input csb0;
  input web0;
  input [NUM_WMASKS-1:0] wmask0;
  input [ADDR_WIDTH-1:0] addr0;
  input [DATA_WIDTH-1:0] din0;
  output [DATA_WIDTH-1:0] dout0;
  input clk1;
  input csb1;
  input [ADDR_WIDTH-1:0] addr1;
  output [DATA_WIDTH-1:0] dout1;
endmodule
