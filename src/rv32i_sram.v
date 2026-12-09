// rv32i_sram.v -- On-chip 16 KiB SRAM for rv32i_soc_top (M2 extension, Verilog-2005)
// Spec change vs v1.0: v1.0 fixed an external memory interface for the
// whole 64 KiB window (0x0000_0000-0x0000_FFFF). M2 integrated the low
// 8 KiB (0x0000_0000-0x0000_1FFF) on chip with open-source SRAM macros
// and kept the upper window on the external bus. The M2 extension
// widens the on-chip SRAM to 16 KiB (0x0000_0000-0x0000_3FFF) so every
// riscv-tests image fits on chip (measured max 12,672 bytes, see
// README.md "M2 extension"), and the external bus is REMOVED entirely:
// the upper window (0x0000_4000-0x0000_FFFF) is now unmapped (read 0 /
// write ignored, the v1.0-fixed rule for unassigned addresses). The
// specification PDF is NOT rewritten by M2; changes are in README.md.
//
// Macro choice (surveyed 2026-11-29 in the local Ciel PDK,
// ~/.ciel/sky130A/libs.ref/sky130_sram_macros):
//   sky130_sram_2kbyte_1rw1r_32x512_8 -- OpenRAM-generated, 2 KiB,
//   32-bit x 512 words, 1rw1r (port 0: read/write, port 1: read-only).
//   LEF size 683.1 x 416.54 um = 284,538 um^2 per macro (matches its
//   .lib area). Eight banks = 16 KiB, 2,276,304 um^2 = 2.276 mm^2.
//   No 4 KiB macro exists in the local PDK (only 1 KiB and 2 KiB
//   macros are shipped), so 2 KiB x 8 is the only 16 KiB option
//   without generating a new macro with OpenRAM. The alternative
//   1 KiB 32x256 needs 16 banks x 190,713 um^2 = 3.051 mm^2, and the
//   1 KiB 8x1024 macro is 8 bits wide (unsuitable for a 32-bit bus).
//   The 2 KiB macro is therefore the most area-efficient option.
// Port mapping: the core is Harvard, fetching and accessing data in the
// same cycle. Port 1 (read-only) serves instruction fetch, port 0
// (read/write) serves data loads/stores, so no arbitration is needed.
//
// Synchronous-read protocol: the OpenRAM macro registers its inputs on
// the clock edge and drives dout after the following negedge, i.e. a
// read takes effect one cycle after the address is presented, while the
// core's original interface expects combinational reads. This wrapper
// therefore inserts exactly one wait state per SRAM access: the cycle
// the request is first seen is the issue cycle (ready=0, the core
// holds the request), the next cycle ready=1 with valid data. A store
// commits at the negedge after the issue edge, i.e. before the ready
// cycle ends, so the core may advance. A load's data is valid from the
// negedge of the issue cycle and is sampled by the core at the end of
// the ready cycle (the macro model drives dout to X 1 ns after that
// edge, after the core's non-blocking sample).
//
// Flush safety: the core may change the fetch PC while a fetch is
// pending (a branch in EX taken during the issue cycle updates the PC
// even under a fetch stall). The wrapper therefore remembers the
// address it issued (pend_addr) and only asserts ready when the
// currently presented address still matches it. On a mismatch it drops
// the stale request and re-issues for the new address. The data port
// cannot change address while pending (a MEM stall holds the whole
// pipeline and defers flushes), but the same compare is applied for
// symmetry. If a request disappears (address leaves the SRAM window)
// the pending flag is cleared.
//
// Synthesis: the macro is a blackbox. Yosys reads its Verilog model
// with `read_verilog -lib` (see tools/yosys_synth.sh) and LibreLane
// gets it through MACROS / EXTRA_LEFS / EXTRA_GDS / EXTRA_LIBS
// (see librelane/config.yaml). For simulation, compile the PDK macro
// model (sky130_sram_2kbyte_1rw1r_32x512_8.v) alongside this file;
// VERBOSE is forced to 0 here so the model does not print a line per
// access.

