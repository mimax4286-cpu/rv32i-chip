// rv32i_soc_top.v -- Minimal RV32I SoC top (Verilog-2005)
// Spec: RV32I Chip Specification v1.0 (M0 fixed), sections 2, 5 and 7
//   Top module name: rv32i_soc_top
//   Single clock domain, async-assert / sync-release reset (rst_n),
//   50 MHz target, Sky130A (LibreLane, M3).
//
// M2 change: the low 8 KiB of the RAM window (0x0000_0000-0x0000_1FFF)
// was on-chip SRAM (src/rv32i_sram.v, 4x OpenRAM 2 KiB macros in
// rv32i_periph.u_sram); the upper window stayed on the external
// memory bus. M2 extension: the on-chip SRAM is widened to 16 KiB
// (0x0000_0000-0x0000_3FFF, 8x 2 KiB macros) so every riscv-tests
// image fits on chip (measured max 12,672 bytes), and the external
// memory bus is REMOVED entirely. The upper window (0x0000_4000-
// 0x0000_FFFF) is now unmapped (read 0 / write ignored, the v1.0-fixed
// rule for unassigned addresses). The top therefore has 28 pins:
// clk, rst_n, UART TX/RX, GPIO 8-bit in/out/oe -- down from 162.
// A future program larger than 16 KiB would need a larger on-chip
// SRAM (e.g. 32 KiB = 2 KiB x 16) or the external bus re-added;
// see README.md "M2 extension".
//
// Pin placement / package is an M2 decision (spec section 9.3 item 7).
// The pin list below is PROVISIONAL (minimal). See README.md.

`timescale 1ns / 1ps

module rv32i_soc_top (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        uart_rx,      // v1: RX stub in rv32i_periph (not used)
    output wire        uart_tx,
    input  wire [7:0]  gpio_in,
    output wire [7:0]  gpio_out,
    output wire [7:0]  gpio_oe
    // NOTE (M2 extension): no external memory bus -- the 16 KiB RAM
    // window is entirely on-chip SRAM. 28 pins total.
);

    wire [31:0] imem_addr;
    wire [31:0] imem_rdata;
    wire        imem_ready;
    wire [31:0] dmem_addr;
    wire [31:0] dmem_wdata;
    wire        dmem_read;
    wire        dmem_write;
    wire [1:0]  dmem_size;
    wire [31:0] dmem_rdata;
    wire        dmem_ready;
    wire        timer_irq;

    rv32i_core u_core (
        .clk        (clk),
        .rst_n      (rst_n),
        .imem_addr  (imem_addr),
        .imem_rdata (imem_rdata),
        .imem_ready (imem_ready),
        .dmem_addr  (dmem_addr),
        .dmem_wdata (dmem_wdata),
        .dmem_read  (dmem_read),
        .dmem_write (dmem_write),
        .dmem_size  (dmem_size),
        .dmem_rdata (dmem_rdata),
        .dmem_ready (dmem_ready),
        .timer_irq  (timer_irq)
    );

    rv32i_periph u_periph (
        .clk        (clk),
        .rst_n      (rst_n),
        .imem_addr  (imem_addr),
        .imem_rdata (imem_rdata),
        .dmem_addr  (dmem_addr),
        .dmem_wdata (dmem_wdata),
        .dmem_read  (dmem_read),
        .dmem_write (dmem_write),
        .dmem_size  (dmem_size),
        .dmem_rdata (dmem_rdata),
        .imem_ready (imem_ready),
        .dmem_ready (dmem_ready),
        .timer_irq  (timer_irq),
        .uart_rx    (uart_rx),
        .uart_tx    (uart_tx),
        .gpio_in    (gpio_in),
        .gpio_out   (gpio_out),
        .gpio_oe    (gpio_oe)
    );

endmodule
