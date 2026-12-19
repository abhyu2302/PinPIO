`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// oled_test_top: the SPI half of PinPIO on its own. Only the Pmod OLED is needed.
//
//   Plug the Pmod OLED into JB. The text below is drawn on it through the PinPIO
//   SPI engine:  screen text -> font_rom -> oled_ctrl -> spi_port (engine) -> JB pins.
//
//   TO SHOW YOUR OWN TEXT: edit SCREEN_A / SCREEN_B below (4 lines x 21 characters,
//   pad each line with spaces to exactly 21), then build the bitstream again.
//
//   SW0       0 = show SCREEN_A, 1 = show SCREEN_B (switch while it runs)
//   SW1       SPI clock: 0 = 5 MHz, 1 = 1.25 MHz (engine re-programmed live)
//   line 4    the last 6 characters are replaced by a seconds counter "t=0000",
//             so you can see the picture is redrawn continuously
//   LD0 = OLED power-up finished    LD1 = SPI engine running
//   LD2 = SW0 setting               LD3 = blinks once per second
// -----------------------------------------------------------------------------
module oled_test_top #(
    parameter CLK_PER_MS = 100_000,
    //                     |<------ 21 ------->||<------ 21 ------->||<------ 21 ------->||<------ 21 ------->|
    parameter [8*84-1:0] SCREEN_A = {"PinPIO OLED test     ", "Hello from PinPIO!   ", "SPI engine at work   ", "ZedBoard             "},
    parameter [8*84-1:0] SCREEN_B = {"Screen B             ", "Protocol = program   ", "Same engine, no IP   ", "SW0 to switch        "}
)(
    input  wire       clk,
    input  wire [1:0] sw,
    output wire       oled_cs, oled_mosi, oled_sck, oled_dc,
    output wire       oled_res, oled_vbat, oled_vdd,
    output wire [3:0] led
);
    reg [4:0] por = 5'd0;
    wire rst = ~por[4];
    always @(posedge clk) if (!por[4]) por <= por + 5'd1;

    // ---- switches (synchronised) -----------------------------------------------------
    reg [1:0] sw_s1, sw_s2, sw_last;
    reg       apply;
    always @(posedge clk) begin
        sw_s1 <= sw;  sw_s2 <= sw_s1;  sw_last <= sw_s2;
        apply <= !rst && (sw_s2[1] != sw_last[1]);     // SW1 moved: reload the SPI engine
    end

    // ---- seconds counter ---------------------------------------------------------------
    reg [31:0] tick;
    reg [3:0]  d0, d1, d2, d3;                        // decimal digits
    reg        blink;
    always @(posedge clk) begin
        if (rst) begin tick <= 0; d0 <= 0; d1 <= 0; d2 <= 0; d3 <= 0; blink <= 0; end
        else if (tick == 1000 * CLK_PER_MS - 1) begin
            tick <= 0;  blink <= ~blink;
            if (d0 != 9) d0 <= d0 + 1; else begin d0 <= 0;
            if (d1 != 9) d1 <= d1 + 1; else begin d1 <= 0;
            if (d2 != 9) d2 <= d2 + 1; else begin d2 <= 0;
            d3 <= (d3 == 9) ? 4'd0 : d3 + 1; end end end
        end else tick <= tick + 1;
    end

    // ---- character at (line, col) ---------------------------------------------------------
    wire [1:0] txt_line;  wire [4:0] txt_col;
    reg  [7:0] txt_char;
    wire [6:0] idx = txt_line * 7'd21 + txt_col;         // 0..83
    wire [6:0] pos = (idx <= 7'd83) ? (7'd83 - idx) : 7'd0;
    always @(*) begin
        if (txt_col > 5'd20) txt_char = " ";
        else if (txt_line == 2'd3 && txt_col >= 5'd15) begin
            case (txt_col)
                5'd15:   txt_char = "t";
                5'd16:   txt_char = "=";
                5'd17:   txt_char = "0" + d3;
                5'd18:   txt_char = "0" + d2;
                5'd19:   txt_char = "0" + d1;
                default: txt_char = "0" + d0;
            endcase
        end else txt_char = sw_s2[0] ? SCREEN_B[8*pos +: 8] : SCREEN_A[8*pos +: 8];
    end

    // ---- OLED driver + PinPIO SPI engine ---------------------------------------------------
    wire [7:0] s_data;  wire s_dc, s_valid, s_ready, s_idle, spi_run, init_done;
    oled_ctrl #(.CLK_PER_MS(CLK_PER_MS)) u_oled (
        .clk(clk), .rst(rst),
        .tx_data(s_data), .tx_dc(s_dc), .tx_valid(s_valid), .tx_ready(s_ready), .tx_idle(s_idle),
        .txt_line(txt_line), .txt_col(txt_col), .txt_char(txt_char),
        .oled_res(oled_res), .oled_vbat(oled_vbat), .oled_vdd(oled_vdd), .init_done(init_done));

    spi_port u_spi (
        .clk(clk), .rst(rst),
        .cfg_clkdiv(sw_s2[1] ? 16'd20 : 16'd5), .cfg_mode(2'd0), .cfg_xfer(1'b0),
        .cfg_apply(apply), .ready(spi_run),
        .tx_data(s_data), .tx_dc(s_dc), .tx_valid(s_valid), .tx_ready(s_ready), .tx_idle(s_idle),
        .rx_data(), .rx_valid(), .err_clr(1'b0), .rx_overrun(),
        .spi_cs(oled_cs), .spi_sck(oled_sck), .spi_mosi(oled_mosi), .spi_dc(oled_dc),
        .spi_miso(1'b0), .dbg_pc());

    assign led = {blink, sw_s2[0], spi_run, init_done};
endmodule
