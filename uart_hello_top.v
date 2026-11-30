`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// uart_hello_top: the smallest hardware test. No Pmod needed.
//   uart_port (two PinPIO engines) sends "PinPIO alive\r\n" every 0.5 s on
//   Pmod JA pin 1 at 115200 8N1 (114,679 actual). Connect the RX pin of a
//   USB-UART adapter to JA1 (and GND to GND) and open a terminal to see it.
//   Without an adapter the LEDs still show that the engines run.
//
//   LD0 = toggles with each message   LD1 = engines loaded and running
//   LD2 = TX line (flickers)          LD3 = transmitter idle
// -----------------------------------------------------------------------------
module uart_hello_top #(
    parameter MSG_PERIOD = 50_000_000    // clocks between messages (0.5 s)
)(
    input  wire       clk,               // 100 MHz, pin Y9
    output wire       uart_tx,           // JA1
    output wire [3:0] led
);
    reg [4:0] por = 5'd0;                // power-on reset: 16 clocks
    wire rst = ~por[4];
    always @(posedge clk) if (!por[4]) por <= por + 5'd1;

    localparam [8*14-1:0] MSG = {"PinPIO alive", 8'h0D, 8'h0A};

    wire        ready, tx_ready, tx_idle;
    reg  [7:0]  tx_data;
    reg         tx_valid, msg_toggle;
    reg  [3:0]  idx;                     // 0..13 = character being sent, 14 = waiting
    reg  [31:0] timer;

    always @(posedge clk) begin
        tx_valid <= 1'b0;
        if (rst) begin
            idx <= 4'd14;  timer <= 32'd0;  msg_toggle <= 1'b0;  tx_data <= 8'd0;
        end else if (idx == 4'd14) begin
            if (timer == MSG_PERIOD - 1) begin timer <= 32'd0; idx <= 4'd0; end
            else timer <= timer + 32'd1;
        end else if (tx_ready && !tx_valid) begin
            tx_valid <= 1'b1;
            tx_data  <= MSG[8*(13 - idx) +: 8];
            idx      <= idx + 4'd1;
            if (idx == 4'd13) msg_toggle <= ~msg_toggle;
        end
    end

    uart_port u_uart (
        .clk(clk), .rst(rst),
        .cfg_clkdiv(16'd109), .cfg_parity_en(1'b0), .cfg_parity_odd(1'b0),
        .cfg_stop2(1'b0), .cfg_apply(1'b0), .ready(ready),
        .tx_data(tx_data), .tx_valid(tx_valid), .tx_ready(tx_ready), .tx_idle(tx_idle),
        .rx_data(), .rx_valid(), .rx_perr(), .rx_ferr(), .rx_break(), .rx_ready(1'b1),
        .err_clr(1'b0), .rx_overrun(), .tx_overflow(),
        .uart_txd(uart_tx), .uart_rxd(1'b1), .dbg_pc_tx(), .dbg_pc_rx());

    assign led = {tx_idle, uart_tx, ready, msg_toggle};
endmodule