`timescale 1ns / 1ps

module rv32i_sram (
    input  wire        clk,
    input  wire        rst_n,
    // Instruction fetch port (read-only, word address in the 16 KiB window)
    input  wire [11:0] i_addr,
    input  wire        i_req,
    output wire [31:0] i_rdata,
    output wire        i_ready,
    // Data port (read/write, word address in the 16 KiB window)
    input  wire [11:0] d_addr,
    input  wire [31:0] d_wdata,    // byte-lane shifted, see rv32i_periph.v
    input  wire [3:0]  d_wmask,    // byte-lane write enables
    input  wire        d_read,
    input  wire        d_write,
    input  wire        d_req,
    output wire [31:0] d_rdata,
    output wire        d_ready
);

    // Pending-request tracking (one per port, independent).
    reg        i_pend;
    reg [11:0] i_pend_addr;
    reg        d_pend;
    reg [11:0] d_pend_addr;

    // Ready only when the pending request's data is valid this cycle
    // AND the core still presents the same address (flush safety).
    assign i_ready = i_pend && i_req && (i_addr == i_pend_addr);
    assign d_ready = d_pend && d_req && (d_addr == d_pend_addr);

    // Bank select: word address bits [11:9] pick one of eight 2 KiB banks,
    // bits [8:0] are the address inside the bank (512 words).
    wire [2:0] i_bank = i_addr[11:9];
    wire [2:0] d_bank = d_addr[11:9];
    wire [2:0] i_pend_bank = i_pend_addr[11:9];
    wire [2:0] d_pend_bank = d_pend_addr[11:9];

    // Per-bank macro outputs (port 1 = fetch read, port 0 = data RW).
    wire [31:0] dout1_0, dout1_1, dout1_2, dout1_3, dout1_4, dout1_5, dout1_6, dout1_7;
    wire [31:0] dout0_0, dout0_1, dout0_2, dout0_3, dout0_4, dout0_5, dout0_6, dout0_7;

    // Read data comes from the bank that was issued to (pend_addr),
    // not from the currently presented address.
    assign i_rdata = (i_pend_bank == 3'd0) ? dout1_0 :
                     (i_pend_bank == 3'd1) ? dout1_1 :
                     (i_pend_bank == 3'd2) ? dout1_2 :
                     (i_pend_bank == 3'd3) ? dout1_3 :
                     (i_pend_bank == 3'd4) ? dout1_4 :
                     (i_pend_bank == 3'd5) ? dout1_5 :
                     (i_pend_bank == 3'd6) ? dout1_6 : dout1_7;
    assign d_rdata = (d_pend_bank == 3'd0) ? dout0_0 :
                     (d_pend_bank == 3'd1) ? dout0_1 :
                     (d_pend_bank == 3'd2) ? dout0_2 :
                     (d_pend_bank == 3'd3) ? dout0_3 :
                     (d_pend_bank == 3'd4) ? dout0_4 :
                     (d_pend_bank == 3'd5) ? dout0_5 :
                     (d_pend_bank == 3'd6) ? dout0_6 : dout0_7;

    // Pending-state sequential logic. Priority per port:
    //   data ready this cycle -> clear (consumed, or discarded by a
    //     flush that fires in the same cycle: the core does not latch);
    //   request gone           -> clear;
    //   new / changed request  -> issue (remember the address).
    // In the issue cycle the macro registers the presented address at
    // the clock edge; the data is valid during the following cycle.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            i_pend      <= 1'b0;
            i_pend_addr <= 12'b0;
            d_pend      <= 1'b0;
            d_pend_addr <= 12'b0;
        end else begin
            if (i_ready)
                i_pend <= 1'b0;
            else if (!i_req)
                i_pend <= 1'b0;
            else if (!i_pend || (i_addr != i_pend_addr)) begin
                i_pend      <= 1'b1;
                i_pend_addr <= i_addr;
            end
            if (d_ready)
                d_pend <= 1'b0;
            else if (!d_req)
                d_pend <= 1'b0;
            else if (!d_pend || (d_addr != d_pend_addr)) begin
                d_pend      <= 1'b1;
                d_pend_addr <= d_addr;
            end
        end
    end

    // Bank 0: words 0x000-0x1FF (byte 0x0000_0000-0x0000_07FF)
    sky130_sram_2kbyte_1rw1r_32x512_8 #(.VERBOSE(0)) u_bank0 (
        .clk0 (clk), .csb0 (~(d_req && (d_bank == 3'd0))),
        .web0 (~d_write), .wmask0 (d_wmask), .addr0 (d_addr[8:0]),
        .din0 (d_wdata), .dout0 (dout0_0),
        .clk1 (clk), .csb1 (~(i_req && (i_bank == 3'd0))),
        .addr1 (i_addr[8:0]), .dout1 (dout1_0)
    );
    // Bank 1: words 0x200-0x3FF (byte 0x0000_0800-0x0000_0FFF)
    sky130_sram_2kbyte_1rw1r_32x512_8 #(.VERBOSE(0)) u_bank1 (
        .clk0 (clk), .csb0 (~(d_req && (d_bank == 3'd1))),
        .web0 (~d_write), .wmask0 (d_wmask), .addr0 (d_addr[8:0]),
        .din0 (d_wdata), .dout0 (dout0_1),
        .clk1 (clk), .csb1 (~(i_req && (i_bank == 3'd1))),
        .addr1 (i_addr[8:0]), .dout1 (dout1_1)
    );
    // Bank 2: words 0x400-0x5FF (byte 0x0000_1000-0x0000_17FF)
    sky130_sram_2kbyte_1rw1r_32x512_8 #(.VERBOSE(0)) u_bank2 (
        .clk0 (clk), .csb0 (~(d_req && (d_bank == 3'd2))),
        .web0 (~d_write), .wmask0 (d_wmask), .addr0 (d_addr[8:0]),
        .din0 (d_wdata), .dout0 (dout0_2),
        .clk1 (clk), .csb1 (~(i_req && (i_bank == 3'd2))),
        .addr1 (i_addr[8:0]), .dout1 (dout1_2)
    );
    // Bank 3: words 0x600-0x7FF (byte 0x0000_1800-0x0000_1FFF)
    sky130_sram_2kbyte_1rw1r_32x512_8 #(.VERBOSE(0)) u_bank3 (
        .clk0 (clk), .csb0 (~(d_req && (d_bank == 3'd3))),
        .web0 (~d_write), .wmask0 (d_wmask), .addr0 (d_addr[8:0]),
        .din0 (d_wdata), .dout0 (dout0_3),
        .clk1 (clk), .csb1 (~(i_req && (i_bank == 3'd3))),
        .addr1 (i_addr[8:0]), .dout1 (dout1_3)
    );

    // Bank 4: words 0x800-0x9FF (byte 0x0000_2000-0x0000_27FF)
    sky130_sram_2kbyte_1rw1r_32x512_8 #(.VERBOSE(0)) u_bank4 (
        .clk0 (clk), .csb0 (~(d_req && (d_bank == 3'd4))),
        .web0 (~d_write), .wmask0 (d_wmask), .addr0 (d_addr[8:0]),
        .din0 (d_wdata), .dout0 (dout0_4),
        .clk1 (clk), .csb1 (~(i_req && (i_bank == 3'd4))),
        .addr1 (i_addr[8:0]), .dout1 (dout1_4)
    );
    // Bank 5: words 0xA00-0xBFF (byte 0x0000_2800-0x0000_2FFF)
    sky130_sram_2kbyte_1rw1r_32x512_8 #(.VERBOSE(0)) u_bank5 (
        .clk0 (clk), .csb0 (~(d_req && (d_bank == 3'd5))),
        .web0 (~d_write), .wmask0 (d_wmask), .addr0 (d_addr[8:0]),
        .din0 (d_wdata), .dout0 (dout0_5),
        .clk1 (clk), .csb1 (~(i_req && (i_bank == 3'd5))),
        .addr1 (i_addr[8:0]), .dout1 (dout1_5)
    );
    // Bank 6: words 0xC00-0xDFF (byte 0x0000_3000-0x0000_37FF)
    sky130_sram_2kbyte_1rw1r_32x512_8 #(.VERBOSE(0)) u_bank6 (
        .clk0 (clk), .csb0 (~(d_req && (d_bank == 3'd6))),
        .web0 (~d_write), .wmask0 (d_wmask), .addr0 (d_addr[8:0]),
        .din0 (d_wdata), .dout0 (dout0_6),
        .clk1 (clk), .csb1 (~(i_req && (i_bank == 3'd6))),
        .addr1 (i_addr[8:0]), .dout1 (dout1_6)
    );
    // Bank 7: words 0xE00-0xFFF (byte 0x0000_3800-0x0000_3FFF)
    sky130_sram_2kbyte_1rw1r_32x512_8 #(.VERBOSE(0)) u_bank7 (
        .clk0 (clk), .csb0 (~(d_req && (d_bank == 3'd7))),
        .web0 (~d_write), .wmask0 (d_wmask), .addr0 (d_addr[8:0]),
        .din0 (d_wdata), .dout0 (dout0_7),
        .clk1 (clk), .csb1 (~(i_req && (i_bank == 3'd7))),
        .addr1 (i_addr[8:0]), .dout1 (dout1_7)
    );

    // Trial 4 (2026-12-09): pre-inserted antenna diodes on every
    // per-bank dout net (dout0/dout1, 16 x 32 = 512 diodes). In the
    // baseline flow these nets are exactly where OpenROAD's antenna
    // repair lands almost all of its SRAM-net diodes (295 of 309,
    // counted in run #11's final DEF), and each post-DRT repair cycle
    // re-routes around the zero-margin macro pin field and adds DRC
    // violations (run #11: 60 -> 117 -> 174 -> 231). Tying a diode to
    // each dout bit from the start is meant to keep these nets out of
    // the repair cycles entirely: placement and routing of the diodes
    // happen in the main flow, not in repair re-routes. Input-side
    // nets (addr/din/clk/control) get no diodes: their receivers are
    // macro pins, the antenna checker assigns them no gate area, and
    // the baseline repair inserted ~none there (din0: 14, rest: 0).
    rv32i_diode32 u_diodes_d0_0 (.sig(dout0_0));
    rv32i_diode32 u_diodes_d0_1 (.sig(dout0_1));
    rv32i_diode32 u_diodes_d0_2 (.sig(dout0_2));
    rv32i_diode32 u_diodes_d0_3 (.sig(dout0_3));
    rv32i_diode32 u_diodes_d0_4 (.sig(dout0_4));
    rv32i_diode32 u_diodes_d0_5 (.sig(dout0_5));
    rv32i_diode32 u_diodes_d0_6 (.sig(dout0_6));
    rv32i_diode32 u_diodes_d0_7 (.sig(dout0_7));
    rv32i_diode32 u_diodes_d1_0 (.sig(dout1_0));
    rv32i_diode32 u_diodes_d1_1 (.sig(dout1_1));
    rv32i_diode32 u_diodes_d1_2 (.sig(dout1_2));
    rv32i_diode32 u_diodes_d1_3 (.sig(dout1_3));
    rv32i_diode32 u_diodes_d1_4 (.sig(dout1_4));
    rv32i_diode32 u_diodes_d1_5 (.sig(dout1_5));
    rv32i_diode32 u_diodes_d1_6 (.sig(dout1_6));
    rv32i_diode32 u_diodes_d1_7 (.sig(dout1_7));

endmodule

// rv32i_diode32 -- ties one sky130 antenna diode to each bit of a
// 32-bit net. The keep attribute stops synthesis from dropping the
// single-pin diode instances as unused logic.
module rv32i_diode32 (
    input wire [31:0] sig
);
    genvar i;
    generate
        for (i = 0; i < 32; i = i + 1) begin : g_diode
            (* keep = "true" *)
            sky130_fd_sc_hd__diode_2 u_diode (.DIODE(sig[i]));
        end
    endgenerate
endmodule

// Blackbox declaration of the PDK antenna diode cell (single pin
// DIODE; VPWR/VGND exist only under USE_POWER_PINS in the PDK model,
// matching how OpenROAD's own repair inserts this cell). Declared
// here so RTL simulation, lint and synthesis elaborate the
// instantiations above; the physical cell comes from the PDK
// liberty/LEF views, exactly like the SRAM macro blackbox.
module sky130_fd_sc_hd__diode_2 (
    DIODE
);
    input wire DIODE;
endmodule
