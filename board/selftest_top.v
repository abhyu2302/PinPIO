`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// selftest_top: tests the PinPIO engines on the real ZedBoard with NO Pmods.
//
//   The 8 switches set a byte. A button sends it through a PinPIO protocol and
//   the byte that comes back is shown on the 8 LEDs.
//
//   BTNC  send the byte over UART  (engine TX -> JA1 ... JA2 -> engine RX)
//   BTNU  send the byte over SPI   (full duplex: MOSI JB2 ... JB3 MISO)
//   BTNR  next format, changed live (engines re-programmed, no re-synthesis):
//           0: UART 115200 8N1  + SPI mode 0     2: UART 230400 8O2 + SPI mode 2
//           1: UART   9600 8E1  + SPI mode 1     3: UART  57600 8N1 + SPI mode 3
//   BTNL  loopback: internal (default, nothing to plug in) <-> external
//         (external = the signal really leaves the FPGA and comes back through
//          a jumper wire: JA1 to JA2 for UART, JB2 to JB3 for SPI)
//   BTND  LED view: received byte <-> status
//
//   Status view:  LD0 last test passed     LD1 last test failed / no answer
//                 LD2 last test was SPI    LD3 external loopback selected
//                 LD5:LD4 format number    LD6 parity / framing error seen
//                 LD7 engines running
//
//   The probe nets are marked for the Vivado ILA (logic analyser inside the FPGA),
//   so the real waveforms can be watched over the JTAG cable.
// -----------------------------------------------------------------------------
module selftest_top #(
    parameter CLK_PER_MS   = 100_000,     // button debounce scale (reduce in simulation only)
    parameter TIMEOUT_CLKS = 2_000_000    // 20 ms without an answer = test failed
)(
    input  wire       clk,
    input  wire [7:0] sw,
    input  wire       btnc, btnu, btnl, btnr, btnd,
    output wire       ja_tx,           // JA1  UART out
    input  wire       ja_rx,           // JA2  UART in
    output wire       jb_cs,           // JB1
    output wire       jb_mosi,         // JB2
    input  wire       jb_miso,         // JB3
    output wire       jb_sck,          // JB4
    output wire [7:0] led
);
    reg [4:0] por = 5'd0;
    wire rst = ~por[4];
    always @(posedge clk) if (!por[4]) por <= por + 5'd1;

    // ---- buttons ----------------------------------------------------------------------
    wire p_c, p_u, p_l, p_r, p_d;
    debounce #(.STABLE(10 * CLK_PER_MS)) d_c (.clk(clk), .btn(btnc), .level(), .press(p_c));
    debounce #(.STABLE(10 * CLK_PER_MS)) d_u (.clk(clk), .btn(btnu), .level(), .press(p_u));
    debounce #(.STABLE(10 * CLK_PER_MS)) d_l (.clk(clk), .btn(btnl), .level(), .press(p_l));
    debounce #(.STABLE(10 * CLK_PER_MS)) d_r (.clk(clk), .btn(btnr), .level(), .press(p_r));
    debounce #(.STABLE(10 * CLK_PER_MS)) d_d (.clk(clk), .btn(btnd), .level(), .press(p_d));

    reg [1:0] fmt;
    reg       ext, view, apply;
    always @(posedge clk) begin
        apply <= 1'b0;
        if (rst) begin fmt <= 2'd0; ext <= 1'b0; view <= 1'b0; end
        else begin
            if (p_r) begin fmt <= fmt + 2'd1; apply <= 1'b1; end
            if (p_l) ext  <= ~ext;
            if (p_d) view <= ~view;
        end
    end

    // format table
    reg [15:0] u_div;  reg u_pen, u_podd, u_stop2;
    always @(*) begin
        case (fmt)
            2'd0:    begin u_div = 16'd109;  u_pen = 1'b0; u_podd = 1'b0; u_stop2 = 1'b0; end
            2'd1:    begin u_div = 16'd1302; u_pen = 1'b1; u_podd = 1'b0; u_stop2 = 1'b0; end
            2'd2:    begin u_div = 16'd54;   u_pen = 1'b1; u_podd = 1'b1; u_stop2 = 1'b1; end
            default: begin u_div = 16'd217;  u_pen = 1'b0; u_podd = 1'b0; u_stop2 = 1'b0; end
        endcase
    end

    // ---- UART: two engines -------------------------------------------------------------------
    (* mark_debug = "true" *) wire uart_out;
    (* mark_debug = "true" *) wire uart_in = ext ? ja_rx : uart_out;
    wire       u_ready, u_txr, u_rxv, u_perr, u_ferr;
    wire [7:0] u_rxd;
    reg        u_send;

    uart_port u_uart (
        .clk(clk), .rst(rst),
        .cfg_clkdiv(u_div), .cfg_parity_en(u_pen), .cfg_parity_odd(u_podd),
        .cfg_stop2(u_stop2), .cfg_apply(apply), .ready(u_ready),
        .tx_data(sw), .tx_valid(u_send), .tx_ready(u_txr), .tx_idle(),
        .rx_data(u_rxd), .rx_valid(u_rxv), .rx_perr(u_perr), .rx_ferr(u_ferr),
        .rx_break(), .rx_ready(1'b1),
        .err_clr(1'b0), .rx_overrun(), .tx_overflow(),
        .uart_txd(uart_out), .uart_rxd(uart_in), .dbg_pc_tx(), .dbg_pc_rx());
    assign ja_tx = uart_out;

    // ---- SPI: one engine, full-duplex program -------------------------------------------------
    (* mark_debug = "true" *) wire spi_cs, spi_sck, spi_mosi;
    (* mark_debug = "true" *) wire spi_miso = ext ? jb_miso : spi_mosi;
    wire       s_ready, s_txr, s_rxv;
    wire [7:0] s_rxd;
    reg        s_send;

    spi_port u_spi (
        .clk(clk), .rst(rst),
        .cfg_clkdiv(16'd10), .cfg_mode(fmt), .cfg_xfer(1'b1), .cfg_apply(apply), .ready(s_ready),
        .tx_data(sw), .tx_dc(1'b0), .tx_valid(s_send), .tx_ready(s_txr), .tx_idle(),
        .rx_data(s_rxd), .rx_valid(s_rxv), .err_clr(1'b0), .rx_overrun(),
        .spi_cs(spi_cs), .spi_sck(spi_sck), .spi_mosi(spi_mosi), .spi_dc(), .spi_miso(spi_miso),
        .dbg_pc());
    assign jb_cs = spi_cs;  assign jb_sck = spi_sck;  assign jb_mosi = spi_mosi;

    // ---- test control ------------------------------------------------------------------------
    (* mark_debug = "true" *) reg [7:0] got;
    reg [7:0]  sent;
    reg        busy, was_spi, pass, fail, err_seen;
    reg [31:0] timer;

    always @(posedge clk) begin
        u_send <= 1'b0;  s_send <= 1'b0;
        if (rst || apply) begin
            busy <= 1'b0;  pass <= 1'b0;  fail <= 1'b0;  timer <= 32'd0;
            if (rst) begin got <= 8'd0; sent <= 8'd0; was_spi <= 1'b0; err_seen <= 1'b0; end
        end else if (!busy) begin
            if (p_c && u_txr) begin
                u_send <= 1'b1;  sent <= sw;  was_spi <= 1'b0;
                busy <= 1'b1;  pass <= 1'b0;  fail <= 1'b0;  timer <= 32'd0;
            end else if (p_u && s_txr) begin
                s_send <= 1'b1;  sent <= sw;  was_spi <= 1'b1;
                busy <= 1'b1;  pass <= 1'b0;  fail <= 1'b0;  timer <= 32'd0;
            end
        end else begin
            timer <= timer + 32'd1;
            if (!was_spi && u_rxv) begin
                got <= u_rxd;  busy <= 1'b0;
                pass <= (u_rxd == sent) && !u_perr && !u_ferr;
                fail <= !((u_rxd == sent) && !u_perr && !u_ferr);
                if (u_perr || u_ferr) err_seen <= 1'b1;
            end else if (was_spi && s_rxv) begin
                got <= s_rxd;  busy <= 1'b0;
                pass <= (s_rxd == sent);  fail <= (s_rxd != sent);
            end else if (timer == TIMEOUT_CLKS) begin       // no answer in time
                busy <= 1'b0;  fail <= 1'b1;  got <= 8'd0;
            end
        end
    end

    wire [7:0] status = {u_ready & s_ready, err_seen, fmt, ext, was_spi, fail, pass};
    assign led = view ? status : got;
endmodule
