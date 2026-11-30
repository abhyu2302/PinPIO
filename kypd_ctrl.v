`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// kypd_ctrl (v7): turns keypad snapshots into a line of text for the phone.
//
//   Input: one 16-bit snapshot per scan from the keypad engine (pmod_port, mode 2),
//   0 = key pressed. This module never touches a pin: like esp_link and oled_ctrl
//   it only works with data from an engine's FIFO.
//
//   1. Debounce: a snapshot is accepted when 3 scans in a row are identical
//      (about 33 ms on the board).
//   2. Key events: a key counts when the accepted snapshot goes from "no key" to
//      "a key pressed"; the next key needs all keys released first. If two keys
//      are pressed together, the first in the order 1 4 7 0 2 5 8 F 3 6 9 E A B C D
//      wins.
//   3. Line editing (keypad layout of the Pmod KYPD):
//         1 2 3 A
//         4 5 6 B        0-9, A-D : append the character (up to 16)
//         7 8 9 C        E        : delete the last character
//         0 F E D        F        : send the line to the phone (esp_link, AT+CIPSEND)
//      While a line is being sent, keys are ignored. After the send the line is
//      cleared (sent) or kept (no TCP client), and a note is shown for 3 s.
// -----------------------------------------------------------------------------
module kypd_ctrl #(
    parameter CLK_PER_MS = 100_000,
    parameter NOTE_MS    = 3000        // how long "sent" / "no TCP client" is shown
)(
    input  wire         clk,
    input  wire         rst,
    input  wire [15:0]  scan,          // snapshot, 0 = pressed
    input  wire         scan_valid,

    input  wire         link_up,       // ESP32 set up (esp_link phase 5)
    output reg          key_send,      // pulse: send key_line[0..key_len-1]
    input  wire         send_busy,
    input  wire         send_done,     // pulse
    input  wire         send_ok,       // with send_done: 1 = delivered, 0 = no TCP client

    output reg  [127:0] key_line,      // character i in key_line[8*i +: 8]
    output reg  [4:0]   key_len,       // 0..16
    output reg  [1:0]   key_note,      // 0 none, 1 "sent", 2 "no TCP client"
    output reg  [7:0]   last_key,      // last key pressed (ASCII)
    output reg          key_toggle     // toggles on every key press (LED)
);
    // ---- key names: bit of the snapshot -> character -----------------------------------
    function [7:0] key_char(input [3:0] bitno);
        case (bitno)
            4'd15: key_char = "1";  4'd14: key_char = "4";  4'd13: key_char = "7";  4'd12: key_char = "0";
            4'd11: key_char = "2";  4'd10: key_char = "5";  4'd9:  key_char = "8";  4'd8:  key_char = "F";
            4'd7:  key_char = "3";  4'd6:  key_char = "6";  4'd5:  key_char = "9";  4'd4:  key_char = "E";
            4'd3:  key_char = "A";  4'd2:  key_char = "B";  4'd1:  key_char = "C";  default: key_char = "D";
        endcase
    endfunction

    // first pressed key, from bit 15 down
    reg [3:0] first;
    integer b;
    always @(*) begin
        first = 4'd0;
        for (b = 0; b < 16; b = b + 1) if (!scan[b]) first = b[3:0];   // highest zero bit wins
    end

    // ---- debounce ---------------------------------------------------------------------
    reg [15:0] prev, stable;
    reg [1:0]  same;
    reg        sending;
    reg [31:0] note_timer;
    wire [7:0] kc = key_char(first);

    always @(posedge clk) begin
        key_send <= 1'b0;
        if (rst) begin
            prev <= 16'hFFFF;  stable <= 16'hFFFF;  same <= 2'd0;
            key_line <= {16{" "}};  key_len <= 5'd0;  key_note <= 2'd0;
            last_key <= " ";  key_toggle <= 1'b0;  sending <= 1'b0;  note_timer <= 32'd0;
        end else begin
            // note timeout
            if (key_note != 2'd0) begin
                if (note_timer == NOTE_MS * CLK_PER_MS - 1) begin key_note <= 2'd0; note_timer <= 32'd0; end
                else note_timer <= note_timer + 32'd1;
            end

            // result of a send
            if (send_done && sending) begin
                sending <= 1'b0;  note_timer <= 32'd0;
                if (send_ok) begin key_len <= 5'd0; key_line <= {16{" "}}; key_note <= 2'd1; end
                else key_note <= 2'd2;
            end

            if (scan_valid) begin
                if (scan == prev) begin
                    if (same != 2'd3) same <= same + 2'd1;
                    if (same == 2'd1) begin                 // third identical scan: accept it
                        stable <= scan;
                        if (stable == 16'hFFFF && scan != 16'hFFFF) begin   // a new key press
                            key_toggle <= ~key_toggle;
                            last_key   <= kc;
                            if (!sending && !send_busy) begin
                                key_note <= 2'd0;
                                if (kc == "E") begin                        // delete
                                    if (key_len != 5'd0) begin
                                        key_len <= key_len - 5'd1;
                                        key_line[8*(key_len - 5'd1) +: 8] <= " ";
                                    end
                                end else if (kc == "F") begin               // send
                                    if (key_len != 5'd0) begin
                                        if (link_up) begin key_send <= 1'b1; sending <= 1'b1; end
                                        else begin key_note <= 2'd2; note_timer <= 32'd0; end
                                    end
                                end else if (key_len != 5'd16) begin        // append
                                    key_line[8*key_len +: 8] <= kc;
                                    key_len <= key_len + 5'd1;
                                end
                            end
                        end
                    end
                end else begin
                    prev <= scan;  same <= 2'd0;
                end
            end
        end
    end
endmodule
