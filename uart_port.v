`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// uart_port: a complete UART built from two PinPIO engines.
//
//   Engine TX runs the UART transmit program, engine RX the UART receive
//   program (both from prog_rom). There is no UART shift register or baud
//   generator in this file: all bit timing comes from the engine programs.
//   This module only
//     - loads the programs (at reset and again whenever cfg_apply pulses),
//     - turns bytes into FIFO words and back,
//     - computes / checks the parity bit and the stop bit.
//
//   Configuration (sampled at reset and on cfg_apply; live reconfiguration):
//     cfg_clkdiv      baud = f_clk / (8 * cfg_clkdiv)     e.g. 109 -> 114,679 baud
//     cfg_parity_en   1 = add / check a parity bit        (changes one program word)
//     cfg_parity_odd  1 = odd parity, 0 = even
//     cfg_stop2       1 = two stop bits on transmit       (changes wrap_top)
//
//   Receive status, valid together with rx_valid:
//     rx_perr   parity error        rx_ferr   framing error (stop bit was low)
//     rx_break  break condition (all bits and the stop bit low)
//   Sticky flags (cleared by err_clr): rx_overrun, tx_overflow.
// -----------------------------------------------------------------------------
module uart_port #(
    parameter FIFO_ABITS = 3
)(
    input  wire        clk,
    input  wire        rst,

    input  wire [15:0] cfg_clkdiv,
    input  wire        cfg_parity_en,
    input  wire        cfg_parity_odd,
    input  wire        cfg_stop2,
    input  wire        cfg_apply,      // pulse: stop, reload programs with the new cfg, restart
    output wire        ready,          // engines loaded and running

    input  wire [7:0]  tx_data,
    input  wire        tx_valid,
    output wire        tx_ready,
    output wire        tx_idle,        // nothing queued and the transmitter is waiting

    output reg  [7:0]  rx_data,
    output reg         rx_valid,       // one-clock pulse per received frame
    output reg         rx_perr,
    output reg         rx_ferr,
    output reg         rx_break,
    input  wire        rx_ready,       // 0 = consumer busy (frames queue in the RX FIFO)

    input  wire        err_clr,
    output wire        rx_overrun,
    output wire        tx_overflow,

    output wire        uart_txd,
    input  wire        uart_rxd,

    output wire [4:0]  dbg_pc_tx,
    output wire [4:0]  dbg_pc_rx
);
    // ---- active configuration ---------------------------------------------------------
    reg [15:0] clkdiv;
    reg        par_en, par_odd, stop2;

    // ---- loader: writes both programs, then starts the engines ----------------------
    reg        run;
    reg  [3:0] ld_addr;
    reg        imem_we;
    reg  [4:0] imem_addr;
    reg [15:0] tx_word, rx_word;
    wire [15:0] tx_rom, rx_rom;
    wire [4:0]  tx_len, rx_len;

    prog_rom u_txrom (.prog(2'd0), .nine(par_en), .spi_mode(2'd0),
                      .addr({1'b0, ld_addr}), .word(tx_rom), .len(tx_len));
    prog_rom u_rxrom (.prog(2'd1), .nine(par_en), .spi_mode(2'd0),
                      .addr({1'b0, ld_addr}), .word(rx_rom), .len(rx_len));

    localparam L_LATCH = 2'd0, L_WRITE = 2'd1, L_RUN = 2'd2;
    reg [1:0] lstate;

    always @(posedge clk) begin
        imem_we <= 1'b0;
        if (rst) begin
            lstate <= L_LATCH;  run <= 1'b0;  ld_addr <= 4'd0;
        end else case (lstate)
            L_LATCH: begin                       // take the configuration
                run     <= 1'b0;
                clkdiv  <= cfg_clkdiv;
                par_en  <= cfg_parity_en;
                par_odd <= cfg_parity_odd;
                stop2   <= cfg_stop2;
                ld_addr <= 4'd0;
                lstate  <= L_WRITE;
            end
            L_WRITE: begin                       // one program word per clock
                imem_we   <= 1'b1;
                imem_addr <= {1'b0, ld_addr};
                tx_word   <= tx_rom;
                rx_word   <= rx_rom;
                ld_addr   <= ld_addr + 4'd1;
                if (ld_addr == 4'd7) lstate <= L_RUN;
            end
            L_RUN: begin
                if (cfg_apply) begin run <= 1'b0; lstate <= L_LATCH; end
                else if (!imem_we) run <= 1'b1;  // last write has landed
            end
            default: lstate <= L_LATCH;
        endcase
    end
    assign ready = run;

    // ---- transmit engine ------------------------------------------------------------------
    wire        txf_full, txf_empty;
    wire [7:0]  tp_out, tp_oe;
    wire        parity_bit = (^tx_data) ^ par_odd;      // even: makes the number of ones even
    wire        txf_wr = tx_valid && tx_ready;

    pio_engine #(.FIFO_ABITS(FIFO_ABITS)) u_tx (
        .clk(clk), .rst(rst), .en(run),
        .clkdiv(clkdiv), .wrap_bottom(5'd0), .wrap_top(stop2 ? 5'd4 : 5'd3),
        .out_base(3'd0), .out_count(4'd1), .set_base(3'd0), .set_count(3'd0),
        .in_base(3'd0), .side_base(3'd0), .jmp_pin(3'd0),
        .out_shift_right(1'b1), .in_shift_right(1'b1), .pull_thresh(6'd32),
        .pins_init(8'h01), .pindirs_init(8'h01),
        .imem_we(imem_we), .imem_addr(imem_addr), .imem_wdata(tx_word),
        .txf_wr(txf_wr), .txf_wdata({23'd0, parity_bit, tx_data}),
        .txf_full(txf_full), .txf_empty(txf_empty),
        .rxf_rd(1'b0), .rxf_rdata(), .rxf_empty(), .rxf_full(),
        .err_clr(err_clr), .rx_overrun(), .tx_underflow(), .tx_overflow(tx_overflow),
        .pins_in(8'h00), .pins_out(tp_out), .pins_oe(tp_oe),
        .dbg_pc(dbg_pc_tx), .dbg_tick());

    assign tx_ready = run && !txf_full;
    assign tx_idle  = txf_empty && (dbg_pc_tx == 5'd0);
    assign uart_txd = tp_oe[0] ? tp_out[0] : 1'b1;      // idle high while not driven

    // ---- receive engine -------------------------------------------------------------------
    wire [31:0] rxf_rdata;
    wire        rxf_empty;
    wire        rxf_rd = run && !rxf_empty && rx_ready;

    pio_engine #(.FIFO_ABITS(FIFO_ABITS)) u_rx (
        .clk(clk), .rst(rst), .en(run),
        .clkdiv(clkdiv), .wrap_bottom(5'd0), .wrap_top(5'd7),
        .out_base(3'd0), .out_count(4'd1), .set_base(3'd0), .set_count(3'd0),
        .in_base(3'd0), .side_base(3'd0), .jmp_pin(3'd0),
        .out_shift_right(1'b1), .in_shift_right(1'b1), .pull_thresh(6'd32),
        .pins_init(8'h00), .pindirs_init(8'h00),
        .imem_we(imem_we), .imem_addr(imem_addr), .imem_wdata(rx_word),
        .txf_wr(1'b0), .txf_wdata(32'd0), .txf_full(), .txf_empty(),
        .rxf_rd(rxf_rd), .rxf_rdata(rxf_rdata), .rxf_empty(rxf_empty), .rxf_full(),
        .err_clr(err_clr), .rx_overrun(rx_overrun), .tx_underflow(), .tx_overflow(),
        .pins_in({7'd0, uart_rxd}), .pins_out(), .pins_oe(),
        .dbg_pc(dbg_pc_rx), .dbg_tick());

    // The engine shifted the bits in from the top of the word, last bit at [31]:
    //   no parity : [31] stop, [30:23] data
    //   parity    : [31] stop, [30] parity, [29:22] data
    wire       f_stop = rxf_rdata[31];
    wire       f_par  = rxf_rdata[30];
    wire [7:0] f_data = par_en ? rxf_rdata[29:22] : rxf_rdata[30:23];

    always @(posedge clk) begin
        rx_valid <= 1'b0;
        if (rst) begin
            rx_data <= 8'd0;  rx_perr <= 1'b0;  rx_ferr <= 1'b0;  rx_break <= 1'b0;
        end else if (rxf_rd) begin
            rx_valid <= 1'b1;
            rx_data  <= f_data;
            rx_perr  <= par_en && ((^f_data) ^ f_par ^ par_odd);
            rx_ferr  <= !f_stop;
            rx_break <= !f_stop && (f_data == 8'd0) && !(par_en && f_par);
        end
    end
endmodule
