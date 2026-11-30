`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// text_gen: decides which character is shown at every position of the OLED.
//
//   The display is treated as 4 lines of 21 characters (6 pixels per character).
//     line 0   "PinPIO " + what the ESP32 link is doing right now
//     line 1-2 the last message received from the phone (up to 42 characters).
//              Until the first message arrives: how to connect.
//     line 3   UART settings and which header runs which device, e.g.
//              "115200N1 U@A S0@B K@C"   (U = UART/ESP32, S0 = SPI/OLED in SPI mode 0,
//              K = keypad; a '!' after N1 = an error was seen)
//              v8.1: for 3 s after the SPI mode changes: "SPI m3 CPOL=1 CPHA=1".
//              v7: while a keypad line is being typed: "Key>12AB_", and for 3 s
//              after F: "Key line sent to TCP" or "Key: no TCP client" (the note
//              wins over the line; the next key press clears it).
//
//   v5: line 0 also shows the AT command / retry count and the phone status, and
//   raw_mode (SW7) shows the last 42 characters received from the ESP32 on lines
//   1-2 ('|' = CR or LF, '.' = other non-printable), for debugging on the board.
//
//   The OLED driver asks "what is at (line, col)?" and gets the character back
//   in the same clock cycle. Lines 0 and 3 are not stored anywhere: they are
//   generated from the status inputs. Only the message is stored (42 bytes).
// -----------------------------------------------------------------------------
module text_gen #(
    parameter LINK = 0                 // 0 = Wi-Fi, 1 = BLE (changes the texts only)
)(
    input  wire       clk,
    input  wire       rst,

    // message stream from the ESP32 link
    input  wire       msg_clear,       // pulse: a new message starts
    input  wire [7:0] msg_char,
    input  wire       msg_valid,

    // status
    input  wire [2:0] phase,           // 0 reset, 1 boot, 2 AT, 3 UART reconfig, 4 network setup, 5 ready
    input  wire [1:0] baud_sel,        // 0 115200, 1 9600, 2 57600, 3 230400
    input  wire       par_en,
    input  wire       par_odd,
    input  wire       stop2,
    input  wire       err_any,
    input  wire [1:0] hdr_uart,        // v7: header of each device, 0 = JA, 1 = JB, 2 = JC
    input  wire [1:0] hdr_spi,
    input  wire [1:0] hdr_key,
    input  wire [127:0] key_line,      // v7: keypad line, character i in [8*i +: 8]
    input  wire [4:0]   key_len,
    input  wire [1:0]   key_note,      // 0 none, 1 sent, 2 no TCP client
    input  wire [1:0]   spi_mode,      // v8: SPI mode of the OLED port {CPOL, CPHA}
    input  wire         spi_note,      // v8: show the SPI mode note on line 3
    input  wire [3:0] cmd_no,          // command being sent by esp_link
    input  wire [3:0] tries,           // its failed attempts
    input  wire       wifi_join,
    input  wire       tcp_conn,

    // raw view of everything received from the ESP32
    input  wire       raw_mode,
    input  wire [7:0] raw_char,
    input  wire       raw_valid,

    // character lookup
    input  wire [1:0] line,
    input  wire [4:0] col,             // 0..20
    output reg  [7:0] ch
);
    // ---- message store ------------------------------------------------------------------
    reg [7:0] mem [0:41];
    reg [5:0] len;                     // characters stored so far (0..42)
    reg       got_msg;                 // at least one message has arrived
    wire      printable = (msg_char >= 8'h20) && (msg_char <= 8'h7E);

    always @(posedge clk) begin
        if (rst) begin
            len <= 6'd0;  got_msg <= 1'b0;
        end else if (msg_clear) begin
            len <= 6'd0;  got_msg <= 1'b1;
        end else if (msg_valid && printable && len < 6'd42) begin
            mem[len] <= msg_char;      // control characters (CR, LF) are skipped
            len      <= len + 6'd1;
        end
    end

    // ---- raw history (newest character in the low byte) --------------------------------------
    reg [8*42-1:0] hist;
    wire [7:0] raw_shown = (raw_char == 8'h0D || raw_char == 8'h0A) ? "|" :
                           (raw_char >= 8'h20 && raw_char <= 8'h7E) ? raw_char : ".";
    always @(posedge clk) begin
        if (rst) hist <= {42{" "}};
        else if (raw_valid) hist <= {hist[8*41-1:0], raw_shown};
    end

    // ---- fixed texts (every string is exactly 14 or 21 characters) --------------------------
    reg [8*6-1:0] baud_txt;
    always @(*) begin
        case (baud_sel)
            2'd0:    baud_txt = "115200";
            2'd1:    baud_txt = "9600  ";
            2'd2:    baud_txt = "57600 ";
            default: baud_txt = "230400";
        endcase
    end

    reg  [8*14-1:0] status;
    wire [7:0] try_ch = "0" + tries;
    wire [7:0] net_ch = "0" + (cmd_no - 4'd3);         // network command 1..4 (BLE 1..6)
    always @(*) begin
        case (phase)
            3'd0:    status = "ESP32 reset   ";
            3'd1:    status = "ESP32 booting ";
            3'd2:    status = {"AT ", baud_txt, " try", try_ch};
            3'd3:    status = "UART reconfig ";
            3'd4:    status = LINK ? {"BLE cmd", net_ch, " try", try_ch, " "}
                                   : {"WiFi cmd", net_ch, " try", try_ch};
            default: status = tcp_conn  ? "TCP connected " :
                              wifi_join ? "phone on WiFi " :
                              LINK      ? "BLE ready     " : "WiFi:8080 rdy ";
        endcase
    end


    wire [7:0] par_ch  = !par_en ? "N" : (par_odd ? "O" : "E");
    wire [7:0] stop_ch = stop2 ? "2" : "1";

    wire [8*21-1:0] line0 = {"PinPIO ", status};
    wire [7:0] ua = "A" + hdr_uart, sa = "A" + hdr_spi, ka = "A" + hdr_key;
    // v8.1: "115200N1 U@A S0@B K@C"  (S0 = SPI mode 0; '!' after N1 = an error was seen)
    wire [8*21-1:0] line3_set  = {baud_txt, par_ch, stop_ch, err_any ? "!" : " ",
                                  "U@", ua, " S", "0" + spi_mode, "@", sa, " K@", ka};
    wire [8*21-1:0] line3_spi  = {"SPI m", "0" + spi_mode, " CPOL=", "0" + spi_mode[1],
                                  " CPHA=", "0" + spi_mode[0], " "};
    wire [8*21-1:0] line3_sent = "Key line sent to TCP ";
    wire [8*21-1:0] line3_none = "Key: no TCP client   ";
    // keypad line: "Key>" + up to 16 characters + cursor
    wire [4:0] kidx  = col - 5'd4;
    wire [7:0] kchar = (col < 5'd4)      ? (col == 5'd0 ? "K" : col == 5'd1 ? "e" : col == 5'd2 ? "y" : ">") :
                       (kidx < key_len)  ? key_line[8*kidx[3:0] +: 8] :
                       (kidx == key_len) ? "_" : " ";
    wire [8*21-1:0] hint1 = LINK ? "BLE device: PinPIO   " : "WiFi PinPIO/pinpio123";
    wire [8*21-1:0] hint2 = LINK ? "write any char value " : "TCP 192.168.4.1:8080 ";

    // character 'col' of a 21-character string (character 0 is the leftmost)
    function [7:0] pick(input [8*21-1:0] s, input [4:0] c);
        reg [4:0] pos;
        begin
            pos  = (c <= 5'd20) ? (5'd20 - c) : 5'd0;
            pick = s[8*pos +: 8];
        end
    endfunction

    wire [5:0] midx = (line == 2'd2) ? ({1'b0, col} + 6'd21) : {1'b0, col};
    wire [5:0] hpos = (midx <= 6'd41) ? (6'd41 - midx) : 6'd0;     // raw view: oldest first

    // v7.1: the character is registered (one clock late). oled_ctrl pushes a byte at
    // most every second clock, so the registered character is always ready in time,
    // and the long path text -> font -> SPI byte is split in two.
    reg [7:0] ch_c;
    always @(*) begin
        if (col > 5'd20)            ch_c = " ";
        else case (line)
            2'd0:    ch_c = pick(line0, col);
            2'd3:    ch_c = spi_note              ? pick(line3_spi, col)  :
                          (key_note == 2'd1)  ? pick(line3_sent, col) :
                          (key_note == 2'd2)  ? pick(line3_none, col) :
                          (key_len != 5'd0)   ? kchar : pick(line3_set, col);
            default: begin
                if (raw_mode)            ch_c = hist[8*hpos +: 8];
                else if (got_msg)        ch_c = (midx < len) ? mem[midx] : " ";
                else if (phase == 3'd5)  ch_c = (line == 2'd1) ? pick(hint1, col) : pick(hint2, col);
                else                     ch_c = " ";
            end
        endcase
    end
    always @(posedge clk) ch <= ch_c;
endmodule
