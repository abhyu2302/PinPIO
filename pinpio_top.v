`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// pinpio_top (v8.1): v7.1 + the SPI MODE OF THE OLED PORT CHOSEN AT RUN TIME.
//
//   v8.1 adds (on top of v7.1): the four SPI modes, live.
//     BTNU  next SPI mode for the OLED port: 0 -> 1 -> 2 -> 3 -> 0
//     BTNL  back to SPI mode 0
//   mode = {CPOL, CPHA}. CPOL = SCK level while idle, CPHA = which SCK edge the data
//   is read on. Only four words of the SPI program change (the side-set bits that
//   drive SCK); the engine is re-programmed live and the OLED is restarted.
//   The SSD1306 reads MOSI on the RISING edge of SCK, so modes 0 and 3 work and
//   modes 1 and 2 put the MOSI change on the very edge the OLED reads on (its data
//   is then not reliable: expect a blank or corrupted screen).
//   Shown on: OLED line 4 "S0@B" (and "SPI m3 CPOL=1 CPHA=1" for 3 s after a change);
//   for the same 3 s the LEDs show LD1 = CPOL, LD0 = CPHA, LD7 = the live SCK line.
//
// v7.1 description:
//   v7 adds a third device, the Pmod KYPD (4 x 4 keypad), and makes JA, JB and JC
//   all general-purpose PinPIO ports. Each header is a pmod_port: two engines whose
//   program and pin mapping are chosen at run time (UART, SPI or keypad scan).
//   Switches SW6:SW5 rotate the three devices over the three headers:
//
//     SW6 SW5   JA              JB              JC
//      0   0    UART  (ESP32)   SPI   (OLED)    KEYPAD (KYPD)
//      0   1    KEYPAD (KYPD)   UART  (ESP32)   SPI    (OLED)
//      1   0    SPI   (OLED)    KEYPAD (KYPD)   UART   (ESP32)
//      1   1    same as 0 0
//
//   Changing SW6:SW5 while running (as SW6 in v6):
//     1. the system stops and ALL THREE headers are released (high-impedance);
//        all 8 LEDs blink
//     2. move the Pmods to their new headers (table above)
//     3. press BTNR: the engines are re-programmed for their new protocols and the
//        system starts again (ESP32 bring-up, OLED power-up, keypad scanning)
//   Same bitstream, no re-synthesis: only the programs in the engines change.
//
//   Data paths:
//   phone --Wi-Fi--> ESP32 --UART--> [UART port] --> esp_link --> text_gen
//        --> oled_ctrl --> [SPI port] --SPI--> OLED
//   keypad --scan--> [KEYPAD port] --> kypd_ctrl --> esp_link --UART--> ESP32
//        --TCP--> phone   (keys collect on OLED line 4; F sends, E deletes)
//
//   SW1:SW0  UART baud rate  00 = 115200, 01 = 9600, 10 = 57600, 11 = 230400
//   SW2      1 = parity bit on        SW3  1 = odd parity (0 = even)
//   SW4      1 = two stop bits        SW6:SW5  header rotation (see above)
//   SW7      OLED raw view: lines 2-3 show the last characters the ESP32 sent
//   BTND     restart: read the switches again and bring the ESP32 up again
//   BTNR     after a SW6:SW5 change: start with the new header rotation
//
//   LD0 link ready           LD1 OLED running        LD2 toggles per message
//   LD3 toggles per byte     LD4 parity error        LD5 framing error
//   LD6 FIFO overrun         LD7 toggles per key press
//   all LEDs blinking = waiting for the Pmods to be moved (press BTNR)
//
//   JC_SWAP: the ZedBoard documents disagree on the order of the JC pins inside
//   each pair. v7.1's pinpio_top.xdc uses the order checked on our board (pin 1 =
//   JC1_P = AB7), so JC_SWAP stays 0. If a keypad on JC shows '5' when '1' is
//   pressed on another board, set JC_SWAP = 1 and rebuild.
//
//   v7.1 timing fixes (v7 failed timing at 100 MHz): registered instruction fetch and
//   registered tick compare in pio_engine, registered character in text_gen.
// -----------------------------------------------------------------------------
module pinpio_top #(
    parameter CLK_PER_MS = 100_000,    // 100 MHz clock; reduce in simulation only
    parameter LINK       = 0,          // 0 = Wi-Fi, 1 = BLE
    parameter JC_SWAP    = 0,          // 1 = swap the two pins of each JC pair (see above)
    parameter NOTE_MS    = 3000        // keypad note on the OLED ("sent" / "no TCP client")
)(
    input  wire       clk,             // 100 MHz, pin Y9
    input  wire       btnd,
    input  wire       btnr,
    input  wire       btnu,            // v8: next SPI mode
    input  wire       btnl,            // v8: SPI mode 0
    input  wire [4:0] sw,
    input  wire       sw5,             // header rotation, low bit
    input  wire       sw6,             // header rotation, high bit
    input  wire       sw7,             // raw view

    // Pmod headers. Index = Pmod pin: [0]=1 [1]=2 [2]=3 [3]=4 [4]=7 [5]=8 [6]=9 [7]=10
    inout  wire [7:0] ja,
    inout  wire [7:0] jb,
    inout  wire [7:0] jc,

    output wire [7:0] led
);
    // ---- buttons ----------------------------------------------------------------------------
    wire restart_press, go_press;
    debounce #(.STABLE(10 * CLK_PER_MS)) u_btnd (.clk(clk), .btn(btnd), .level(), .press(restart_press));
    debounce #(.STABLE(10 * CLK_PER_MS)) u_btnr (.clk(clk), .btn(btnr), .level(), .press(go_press));
    wire next_mode_press, mode0_press;
    debounce #(.STABLE(10 * CLK_PER_MS)) u_btnu (.clk(clk), .btn(btnu), .level(), .press(next_mode_press));
    debounce #(.STABLE(10 * CLK_PER_MS)) u_btnl (.clk(clk), .btn(btnl), .level(), .press(mode0_press));

    // ---- header rotation (SW6:SW5) and reset --------------------------------------------------
    reg [1:0] rsw_m = 2'd0, rsw_s = 2'd0;
    always @(posedge clk) begin rsw_m <= {sw6, sw5}; rsw_s <= rsw_m; end
    wire [1:0] rot_req = (rsw_s == 2'd3) ? 2'd0 : rsw_s;

    reg [4:0] por = 5'd0;              // reset for 16 clocks at power-up, on BTND and on BTNR
    reg [1:0] rot = 2'd0;              // rotation in use (0, 1, 2)
    reg       parked = 1'b0;           // waiting for the Pmods to be moved
    reg [1:0] boot = 2'd0;             // power-up: wait until the synchroniser holds the switches
    wire      rst = ~por[4] | parked;

    always @(posedge clk) begin
        if (boot != 2'd3) begin                        // power-up: take the switches as they are
            boot <= boot + 2'd1;  rot <= rot_req;
        end else if (!parked && por[4] && rot_req != rot) begin
            parked <= 1'b1;                            // switches moved: stop, release all headers
        end else if (parked && go_press) begin
            parked <= 1'b0;  rot <= rot_req;  por <= 5'd0;      // BTNR: restart, new rotation
        end else if (restart_press && !parked) begin
            por <= 5'd0;
        end else if (!por[4]) por <= por + 5'd1;
    end

    // ---- v8: SPI mode of the OLED port (BTNU / BTNL) -----------------------------------------
    reg  [1:0]  spi_mode = 2'd0;       // {CPOL, CPHA}; kept across BTND / BTNR restarts
    reg         spi_apply = 1'b0;      // pulse to the SPI port: reload the program
    reg  [5:0]  oled_hold = 6'd0;      // keeps oled_ctrl in reset while the engine reloads
    reg         spi_note = 1'b0;       // 3 s: show the mode on line 4 and on the LEDs
    reg  [31:0] note_timer = 32'd0;
    always @(posedge clk) begin
        spi_apply <= 1'b0;
        if (oled_hold != 6'd0) oled_hold <= oled_hold - 6'd1;
        if (spi_note) begin
            if (note_timer == 3000 * CLK_PER_MS - 1) spi_note <= 1'b0;
            else note_timer <= note_timer + 32'd1;
        end
        if (!rst && (next_mode_press || mode0_press)) begin
            spi_mode   <= mode0_press ? 2'd0 : spi_mode + 2'd1;
            spi_apply  <= 1'b1;
            oled_hold  <= 6'd63;
            spi_note   <= 1'b1;
            note_timer <= 32'd0;
        end
    end
    wire oled_rst = rst | (oled_hold != 6'd0);

    // which header runs which device (0 = JA, 1 = JB, 2 = JC)
    wire [1:0] h_uart = rot;
    wire [1:0] h_spi  = (rot == 2'd0) ? 2'd1 : (rot == 2'd1) ? 2'd2 : 2'd0;
    wire [1:0] h_key  = (rot == 2'd0) ? 2'd2 : (rot == 2'd1) ? 2'd0 : 2'd1;
    // and the protocol of each header (0 UART, 1 SPI, 2 keypad)
    wire [1:0] m_a = (h_uart == 2'd0) ? 2'd0 : (h_spi == 2'd0) ? 2'd1 : 2'd2;
    wire [1:0] m_b = (h_uart == 2'd1) ? 2'd0 : (h_spi == 2'd1) ? 2'd1 : 2'd2;
    wire [1:0] m_c = (h_uart == 2'd2) ? 2'd0 : (h_spi == 2'd2) ? 2'd1 : 2'd2;

    // ---- the three headers: each one is a run-time switchable PinPIO port --------------------
    wire [15:0] u_clkdiv;
    wire        u_par_en, u_par_odd, u_stop2, u_apply;
    wire [7:0]  utx_data;
    wire        utx_valid, esp_en;
    wire [7:0]  s_data;
    wire        s_dc, s_valid, oled_res, oled_vbat, oled_vdd;

    wire [2:0]  p_ready, p_txr, p_txi, p_rxv, p_perr, p_ferr, p_ovr, p_tov, p_sr, p_si, p_kv;
    wire [7:0]  p_rxd [0:2];
    wire [15:0] p_ks  [0:2];
    wire [7:0]  p_out [0:2];
    wire [7:0]  p_oe  [0:2];
    wire [7:0]  p_in  [0:2];
    wire [1:0]  p_mode [0:2];
    assign p_mode[0] = m_a;  assign p_mode[1] = m_b;  assign p_mode[2] = m_c;

    // JC pins, optionally with the two pins of each pair swapped (JC_SWAP)
    localparam integer JS = (JC_SWAP != 0) ? 1 : 0;
    assign p_in[0] = ja;
    assign p_in[1] = jb;
    assign p_in[2] = JS ? {jc[6], jc[7], jc[4], jc[5], jc[2], jc[3], jc[0], jc[1]} : jc;

    genvar g, h;
    generate for (h = 0; h < 3; h = h + 1) begin : g_port
        pmod_port #(.KPD_DIV(CLK_PER_MS / 4)) u_port (
            .clk(clk), .rst(rst), .mode(p_mode[h]), .ready(p_ready[h]), .mode_q(),
            .u_clkdiv(u_clkdiv), .u_par_en(u_par_en), .u_par_odd(u_par_odd), .u_stop2(u_stop2),
            .u_apply(u_apply && h_uart == h),
            .u_tx_data(utx_data), .u_tx_valid(utx_valid && h_uart == h),
            .u_tx_ready(p_txr[h]), .u_tx_idle(p_txi[h]),
            .u_rx_data(p_rxd[h]), .u_rx_valid(p_rxv[h]), .u_rx_perr(p_perr[h]), .u_rx_ferr(p_ferr[h]),
            .u_rx_overrun(p_ovr[h]), .u_tx_overflow(p_tov[h]), .esp_en(esp_en),
            .s_data(s_data), .s_dc(s_dc), .s_valid(s_valid && h_spi == h),
            .s_ready(p_sr[h]), .s_idle(p_si[h]),
            .oled_res(oled_res), .oled_vbat(oled_vbat), .oled_vdd(oled_vdd),
            .s_mode(spi_mode), .s_apply(spi_apply && h_spi == h),
            .k_scan(p_ks[h]), .k_valid(p_kv[h]),
            .hdr_out(p_out[h]), .hdr_oe(p_oe[h]), .hdr_in(p_in[h]));
    end endgenerate

    // header pins: released (high-impedance) while parked or not driven by the port
    generate for (g = 0; g < 8; g = g + 1) begin : g_hdr
        assign ja[g] = (p_oe[0][g]      && !parked) ? p_out[0][g]      : 1'bz;
        assign jb[g] = (p_oe[1][g]      && !parked) ? p_out[1][g]      : 1'bz;
        assign jc[g] = (p_oe[2][g ^ JS] && !parked) ? p_out[2][g ^ JS] : 1'bz;
    end endgenerate

    // the controllers talk to whichever header currently runs their protocol
    wire       u_ready      = p_ready[h_uart];
    wire       utx_ready    = p_txr[h_uart];
    wire       utx_idle     = p_txi[h_uart];
    wire [7:0] urx_data     = p_rxd[h_uart];
    wire       urx_valid    = p_rxv[h_uart];
    wire       urx_perr     = p_perr[h_uart];
    wire       urx_ferr     = p_ferr[h_uart];
    wire       urx_overrun  = p_ovr[h_uart];
    wire       utx_overflow = p_tov[h_uart];
    wire       s_ready      = p_sr[h_spi];
    wire       s_idle       = p_si[h_spi];
    wire [15:0] k_scan      = p_ks[h_key];
    wire       k_valid      = p_kv[h_key];

    // ---- keypad: snapshots -> line of text ----------------------------------------------------
    wire [127:0] key_line;
    wire [4:0]   key_len;
    wire [1:0]   key_note;
    wire         key_send, key_toggle, send_busy, send_done, send_ok;
    wire         link_up;

    kypd_ctrl #(.CLK_PER_MS(CLK_PER_MS), .NOTE_MS(NOTE_MS)) u_kypd (
        .clk(clk), .rst(rst), .scan(k_scan), .scan_valid(k_valid),
        .link_up(link_up), .key_send(key_send), .send_busy(send_busy),
        .send_done(send_done), .send_ok(send_ok),
        .key_line(key_line), .key_len(key_len), .key_note(key_note),
        .last_key(), .key_toggle(key_toggle));

    // ---- ESP32 bring-up, message parser and keypad sender ------------------------------------
    wire [2:0] phase;
    wire [1:0] cfg_baud, cur_baud;
    wire [3:0] cmd_no, tries;
    wire       wifi_join, tcp_conn;
    wire       cfg_par_en, cfg_par_odd, cfg_stop2;
    wire       msg_clear, msg_valid, msg_done;
    wire [7:0] msg_char;

    esp_link #(.CLK_PER_MS(CLK_PER_MS), .LINK(LINK)) u_link (
        .clk(clk), .rst(rst),
        .sw_baud(sw[1:0]), .sw_par_en(sw[2]), .sw_par_odd(sw[3]), .sw_stop2(sw[4]),
        .cfg_baud(cfg_baud), .cfg_par_en(cfg_par_en), .cfg_par_odd(cfg_par_odd), .cfg_stop2(cfg_stop2),
        .u_clkdiv(u_clkdiv), .u_par_en(u_par_en), .u_par_odd(u_par_odd), .u_stop2(u_stop2),
        .u_apply(u_apply), .u_ready(u_ready),
        .tx_data(utx_data), .tx_valid(utx_valid), .tx_ready(utx_ready), .tx_idle(utx_idle),
        .rx_data(urx_data), .rx_valid(urx_valid), .rx_err(urx_perr | urx_ferr),
        .esp_en(esp_en), .phase(phase), .cur_baud(cur_baud), .cmd_no(cmd_no), .tries(tries),
        .wifi_join(wifi_join), .tcp_conn(tcp_conn),
        .msg_clear(msg_clear), .msg_char(msg_char), .msg_valid(msg_valid), .msg_done(msg_done),
        .key_send(key_send), .key_line(key_line), .key_len(key_len),
        .send_busy(send_busy), .send_done(send_done), .send_ok(send_ok));

    assign link_up = (phase == 3'd5);

    // ---- status: sticky error flags and activity ---------------------------------------------
    reg perr_seen, ferr_seen, msg_toggle, byte_toggle;
    always @(posedge clk) begin
        if (rst) begin
            perr_seen <= 1'b0;  ferr_seen <= 1'b0;  msg_toggle <= 1'b0;  byte_toggle <= 1'b0;
        end else begin
            if (urx_valid) byte_toggle <= ~byte_toggle;
            if (msg_done)  msg_toggle  <= ~msg_toggle;
            if (urx_valid && link_up) begin           // garbage during boot is not counted
                if (urx_perr) perr_seen <= 1'b1;
                if (urx_ferr) ferr_seen <= 1'b1;
            end
        end
    end
    wire fifo_err = urx_overrun | utx_overflow;
    wire err_any  = perr_seen | ferr_seen | fifo_err;

    // ---- display ------------------------------------------------------------------------------
    reg sw7_m = 1'b0, sw7_s = 1'b0;                     // SW7 synchronised
    always @(posedge clk) begin sw7_m <= sw7; sw7_s <= sw7_m; end

    wire [1:0] txt_line;  wire [4:0] txt_col;  wire [7:0] txt_char;
    text_gen #(.LINK(LINK)) u_text (
        .clk(clk), .rst(rst),
        .msg_clear(msg_clear), .msg_char(msg_char), .msg_valid(msg_valid),
        .phase(phase), .baud_sel(cur_baud), .par_en(u_par_en), .par_odd(u_par_odd),
        .stop2(u_stop2), .err_any(err_any),
        .hdr_uart(h_uart), .hdr_spi(h_spi), .hdr_key(h_key),
        .key_line(key_line), .key_len(key_len), .key_note(key_note),
        .spi_mode(spi_mode), .spi_note(spi_note),
        .cmd_no(cmd_no), .tries(tries), .wifi_join(wifi_join), .tcp_conn(tcp_conn),
        .raw_mode(sw7_s), .raw_char(urx_data), .raw_valid(urx_valid),
        .line(txt_line), .col(txt_col), .ch(txt_char));

    wire oled_on;
    oled_ctrl #(.CLK_PER_MS(CLK_PER_MS)) u_oled (
        .clk(clk), .rst(oled_rst),
        .tx_data(s_data), .tx_dc(s_dc), .tx_valid(s_valid), .tx_ready(s_ready), .tx_idle(s_idle),
        .txt_line(txt_line), .txt_col(txt_col), .txt_char(txt_char),
        .oled_res(oled_res), .oled_vbat(oled_vbat), .oled_vdd(oled_vdd), .init_done(oled_on));

    // blinking LEDs while waiting for the Pmods to be moved
    reg [25:0] blink_cnt = 26'd0;
    always @(posedge clk) blink_cnt <= blink_cnt + 26'd1;
    wire blink = blink_cnt[25];                      // about 1.5 Hz on the board

    // v8: the live SCK line of the OLED port (Pmod pin 4 of the SPI header)
    wire [7:0] spi_hdr_in = p_in[h_spi];
    wire       sck_line   = spi_hdr_in[3];

    assign led = parked   ? {8{blink}} :
                 spi_note ? {sck_line, 5'b00000, spi_mode} :
                            {key_toggle, fifo_err, ferr_seen, perr_seen, byte_toggle, msg_toggle, oled_on, link_up};
endmodule
