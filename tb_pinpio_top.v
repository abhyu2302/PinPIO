`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tb_pinpio_top (v7): the whole system with three devices on three headers.
//
//   pinpio_top <-> esp32_model (AT firmware, Wi-Fi, TCP)   UART
//   pinpio_top  -> oled_model  (SSD1306)                    SPI
//   pinpio_top <-> kypd_model  (Pmod KYPD 4 x 4 keypad)     keypad scan
//
//   The test moves the three models between JA, JB and JC exactly as SW6:SW5 asks:
//     rotation 0: ESP32 JA, OLED JB, KYPD JC
//     rotation 1: KYPD JA, ESP32 JB, OLED JC
//     rotation 2: OLED JA, KYPD JB, ESP32 JC
//   In every rotation: bring-up, a phone message on the OLED, and a keypad line
//   typed (with a delete) and sent to the phone over TCP (AT+CIPSEND).
//   Also: a keypad send with no TCP client, a 9-key line (two-digit AT+CIPSEND length),
//   an injected framing error, BTND restart.
//   1 "ms" is 1000 clocks here so the waits stay short.
// -----------------------------------------------------------------------------
module tb_pinpio_top;
    parameter [4:0] SW = 5'b00000;
    parameter integer ESP_BIT = 8681;      // ESP32 baud after boot: 8681 = 115200
    reg sw7 = 1'b0;

    reg clk = 0;  always #5 clk = ~clk;
    reg btnd = 0, btnr = 0, btnu = 0, btnl = 0, sw5 = 0, sw6 = 0;
    wire [7:0] led;

    // the three Pmod headers, with the board's pull-ups (see pinpio_top.xdc)
    tri1 [7:0] ja, jb, jc;
    integer trot = 0;                      // where the models are plugged in (0, 1, 2)
    wire [1:0] hU = trot;                                    // ESP32 header
    wire [1:0] hS = (trot == 0) ? 1 : (trot == 1) ? 2 : 0;   // OLED header
    wire [1:0] hK = (trot == 0) ? 2 : (trot == 1) ? 0 : 1;   // keypad header

    pinpio_top #(.CLK_PER_MS(1000), .LINK(0), .NOTE_MS(400)) dut (
        .clk(clk), .btnd(btnd), .btnr(btnr), .btnu(btnu), .btnl(btnl), .sw(SW), .sw5(sw5), .sw6(sw6), .sw7(sw7),
        .ja(ja), .jb(jb), .jc(jc), .led(led));

    function [7:0] hdr(input [1:0] h);
        hdr = (h == 2'd0) ? ja : (h == 2'd1) ? jb : jc;
    endfunction

    // Pmod ESP32 (Pmod pin -> index: 2 -> 1 RXD, 3 -> 2 TXD, 4 -> 3 CTS, 8 -> 5 EN, 9 -> 6 SELECT)
    wire [7:0] esp_hdr = (hU == 0) ? ja : (hU == 1) ? jb : jc;
    wire esp_rxd = esp_hdr[1], esp_en = esp_hdr[5], esp_select = esp_hdr[6], esp_cts = esp_hdr[3];
    wire esp_txd;
    assign ja[2] = (hU == 0) ? esp_txd : 1'bz;
    assign jb[2] = (hU == 1) ? esp_txd : 1'bz;
    assign jc[2] = (hU == 2) ? esp_txd : 1'bz;

    // Pmod OLED (1 -> 0 CS, 2 -> 1 MOSI, 4 -> 3 SCK, 7 -> 4 D/C, 8 -> 5 RES, 9 -> 6 VBAT, 10 -> 7 VDD)
    wire [7:0] oled_hdr = (hS == 0) ? ja : (hS == 1) ? jb : jc;
    wire oled_cs = oled_hdr[0], oled_mosi = oled_hdr[1], oled_sck = oled_hdr[3], oled_dc = oled_hdr[4],
         oled_res = oled_hdr[5], oled_vbat = oled_hdr[6], oled_vdd = oled_hdr[7];

    // Pmod KYPD (1..4 -> 0..3 COL4..COL1, 7..10 -> 4..7 ROW4..ROW1)
    wire [7:0] kpd_hdr = (hK == 0) ? ja : (hK == 1) ? jb : jc;
    wire [3:0] kpd_row_low;
    genvar g;
    generate for (g = 0; g < 4; g = g + 1) begin : g_rows
        assign ja[4 + g] = (hK == 0 && kpd_row_low[g]) ? 1'b0 : 1'bz;
        assign jb[4 + g] = (hK == 1 && kpd_row_low[g]) ? 1'b0 : 1'bz;
        assign jc[4 + g] = (hK == 2 && kpd_row_low[g]) ? 1'b0 : 1'bz;
    end endgenerate

    esp32_model #(.BOOT_BIT_NS(ESP_BIT)) esp (.en(esp_en), .rxd(esp_rxd), .txd(esp_txd));
    oled_model  oled (.cs(oled_cs), .sck(oled_sck), .mosi(oled_mosi), .dc(oled_dc),
                      .res(oled_res), .vbat(oled_vbat), .vdd(oled_vdd));
    kypd_model  kpd  (.col(kpd_hdr[3:0]), .row_low(kpd_row_low));

    integer errors = 0, checks = 0;
    task check(input cond, input [8*60-1:0] what);
        begin
            checks = checks + 1;
            if (!cond) begin errors = errors + 1; $display("  FAIL: %0s  (t=%0t)", what, $time); end
        end
    endtask

    // ---- what the display should show --------------------------------------------------
    reg  [7:0] f_ch;  reg [2:0] f_col;  wire [7:0] f_bits;
    font_rom ref_font (.ch(f_ch), .col(f_col), .bits(f_bits));

    integer k, bad;
    task expect_line(input integer line, input [8*21-1:0] text);
        reg [7:0] want;
        begin
            bad = 0;
            for (k = 0; k < 128; k = k + 1) begin
                if (k < 126 && (k % 6) < 5) begin
                    f_ch = text[8*(20 - k / 6) +: 8];  f_col = k % 6;  #1;  want = f_bits;
                end else want = 8'h00;
                if (oled.ram[line * 128 + k] !== want) bad = bad + 1;
            end
            checks = checks + 1;
            if (bad != 0) begin
                errors = errors + 1;
                $display("  FAIL: OLED line %0d is not \"%0s\" (%0d columns differ; key_len %0d, note %0d)",
                         line, text, bad, dut.key_len, dut.key_note);
            end else $display("  OLED line %0d: \"%0s\"", line, text);
        end
    endtask

    // line 4 (index 3) as the design should build it
    wire [8*6-1:0] baud_txt = (SW[1:0] == 2'd0) ? "115200" : (SW[1:0] == 2'd1) ? "9600  " :
                              (SW[1:0] == 2'd2) ? "57600 " : "230400";
    wire [7:0] par_ch  = !SW[2] ? "N" : (SW[3] ? "O" : "E");
    wire [7:0] stop_ch = SW[4] ? "2" : "1";
    reg [1:0] smode = 2'd0;                            // v8: SPI mode the line-4 text should show
    function [8*21-1:0] line3(input integer rot, input err);
        reg [7:0] u, sp, kk;
        begin
            u  = "A" + rot;
            sp = "A" + ((rot == 0) ? 1 : (rot == 1) ? 2 : 0);
            kk = "A" + ((rot == 0) ? 2 : (rot == 1) ? 0 : 1);
            line3 = {baud_txt, par_ch, stop_ch, err ? "!" : " ", "U@", u, " S", "0" + smode, "@", sp, " K@", kk};
        end
    endfunction

    // keypad: hold 0.6 ms, release 0.6 ms (one scan is 110 us here, the debounce needs 3)
    task key(input [7:0] c);  kpd.tap(c, 600_000, 600_000);  endtask

    // move the devices: flip SW6:SW5, check the park, move the models, press BTNR
    task rotate(input integer to);
        begin
            {sw6, sw5} = to[1:0];  #200_000;
            check(dut.parked === 1'b1, "system parked after SW6:SW5 changed");
            check(ja === 8'hFF && jb === 8'hFF && jc === 8'hFF, "all three headers released");
            check(led == 8'h00 || led == 8'hFF, "all LEDs blink together");
            $display("  parked: JA = %b, JB = %b, JC = %b. Moving the Pmods ...", ja, jb, jc);
            trot = to;  #100_000;
            btnr = 1;  #300_000;  btnr = 0;
            check(dut.parked === 1'b0 && dut.rot == to, "running with the new rotation");
        end
    endtask

    // one full round in the current rotation
    task round(input integer rot, input [8*21-1:0] msg, input [8*21-1:0] msg_line,
               input [8*4-1:0] keys_typed, input [8*3-1:0] keys_sent);
        integer sends;
        begin
            wait (led[0] === 1'b1);
            $display("[%0t]  link ready: ESP32 on J%c, OLED on J%c, keypad on J%c", $time,
                     "A" + hU, "A" + hS, "A" + hK);
            check(esp_select === 1'b0 && esp_cts === 1'b0 && esp_en === 1'b1, "ESP32 SELECT low, CTS low, EN high");
            wait (led[1] === 1'b1);
            #2_500_000;
            check(oled.order_errors == 0 && oled.display_on, "OLED power-up order");
            expect_line(0, "PinPIO WiFi:8080 rdy ");
            expect_line(3, line3(rot, 0));

            // keypad line with no TCP client yet: kept, note shown
            key(keys_typed[31:24]);  key("F");
            #2_500_000;
            expect_line(3, "Key: no TCP client   ");
            check(dut.key_len == 1, "line kept when nobody can receive it");

            // phone connects and sends a message
            esp.phone_connect;
            esp.phone_send(msg);
            #2_500_000;
            expect_line(0, "PinPIO TCP connected ");
            expect_line(1, msg_line);

            // finish the keypad line: second key, a wrong key, E (delete), third key, then F
            key(keys_typed[23:16]);  key(keys_typed[15:8]);  key("E");  key(keys_typed[7:0]);
            #2_500_000;
            expect_line(3, {"Key>", keys_sent, "_", {13{" "}}});
            sends = esp.n_tcp_sends;
            key("F");
            wait (esp.n_tcp_sends == sends + 1);
            check(esp.tcp_rx[8*5-1:0] == {keys_sent, 8'h0D, 8'h0A} && esp.tcp_rx[8*6-1:8*5] == 8'd0,
                  "phone received exactly the keypad line + CR LF");
            wait (dut.key_note == 2'd1);                  // after "SEND OK" from the ESP32
            #2_500_000;
            expect_line(3, "Key line sent to TCP ");
            check(dut.key_len == 0, "line cleared after SEND OK");
            wait (dut.key_note == 2'd0);                  // the note stays NOTE_MS (4 ms here)
            #2_500_000;
            expect_line(3, line3(rot, 0));
        end
    endtask

    integer nsend;

    // v8: press BTNU (0) or BTNL (1) long enough for the debouncer
    task press_mode(input integer which);
        begin
            if (which == 0) btnu = 1; else btnl = 1;
            #300_000;  btnu = 0;  btnl = 0;  #100_000;
        end
    endtask
    // v8: SCK level while the OLED is not selected (CS high) = CPOL
    task check_idle(input expected, input [8*40-1:0] what);
        begin
            @(posedge oled_cs);  #100;
            check(oled_sck === expected && oled_cs === 1'b1, what);
        end
    endtask
    initial begin
        $dumpfile("tb_pinpio_top.vcd");
        $dumpvars(1, tb_pinpio_top);
        $display("\nSwitches = %b : %0s baud, 8%s%s", SW, baud_txt, par_ch, stop_ch);

        // ------------------------------------------------------------ rotation 0
        $display("\n[%0t] 1. rotation 0 (SW6:SW5 = 00)", $time);
        round(0, "hello", "hello                ", "12A7", "127");
        check(esp.ignored == 1, "the lost first command was sent again");
        check(esp.saw_cwmode && esp.saw_cwsap && esp.saw_cipmux && esp.saw_server, "all four Wi-Fi commands accepted");
        check(esp.rx_errors == 0, "ESP32 saw no parity / framing error");
        check(led[6:4] == 3'b000, "no error LEDs");
        oled.show;

        // ------------------------------------------------------------ framing error + restart
        $display("\n[%0t] 2. ESP32 sends a frame with a low stop bit", $time);
        esp.send_bad_stop(8'h55);
        #2_500_000;
        check(led[5] === 1'b1, "LD5 on: framing error caught");
        expect_line(3, line3(0, 1));
        $display("\n[%0t] 3. BTND pressed: restart", $time);
        btnd = 1;  #150_000;
        check(led[0] === 1'b0 && esp_en === 1'b0, "link down, ESP32 held in reset");
        btnd = 0;
        wait (led[0] === 1'b1);

        // ------------------------------------------------------------ rotation 1
        $display("\n[%0t] 4. SW6:SW5 = 01: keypad to JA, ESP32 to JB, OLED to JC", $time);
        rotate(1);
        round(1, "JB=UART JC=SPI", "JB=UART JC=SPI       ", "B8C9", "B89");
        oled.show;

        // ------------------------------------------------------------ rotation 2
        $display("\n[%0t] 5. SW6:SW5 = 10: OLED to JA, keypad to JB, ESP32 to JC", $time);
        rotate(2);
        round(2, "JC=UART JA=SPI", "JC=UART JA=SPI       ", "0D5A", "0DA");
        oled.show;
        $display("\n[%0t] 5b. a 9-key line (11 bytes with CR LF: two-digit AT+CIPSEND length)", $time);
        nsend = esp.n_tcp_sends;
        key("1"); key("2"); key("3"); key("4"); key("5"); key("6"); key("7"); key("8"); key("9");
        #2_500_000;
        expect_line(3, "Key>123456789_       ");
        key("F");
        wait (esp.n_tcp_sends == nsend + 1);
        check(esp.cips_n == 11, "AT+CIPSEND length 11");
        check(esp.tcp_rx[8*11-1:0] == {"123456789", 8'h0D, 8'h0A} && esp.tcp_rx[8*12-1:8*11] == 8'd0,
              "phone received the 9-key line + CR LF");
        wait (dut.key_note == 2'd1);                      // "SEND OK" has arrived
        check(dut.key_len == 0, "9-key line cleared");
        wait (dut.key_note == 2'd0);

        // ------------------------------------------------------------ SPI modes (v8.1)
        $display("\n[%0t] 6. SPI mode of the OLED port (on JA) changed live: BTNU / BTNL", $time);
        press_mode(0);
        check(dut.spi_mode == 2'd1 && led[1:0] == 2'b01 && led[6:2] == 5'd0, "BTNU: mode 1, LD1 = CPOL 0, LD0 = CPHA 1");
        wait (dut.oled_on === 1'b1);
        check_idle(1'b0, "mode 1: SCK idles low (CPOL 0)");
        press_mode(0);
        check(dut.spi_mode == 2'd2 && led[1:0] == 2'b10, "BTNU: mode 2, LD1 = CPOL 1");
        wait (dut.oled_on === 1'b1);
        check_idle(1'b1, "mode 2: SCK idles high (CPOL 1)");
        press_mode(0);
        check(dut.spi_mode == 2'd3 && led[1:0] == 2'b11, "BTNU: mode 3");
        wait (dut.oled_on === 1'b1);
        check_idle(1'b1, "mode 3: SCK idles high (CPOL 1)");
        #2_500_000;
        check(oled.display_on, "mode 3: OLED restarted and on");
        expect_line(3, "SPI m3 CPOL=1 CPHA=1 ");
        expect_line(1, "JC=UART JA=SPI       ");
        oled.show;
        wait (dut.spi_note === 1'b0);  #2_500_000;
        smode = 2'd3;
        expect_line(3, line3(2, 0));
        press_mode(1);
        check(dut.spi_mode == 2'd0, "BTNL: back to mode 0");
        wait (dut.oled_on === 1'b1);
        check_idle(1'b0, "mode 0: SCK idles low (CPOL 0)");
        #2_500_000;
        expect_line(3, "SPI m0 CPOL=0 CPHA=0 ");

        if (errors == 0) $display("\n*** tb_pinpio_top PASS: %0d checks, 0 errors ***\n", checks);
        else             $display("\n*** tb_pinpio_top FAIL: %0d errors in %0d checks ***\n", errors, checks);
        $finish;
    end

    initial begin #3_000_000_000; $display("TIMEOUT (LEDs = %b)", led); $finish; end
endmodule
