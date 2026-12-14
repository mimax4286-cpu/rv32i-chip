// rv32i_periph.v -- MMIO peripherals + external memory bus for rv32i_soc_top
// (Verilog-2005)
// Spec: RV32I Chip Specification v1.0 (M0 fixed), sections 2, 5, 7
//
// This module replaces rv32i_mem.v (M3). The 64 KiB RAM array that lived
// here was a behavioural simulation model and is NOT synthesisable, so it
// was moved out of the chip in M3 (external dual-port memory bus, with
// the simulation RAM in the testbench). UART / GPIO / timer stay on
// chip as MMIO peripherals.
//
// M2 change: the low 8 KiB of the RAM window (0x0000_0000-0x0000_1FFF)
// was on-chip SRAM (src/rv32i_sram.v, 4x OpenRAM 2 KiB macros); the
// upper window stayed on the external bus. M2 extension: the on-chip
// SRAM is widened to 16 KiB (0x0000_0000-0x0000_3FFF, 8x 2 KiB macros)
// so every riscv-tests image fits on chip (measured max 12,672 bytes),
// and the external memory bus is REMOVED entirely. The upper window
// (0x0000_4000-0x0000_FFFF) is now unmapped (read 0 / write ignored,
// the v1.0-fixed rule for unassigned addresses). This is a deviation
// from spec v1.0 (external interface for the whole window), recorded
// in README.md; the spec PDF is not rewritten. The SRAM is synchronous,
// so it costs one wait state per access (rv32i_sram.v); the core's
// existing valid/ready stall logic absorbs it, and the wrapper drops
// stale fetches on a branch flush.
//
// Address map (M2 extension: the low 16 KiB is on-chip SRAM; the
// external memory bus is removed, so the upper RAM window is unmapped;
// MMIO / unmapped unchanged):
//   0x0000_0000 - 0x0000_3FFF  on-chip SRAM, 16 KiB (4096 words)
//   0x0000_4000 - 0x0000_FFFF  unmapped: read 0, write ignored
//   0x1000_0000 - 0x1000_00FF  UART
//   0x1000_0100 - 0x1000_01FF  GPIO (8-bit)
//   0x1000_0200 - 0x1000_02FF  Timer
//   otherwise                 unmapped: read 0, write ignored (v1.0 fixed)
//
// UART is a minimal TX serializer + RX receiver (115200 bps @ 50 MHz
// default divider, DIV shared). RX (implemented 2026-12-14, option A):
// 8N1, polling only, no interrupt. STATUS bit0 = rx_ready; reading
// RXDATA returns the received byte and clears rx_ready. 1-byte
// buffer: on overrun the old byte is kept and the new byte dropped
// (no overrun flag). uart_rx passes a 2-FF synchronizer; the start
// bit is verified at mid-bit (false starts/glitches are rejected),
// data/stop are sampled at mid-bit every DIV+1 cycles (same bit
// period as TX). A stop bit sampled as 0 discards the byte (framing
// error, no flag). Timer is a 32-bit
// free-running counter with a compare register; timer_irq is level
// sensitive and feeds mip.mtip in the core.
//
// NOTE on the Harvard interface: the core fetches and accesses data in
// the same cycle, so the on-chip SRAM uses 1rw1r macros (port 1 serves
// instruction fetch, port 0 serves data loads/stores -- see
// rv32i_sram.v). No arbitration is needed.

`timescale 1ns / 1ps

module rv32i_periph (
    input  wire        clk,
    input  wire        rst_n,
    // Instruction fetch port (read only, combinational)
    input  wire [31:0] imem_addr,
    output wire [31:0] imem_rdata,
    // Data port
    input  wire [31:0] dmem_addr,
    input  wire [31:0] dmem_wdata,
    input  wire        dmem_read,
    input  wire        dmem_write,
    input  wire [1:0]  dmem_size,       // 0=byte, 1=halfword, 2=word
    output wire [31:0] dmem_rdata,
    // Ready signals for the core pipeline (1 = access completes this cycle)
    output wire        imem_ready,
    output wire        dmem_ready,
    // Timer interrupt (level)
    output wire        timer_irq,
    // UART pins
    input  wire        uart_rx,
    output wire        uart_tx,
    // GPIO pins
    input  wire [7:0]  gpio_in,
    output wire [7:0]  gpio_out,
    output wire [7:0]  gpio_oe
    // NOTE (M2 extension): the external memory bus was removed --
    // the whole 16 KiB RAM window is on-chip SRAM, so this module has
    // no off-chip memory ports. The top level has 28 pins total.
);

    // ------------------------------------------------------------------
    // UART registers
    // ------------------------------------------------------------------
    localparam [15:0] UART_DIV_DEFAULT = 16'd434; // 50 MHz / 115200 bps

    reg [15:0] uart_div;
    reg [7:0]  uart_tx_data;
    reg        uart_tx_busy;
    reg [9:0]  uart_tx_shift;   // {stop, data[7:0], start}; LSB first
    reg [3:0]  uart_tx_cnt;     // bits remaining
    reg [15:0] uart_div_cnt;
    reg [7:0]  uart_tx_last;    // last byte fully transmitted (test observation)
    reg [31:0] uart_tx_count;   // number of bytes fully transmitted

    assign uart_tx = uart_tx_busy ? uart_tx_shift[0] : 1'b1;

    // UART RX receiver (8N1, polling; see header comment).
    reg        uart_rx_sync0;   // 2-FF synchronizer, stage 1
    reg        uart_rx_sync1;   // 2-FF synchronizer, stage 2
    reg        uart_rx_prev;    // synced value last cycle (edge detect)
    reg        uart_rx_busy;
    reg [3:0]  uart_rx_bit;     // 0=start, 1..8=data[0..7], 9=stop
    reg [15:0] uart_rx_div_cnt;
    reg [7:0]  uart_rx_shift;
    reg [7:0]  uart_rx_data;    // 1-byte receive buffer
    reg        uart_rx_ready;   // STATUS bit0

    // ------------------------------------------------------------------
    // GPIO registers
    // ------------------------------------------------------------------
    reg [7:0] gpio_dir;
    reg [7:0] gpio_out_r;

    assign gpio_out = gpio_out_r & gpio_dir;
    assign gpio_oe  = gpio_dir;

    // ------------------------------------------------------------------
    // Timer registers
    // ------------------------------------------------------------------
    reg        timer_ctrl;      // bit0: enable
    reg [31:0] timer_count;
    reg [31:0] timer_cmp;

    assign timer_irq = timer_ctrl && (timer_cmp != 32'b0) &&
                       (timer_count >= timer_cmp);

    // ------------------------------------------------------------------
    // Address decode
    // ------------------------------------------------------------------
    wire rxdata_read = dmem_read && (dmem_addr[31:8] == 24'h100000) &&
                       (dmem_addr[7:0] == 8'h08);
    wire in_ram   = (dmem_addr[31:16] == 16'h0000);
    wire in_uart  = (dmem_addr[31:8]  == 24'h100000);
    wire in_gpio  = (dmem_addr[31:8]  == 24'h100001);
    wire in_timer = (dmem_addr[31:8]  == 24'h100002);

    wire in_ram_i  = (imem_addr[31:16] == 16'h0000);

    // M2 extension: on-chip SRAM window is the low 16 KiB
    // (0x0000_0000-0x0000_3FFF); the upper window is unmapped.
    wire in_sram   = in_ram   && (dmem_addr[15:14] == 2'b00);
    wire in_sram_i = in_ram_i && (imem_addr[15:14] == 2'b00);

    // Byte-enable mask for data writes, and byte-lane-shifted write data.
    // dmem_wdata carries the write byte(s) already shifted into the
    // addressed lane(s); wr_mask selects which lanes are written.
    reg [3:0]  wr_mask;
    reg [31:0] wr_data_shifted;
    always @* begin
        case (dmem_size)
            2'b00: begin // byte
                wr_mask = 4'b0001 << dmem_addr[1:0];
                wr_data_shifted = {4{dmem_wdata[7:0]}} << {dmem_addr[1:0], 3'b000};
            end
            2'b01: begin // halfword
                wr_mask = dmem_addr[1] ? 4'b1100 : 4'b0011;
                wr_data_shifted = {2{dmem_wdata[15:0]}} << {dmem_addr[1], 4'b0000};
            end
            default: begin // word
                wr_mask = 4'b1111;
                wr_data_shifted = dmem_wdata;
            end
        endcase
    end

    // ------------------------------------------------------------------
    // On-chip SRAM (M2 extension): low 16 KiB of the RAM window.
    // ------------------------------------------------------------------
    wire [31:0] sram_i_rdata;
    wire        sram_i_ready;
    wire [31:0] sram_d_rdata;
    wire        sram_d_ready;

    rv32i_sram u_sram (
        .clk     (clk),
        .rst_n   (rst_n),
        .i_addr  (imem_addr[13:2]),
        .i_req   (in_sram_i),
        .i_rdata (sram_i_rdata),
        .i_ready (sram_i_ready),
        .d_addr  (dmem_addr[13:2]),
        .d_wdata (wr_data_shifted),
        .d_wmask (wr_mask),
        .d_read  (dmem_read && in_sram),
        .d_write (dmem_write && in_sram),
        .d_req   (in_sram && (dmem_read || dmem_write)),
        .d_rdata (sram_d_rdata),
        .d_ready (sram_d_ready)
    );

    // Ready: SRAM ready for the on-chip window, always ready for
    // MMIO / unmapped accesses (handled inside this module).
    assign imem_ready = in_sram_i ? sram_i_ready : 1'b1;
    assign dmem_ready = in_sram ? sram_d_ready : 1'b1;

    // ------------------------------------------------------------------
    // Combinational read muxes (MMIO / external RAM / unmapped).
    // ------------------------------------------------------------------
    reg [31:0] imem_rdata_r;
    reg [31:0] dmem_rdata_r;
    assign imem_rdata = imem_rdata_r;
    assign dmem_rdata = dmem_rdata_r;

    always @* begin
        if (in_sram_i)
            imem_rdata_r = sram_i_rdata;
        else if (imem_addr[31:8] == 24'h100000) begin
            case (imem_addr[7:0])
                8'h04: imem_rdata_r = {29'b0, 1'b0, ~uart_tx_busy, uart_rx_ready};
                8'h08: imem_rdata_r = {24'b0, uart_rx_data};
                8'h0c: imem_rdata_r = {16'b0, uart_div};
                default: imem_rdata_r = 32'b0;
            endcase
        end else if (imem_addr[31:8] == 24'h100001) begin
            case (imem_addr[7:0])
                8'h00: imem_rdata_r = {24'b0, gpio_dir};
                8'h04: imem_rdata_r = {24'b0, gpio_out_r};
                8'h08: imem_rdata_r = {24'b0, gpio_in};
                default: imem_rdata_r = 32'b0;
            endcase
        end else if (imem_addr[31:8] == 24'h100002) begin
            case (imem_addr[7:0])
                8'h00: imem_rdata_r = {31'b0, timer_ctrl};
                8'h04: imem_rdata_r = timer_count;
                8'h08: imem_rdata_r = timer_cmp;
                default: imem_rdata_r = 32'b0;
            endcase
        end else
            imem_rdata_r = 32'b0; // unmapped: read 0 (v1.0 fixed)
    end

    always @* begin
        if (in_sram)
            dmem_rdata_r = sram_d_rdata;
        else if (dmem_addr[31:8] == 24'h100000) begin
            case (dmem_addr[7:0])
                8'h04: dmem_rdata_r = {29'b0, 1'b0, ~uart_tx_busy, uart_rx_ready}; // STATUS: bit1=tx_ready, bit0=rx_ready
                8'h08: dmem_rdata_r = {24'b0, uart_rx_data};                       // RXDATA: read clears rx_ready
                8'h0c: dmem_rdata_r = {16'b0, uart_div};                  // DIV
                default: dmem_rdata_r = 32'b0;
            endcase
        end else if (dmem_addr[31:8] == 24'h100001) begin
            case (dmem_addr[7:0])
                8'h00: dmem_rdata_r = {24'b0, gpio_dir};
                8'h04: dmem_rdata_r = {24'b0, gpio_out_r};
                8'h08: dmem_rdata_r = {24'b0, gpio_in};
                default: dmem_rdata_r = 32'b0;
            endcase
        end else if (dmem_addr[31:8] == 24'h100002) begin
            case (dmem_addr[7:0])
                8'h00: dmem_rdata_r = {31'b0, timer_ctrl};
                8'h04: dmem_rdata_r = timer_count;
                8'h08: dmem_rdata_r = timer_cmp;
                default: dmem_rdata_r = 32'b0;
            endcase
        end else
            dmem_rdata_r = 32'b0; // unmapped: read 0 (v1.0 fixed)
    end

    // ------------------------------------------------------------------
    // Sequential logic: MMIO writes, UART TX, timer counter.
    // RAM-window writes go to the on-chip SRAM (low 16 KiB) and are
    // NOT handled here; writes to the unmapped upper window are
    // ignored (v1.0 fixed).
    // ------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            uart_div       <= UART_DIV_DEFAULT;
            uart_tx_data   <= 8'b0;
            uart_tx_busy   <= 1'b0;
            uart_tx_shift  <= 10'b0;
            uart_tx_cnt    <= 4'b0;
            uart_div_cnt   <= 16'b0;
            uart_tx_last   <= 8'b0;
            uart_tx_count  <= 32'b0;
            uart_rx_sync0  <= 1'b1;
            uart_rx_sync1  <= 1'b1;
            uart_rx_prev   <= 1'b1;
            uart_rx_busy   <= 1'b0;
            uart_rx_bit    <= 4'b0;
            uart_rx_div_cnt <= 16'b0;
            uart_rx_shift  <= 8'b0;
            uart_rx_data   <= 8'b0;
            uart_rx_ready  <= 1'b0;
            gpio_dir       <= 8'b0;
            gpio_out_r     <= 8'b0;
            timer_ctrl     <= 1'b0;
            timer_count    <= 32'b0;
            timer_cmp      <= 32'b0;
        end else begin
            // --- timer counter (free-running while enabled) ---
            if (timer_ctrl)
                timer_count <= timer_count + 32'd1;

            // --- UART TX serializer ---
            if (uart_tx_busy) begin
                if (uart_div_cnt >= uart_div) begin
                    uart_div_cnt <= 16'b0;
                    uart_tx_shift <= {1'b1, uart_tx_shift[9:1]};
                    if (uart_tx_cnt == 4'd1) begin
                        uart_tx_busy  <= 1'b0;
                        uart_tx_last  <= uart_tx_data;
                        uart_tx_count <= uart_tx_count + 32'd1;
                    end
                    uart_tx_cnt <= uart_tx_cnt - 4'd1;
                end else begin
                    uart_div_cnt <= uart_div_cnt + 16'b1;
                end
            end

            // --- UART RX receiver ---
            // 2-FF synchronizer + falling-edge detect on the synced line.
            uart_rx_sync0 <= uart_rx;
            uart_rx_sync1 <= uart_rx_sync0;
            uart_rx_prev  <= uart_rx_sync1;

            // RXDATA read clears rx_ready. Placed before the receiver
            // FSM so that a byte completing in the same cycle as the
            // read wins (its set assignment below overrides this clear).
            if (rxdata_read)
                uart_rx_ready <= 1'b0;

            if (!uart_rx_busy) begin
                // Idle: start bit begins on a falling edge.
                if (uart_rx_prev && !uart_rx_sync1) begin
                    uart_rx_busy    <= 1'b1;
                    uart_rx_bit     <= 4'd0;
                    uart_rx_div_cnt <= 16'b0;
                end
            end else if (uart_rx_bit == 4'd0) begin
                // Verify the start bit at mid-bit; reject glitches.
                if (uart_rx_div_cnt >= {1'b0, uart_div[15:1]}) begin
                    uart_rx_div_cnt <= 16'b0;
                    if (!uart_rx_sync1)
                        uart_rx_bit <= 4'd1;
                    else
                        uart_rx_busy <= 1'b0; // false start
                end else begin
                    uart_rx_div_cnt <= uart_rx_div_cnt + 16'd1;
                end
            end else begin
                // Data bits and stop bit: sample every DIV+1 cycles
                // (same bit period as TX), landing at mid-bit.
                if (uart_rx_div_cnt >= uart_div) begin
                    uart_rx_div_cnt <= 16'b0;
                    if (uart_rx_bit <= 4'd8) begin
                        uart_rx_shift <= {uart_rx_sync1, uart_rx_shift[7:1]};
                        uart_rx_bit   <= uart_rx_bit + 4'd1;
                    end else begin
                        // Stop bit: accept only if sampled 1, and only
                        // if the 1-byte buffer is empty (overrun keeps
                        // the old byte and drops the new one).
                        uart_rx_busy <= 1'b0;
                        if (uart_rx_sync1 && (!uart_rx_ready || rxdata_read)) begin
                            uart_rx_data  <= uart_rx_shift;
                            uart_rx_ready <= 1'b1;
                        end
                    end
                end else begin
                    uart_rx_div_cnt <= uart_rx_div_cnt + 16'd1;
                end
            end

            // --- data-port writes (MMIO only) ---
            if (dmem_write && !in_ram) begin
                if (in_uart) begin
                    case (dmem_addr[7:0])
                        8'h00: begin // TXDATA: start transmission if idle
                            if (!uart_tx_busy) begin
                                uart_tx_data  <= dmem_wdata[7:0];
                                uart_tx_shift <= {1'b1, dmem_wdata[7:0], 1'b0};
                                uart_tx_cnt   <= 4'd10;
                                uart_tx_busy  <= 1'b1;
                                uart_div_cnt  <= 16'b0;
                            end
                        end
                        8'h0c: uart_div <= dmem_wdata[15:0];
                        default: ;
                    endcase
                end else if (in_gpio) begin
                    case (dmem_addr[7:0])
                        8'h00: gpio_dir   <= dmem_wdata[7:0];
                        8'h04: gpio_out_r <= dmem_wdata[7:0];
                        default: ;
                    endcase
                end else if (in_timer) begin
                    case (dmem_addr[7:0])
                        8'h00: timer_ctrl  <= dmem_wdata[0];
                        8'h04: timer_count <= dmem_wdata;
                        8'h08: timer_cmp   <= dmem_wdata;
                        default: ;
                    endcase
                end
                // unmapped writes are ignored (v1.0 fixed)
            end
        end
    end

endmodule
