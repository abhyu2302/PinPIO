`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// esp_link: everything the FPGA has to "know" about the Pmod ESP32.
//
//   The UART itself is in uart_port (two PinPIO engines). This module sits above
//   it and works with whole bytes:
//
//   1. Bring-up. Resets the ESP32 (EN low 100 ms), waits for its "ready" text,
//      then sends AT commands one after the other. After each command it waits
//      for "OK"; if none arrives in time the command is sent again.
//         AT, ATE0                        link test, echo off
//         AT+UART_CUR=...  then AT        only if the switches ask for a baud
//                                         rate / parity / stop bits other than
//                                         115200 8N1: the ESP32 is told the new
//                                         format, then uart_port is re-programmed
//                                         (live) and the link is tested again
//         Wi-Fi (LINK = 0):  AT+CWMODE=2, AT+CWSAP=..., AT+CIPMUX=1, AT+CIPSERVER=1,8080
//         BLE   (LINK = 1):  AT+BLEINIT=2, AT+BLENAME, GATT service create/start,
//                            advertising data, advertising start
//   2. Receive. Looks for the line the AT firmware prints when the phone sends
//      data and passes only the payload on:
//         Wi-Fi:  +IPD,<connection>,<length>:<data>
//         BLE:    +WRITE:<conn>,<service>,<char>,<desc>,<length>,<data>
//
//   v5 additions (to make the real Pmod ESP32 link robust):
//     - baud scan: if "AT" gets no answer 3 times, the UART engines are re-programmed
//       live to the next baud rate (115200 -> 9600 -> 57600 -> 230400 -> ...) until
//       the ESP32 answers. The found rate is then changed to the switch setting.
//     - an "ERROR" / "FAIL" reply makes the FPGA retry after 0.5 s instead of 4 s
//     - command number and retry count are reported for the OLED status line
//     - phone status: "+STA_CONNECTED" (phone joined the Wi-Fi), "<id>,CONNECT" /
//       "<id>,CLOSED" (TCP connection opened / closed)
//
//   v7 addition: sending to the phone. When kypd_ctrl asks (key_send), the link
//   sends  AT+CIPSEND=<id>,<n>  , waits for the '>' prompt, sends the keypad line
//   followed by CR LF (n = length + 2, so every line starts a new row in the phone's
//   terminal) and waits for "SEND OK". <id> is the TCP connection number taken
//   from "<id>,CONNECT" or "+IPD,<id>,". Wi-Fi only (BLE: the send is refused).
//
//   phase: 0 reset, 1 booting, 2 AT handshake, 3 UART reconfiguration,
//          4 network setup, 5 ready (messages are accepted)
// -----------------------------------------------------------------------------
module esp_link #(
    parameter CLK_PER_MS = 100_000,    // clocks per millisecond (reduce in simulation only)
    parameter LINK       = 0           // 0 = Wi-Fi access point + TCP server, 1 = BLE
)(
    input  wire        clk,
    input  wire        rst,

    // requested UART format (read while rst is high)
    input  wire [1:0]  sw_baud,        // 0 115200, 1 9600, 2 57600, 3 230400
    input  wire        sw_par_en,
    input  wire        sw_par_odd,
    input  wire        sw_stop2,
    output reg  [1:0]  cfg_baud,       // the latched request (for the display)
    output reg         cfg_par_en,
    output reg         cfg_par_odd,
    output reg         cfg_stop2,

    // configuration of uart_port
    output reg  [15:0] u_clkdiv,
    output reg         u_par_en,
    output reg         u_par_odd,
    output reg         u_stop2,
    output reg         u_apply,
    input  wire        u_ready,

    // byte interface of uart_port
    output reg  [7:0]  tx_data,
    output reg         tx_valid,
    input  wire        tx_ready,
    input  wire        tx_idle,
    input  wire [7:0]  rx_data,
    input  wire        rx_valid,
    input  wire        rx_err,         // parity or framing error on this byte

    output reg         esp_en,         // ESP32 EN pin: 0 = held in reset
    output reg  [2:0]  phase,
    output reg  [1:0]  cur_baud,       // baud rate in use now (same coding as sw_baud)
    output wire [3:0]  cmd_no,         // command being sent (0 AT, 1 ATE0, 2-3 UART, 4.. network)
    output reg  [3:0]  tries,          // failed attempts of the current command (0..9)
    output reg         wifi_join,      // a phone has joined the ESP32's Wi-Fi
    output reg         tcp_conn,       // a phone has a TCP connection open

    // received message, one character at a time
    output reg         msg_clear,      // pulse: a new message starts
    output reg  [7:0]  msg_char,
    output reg         msg_valid,
    output reg         msg_done,       // pulse: message complete

    // v7: a line from the keypad, to be sent to the phone over TCP
    input  wire         key_send,      // pulse: send key_line[0..key_len-1]
    input  wire [127:0] key_line,      // character i in key_line[8*i +: 8]
    input  wire [4:0]   key_len,       // 1..16 (CR LF is added)
    output wire         send_busy,
    output reg          send_done,     // pulse
    output reg          send_ok        // with send_done: 1 = "SEND OK" received
);
    // ---- baud rate table: clkdiv = 100 MHz / (8 * baud) ------------------------------
    function [15:0] baud_div(input [1:0] sel);
        case (sel)
            2'd0:    baud_div = 16'd109;     // 114,679  (115200 - 0.45 %)
            2'd1:    baud_div = 16'd1302;    //   9,601
            2'd2:    baud_div = 16'd217;     //  57,604
            default: baud_div = 16'd54;      // 231,481  (230400 + 0.47 %)
        endcase
    endfunction

    // the ESP32 must be told a new format when the switches ask for something other
    // than the rate it was found at, or for parity / two stop bits
    wire custom = (cfg_baud != cur_baud) || cfg_par_en || cfg_stop2;

    // ---- AT command texts (right-aligned in 40 characters, unused bytes are 0) --------
    localparam CMD_UARTCFG = 4'd2, CMD_RECHECK = 4'd3, CMD_NET = 4'd4;
    localparam CMD_LAST = LINK ? 4'd9 : 4'd7;

    wire [7:0] stop_ch = cfg_stop2 ? "3" : "1";                       // ESP-AT: 1 = 1 bit, 3 = 2 bits
    wire [7:0] par_ch  = !cfg_par_en ? "0" : (cfg_par_odd ? "1" : "2"); // 0 none, 1 odd, 2 even

    reg [8*40-1:0] cmd;
    reg [3:0]      cmd_idx;
    assign cmd_no = cmd_idx;
    always @(*) begin
        cmd = 320'd0;
        case (cmd_idx)
            4'd0: cmd = "AT";
            4'd1: cmd = "ATE0";
            4'd2: case (cfg_baud)
                    2'd0:    cmd = {"AT+UART_CUR=115200,8,", stop_ch, ",", par_ch, ",0"};
                    2'd1:    cmd = {"AT+UART_CUR=9600,8,",   stop_ch, ",", par_ch, ",0"};
                    2'd2:    cmd = {"AT+UART_CUR=57600,8,",  stop_ch, ",", par_ch, ",0"};
                    default: cmd = {"AT+UART_CUR=230400,8,", stop_ch, ",", par_ch, ",0"};
                  endcase
            4'd3: cmd = "AT";
            default: begin
                if (LINK == 0) case (cmd_idx)
                    4'd4:    cmd = "AT+CWMODE=2";
                    4'd5:    cmd = "AT+CWSAP=\"PinPIO\",\"pinpio123\",5,3";
                    4'd6:    cmd = "AT+CIPMUX=1";
                    default: cmd = "AT+CIPSERVER=1,8080";
                endcase else case (cmd_idx)
                    4'd4:    cmd = "AT+BLEINIT=2";
                    4'd5:    cmd = "AT+BLENAME=\"PinPIO\"";
                    4'd6:    cmd = "AT+BLEGATTSSRVCRE";
                    4'd7:    cmd = "AT+BLEGATTSSRVSTART";
                    4'd8:    cmd = "AT+BLEADVDATA=\"020106070950696E50494F\"";
                    default: cmd = "AT+BLEADVSTART";
                endcase
            end
        endcase
    end

    // ---- sliding window over the last 8 received characters ---------------------------
    reg  [63:0] win;
    wire [63:0] nwin = {win[55:0], rx_data};
    reg         ok_seen, ready_seen, err_seen, scanning;

    // ---- main sequencer ------------------------------------------------------------------
    localparam S_RESET = 3'd0, S_BOOT = 3'd1, S_SEND = 3'd2, S_WAIT = 3'd3,
               S_RECFG = 3'd4, S_RUN = 3'd5;
    reg [2:0]  state;
    reg [31:0] timer;
    reg [5:0]  ci;                     // 0..39 command characters, 40 = CR, 41 = LF
    reg        started;                // S_WAIT: the command has left, the timer runs

    wire [5:0] cpos     = (ci <= 6'd39) ? (6'd39 - ci) : 6'd0;        // character 0 is the leftmost
    wire [7:0] cmd_char = (ci == 6'd40) ? 8'h0D :
                          (ci == 6'd41) ? 8'h0A : cmd[8*cpos +: 8];
    wire [31:0] timeout = (cmd_idx >= CMD_NET) ? 4000 * CLK_PER_MS : 1000 * CLK_PER_MS;

    // ---- parser ---------------------------------------------------------------------------
    localparam P_IDLE = 2'd0, P_SKIP = 2'd1, P_LEN = 2'd2, P_DATA = 2'd3;
    reg [1:0]  pstate;
    reg [2:0]  commas;
    reg [11:0] len;
    reg [31:0] ptimer;
    wire       hdr_match = LINK ? (nwin[55:0] == "+WRITE:") : (nwin[39:0] == "+IPD,");
    wire [7:0] len_term  = LINK ? "," : ":";
    wire       is_digit  = (rx_data >= "0") && (rx_data <= "9");

    // ---- v7: sender (AT+CIPSEND) -------------------------------------------------------
    localparam K_IDLE = 3'd0, K_CMD = 3'd1, K_PROMPT = 3'd2, K_DATA = 3'd3, K_ACK = 3'd4;
    reg [2:0]  kstate;
    reg [4:0]  kc;
    reg [31:0] ktimer;
    reg [7:0]  conn_id;                // TCP connection number, as an ASCII digit
    reg        prompt_seen, sendok_seen, sendfail_seen;
    wire [4:0] tcp_len  = key_len + 5'd2;                 // the line + CR LF
    wire [7:0] len_tens = (tcp_len >= 5'd10) ? "1" : 8'd0;
    wire [7:0] len_ones = "0" + ((tcp_len >= 5'd10) ? (tcp_len - 5'd10) : tcp_len);
    wire [8*17-1:0] kcmd = {"AT+CIPSEND=", conn_id, ",", len_tens, len_ones, 8'h0D, 8'h0A};
    wire [7:0] kcmd_char = kcmd[8*(5'd16 - kc) +: 8];
    wire [7:0] kdata_char = (kc < key_len)  ? key_line[8*kc[3:0] +: 8] :
                            (kc == key_len) ? 8'h0D : 8'h0A;
    assign send_busy = (kstate != K_IDLE);

    always @(posedge clk) begin
        tx_valid <= 1'b0;  u_apply <= 1'b0;  send_done <= 1'b0;
        msg_clear <= 1'b0;  msg_valid <= 1'b0;  msg_done <= 1'b0;

        if (rst) begin
            cfg_baud <= sw_baud;  cfg_par_en <= sw_par_en;
            cfg_par_odd <= sw_par_odd;  cfg_stop2 <= sw_stop2;
            u_clkdiv <= 16'd109;  u_par_en <= 1'b0;  u_par_odd <= 1'b0;  u_stop2 <= 1'b0;
            state <= S_RESET;  timer <= 32'd0;  cmd_idx <= 4'd0;  ci <= 6'd0;  started <= 1'b0;
            esp_en <= 1'b0;  phase <= 3'd0;  cur_baud <= 2'd0;  tries <= 4'd0;
            win <= 64'd0;  ok_seen <= 1'b0;  ready_seen <= 1'b0;  err_seen <= 1'b0;  scanning <= 1'b0;
            wifi_join <= 1'b0;  tcp_conn <= 1'b0;
            pstate <= P_IDLE;  commas <= 3'd0;  len <= 12'd0;  ptimer <= 32'd0;
            tx_data <= 8'd0;  msg_char <= 8'd0;
            kstate <= K_IDLE;  kc <= 5'd0;  ktimer <= 32'd0;  conn_id <= "0";  send_ok <= 1'b0;
            prompt_seen <= 1'b0;  sendok_seen <= 1'b0;  sendfail_seen <= 1'b0;
        end else begin
            // ---------------- text matching on every received byte ----------------
            if (rx_valid) begin
                win <= nwin;
                if (!rx_err) begin
                    if (nwin[31:0] == {"OK", 8'h0D, 8'h0A}) ok_seen    <= 1'b1;
                    if (nwin[39:0] == "ready")              ready_seen <= 1'b1;
                    if (nwin[39:0] == "ERROR" || nwin[31:0] == "FAIL") err_seen <= 1'b1;
                    if (state == S_RUN) begin               // phone status messages
                        if (nwin[55:0] == "STA_CON")  wifi_join <= 1'b1;
                        if (nwin[55:0] == "STA_DIS")  begin wifi_join <= 1'b0; tcp_conn <= 1'b0; end
                        if (nwin[63:0] == ",CONNECT") begin
                            wifi_join <= 1'b1;  tcp_conn <= 1'b1;
                            if (win[63:56] >= "0" && win[63:56] <= "9") conn_id <= win[63:56];   // "<id>,CONNECT"
                        end
                        if (rx_data == ">")                prompt_seen   <= 1'b1;
                        if (nwin[55:0] == "SEND OK")       sendok_seen   <= 1'b1;
                        if (nwin[63:0] == "SEND FAI")      sendfail_seen <= 1'b1;
                        if (nwin[55:0] == ",CLOSED")  tcp_conn <= 1'b0;
                    end
                end
            end

            // ---------------- bring-up sequence ----------------
            case (state)
            S_RESET: begin                               // hold the ESP32 in reset for 100 ms
                esp_en <= 1'b0;  phase <= 3'd0;
                if (timer == 100 * CLK_PER_MS - 1) begin
                    timer <= 32'd0;  esp_en <= 1'b1;  ready_seen <= 1'b0;  state <= S_BOOT;
                end else timer <= timer + 32'd1;
            end
            S_BOOT: begin                                // wait for "ready" (at most 3 s)
                phase <= 3'd1;
                if (ready_seen || timer == 3000 * CLK_PER_MS - 1) begin
                    timer <= 32'd0;  cmd_idx <= 4'd0;  ci <= 6'd0;  state <= S_SEND;
                end else timer <= timer + 32'd1;
            end
            S_SEND: begin                                // send the command text, then CR LF
                phase <= (cmd_idx <= 4'd1) ? 3'd2 : (cmd_idx <= CMD_RECHECK) ? 3'd3 : 3'd4;
                if (ci == 6'd0) begin ok_seen <= 1'b0; err_seen <= 1'b0; end
                if (ci <= 6'd39 && cmd_char == 8'd0) ci <= ci + 6'd1;      // unused position
                else if (tx_ready && !tx_valid) begin
                    tx_valid <= 1'b1;  tx_data <= cmd_char;
                    if (ci == 6'd41) begin
                        timer <= 32'd0;  started <= 1'b0;  state <= S_WAIT;
                    end
                    ci <= ci + 6'd1;
                end
            end
            S_WAIT: begin                                // wait for the answer
                if (!started) begin
                    if (tx_idle && !tx_valid) started <= 1'b1;   // the last bit has left
                end else if (cmd_idx == CMD_UARTCFG) begin
                    // the ESP32 changes its UART format now: wait, then follow it
                    if (timer == 300 * CLK_PER_MS - 1) begin
                        timer <= 32'd0;
                        u_clkdiv <= baud_div(cfg_baud);
                        u_par_en <= cfg_par_en;  u_par_odd <= cfg_par_odd;  u_stop2 <= cfg_stop2;
                        u_apply  <= 1'b1;  cur_baud <= cfg_baud;
                        state    <= S_RECFG;
                    end else timer <= timer + 32'd1;
                end else if (ok_seen) begin
                    timer <= 32'd0;  ci <= 6'd0;  tries <= 4'd0;
                    if (cmd_idx == CMD_LAST) begin
                        state <= S_RUN;
                    end else begin
                        // skip the UART reconfiguration when the switches ask for 115200 8N1
                        cmd_idx <= (cmd_idx == 4'd1 && !custom) ? CMD_NET : cmd_idx + 4'd1;
                        state   <= S_SEND;
                    end
                end else if (cmd_idx == 4'd0 && tries == 4'd2 && timer == timeout - 1) begin
                    // "AT" unanswered 3 times: try the next baud rate (live re-programming)
                    timer    <= 32'd0;  tries <= 4'd0;  scanning <= 1'b1;
                    cur_baud <= cur_baud + 2'd1;
                    u_clkdiv <= baud_div(cur_baud + 2'd1);
                    u_par_en <= 1'b0;  u_par_odd <= 1'b0;  u_stop2 <= 1'b0;
                    u_apply  <= 1'b1;
                    state    <= S_RECFG;
                end else if (timer == timeout - 1 || (err_seen && timer >= 500 * CLK_PER_MS)) begin
                    timer <= 32'd0;  ci <= 6'd0;  state <= S_SEND;         // no answer or ERROR: again
                    if (tries != 4'd9) tries <= tries + 4'd1;
                end else timer <= timer + 32'd1;
            end
            S_RECFG: begin                               // uart_port reloads its programs
                if (timer == 50 * CLK_PER_MS - 1) begin
                    if (u_ready) begin
                        timer <= 32'd0;  ci <= 6'd0;  state <= S_SEND;  scanning <= 1'b0;
                        cmd_idx <= scanning ? 4'd0 : CMD_RECHECK;
                    end
                end else timer <= timer + 32'd1;
            end
            default: phase <= 3'd5;                      // S_RUN
            endcase

            // ---------------- v7: send a keypad line to the phone ----------------
            if (state != S_RUN) kstate <= K_IDLE;
            else case (kstate)
            K_IDLE: if (key_send) begin
                if (LINK == 0 && tcp_conn && key_len != 5'd0) begin
                    kc <= 5'd0;  ktimer <= 32'd0;  kstate <= K_CMD;
                    prompt_seen <= 1'b0;  sendok_seen <= 1'b0;  sendfail_seen <= 1'b0;  err_seen <= 1'b0;
                end else begin
                    send_done <= 1'b1;  send_ok <= 1'b0;             // nobody to send to
                end
            end
            K_CMD: begin                                 // "AT+CIPSEND=<id>,<n>" CR LF
                if (kcmd_char == 8'd0) kc <= kc + 5'd1;  // the unused tens digit
                else if (tx_ready && !tx_valid) begin
                    tx_valid <= 1'b1;  tx_data <= kcmd_char;
                    if (kc == 5'd16) begin kc <= 5'd0; ktimer <= 32'd0; kstate <= K_PROMPT; end
                    else kc <= kc + 5'd1;
                end
            end
            K_PROMPT: begin                              // wait for '>'
                if (prompt_seen) begin kc <= 5'd0; kstate <= K_DATA; end
                else if (err_seen || ktimer == 2000 * CLK_PER_MS - 1) begin
                    send_done <= 1'b1;  send_ok <= 1'b0;  kstate <= K_IDLE;
                end else ktimer <= ktimer + 32'd1;
            end
            K_DATA: begin                                // the characters themselves
                if (tx_ready && !tx_valid) begin
                    tx_valid <= 1'b1;  tx_data <= kdata_char;
                    if (kc == tcp_len - 5'd1) begin ktimer <= 32'd0; kstate <= K_ACK; end
                    else kc <= kc + 5'd1;
                end
            end
            default: begin                               // K_ACK: wait for "SEND OK"
                if (sendok_seen || sendfail_seen || ktimer == 3000 * CLK_PER_MS - 1) begin
                    send_done <= 1'b1;  send_ok <= sendok_seen;  kstate <= K_IDLE;
                end else ktimer <= ktimer + 32'd1;
            end
            endcase

            // ---------------- message parser (only when the link is up) ----------------
            if (state != S_RUN) pstate <= P_IDLE;
            else begin
                if (pstate == P_DATA && !rx_valid) begin
                    if (ptimer == 500 * CLK_PER_MS - 1) pstate <= P_IDLE;   // sender stopped early
                    else ptimer <= ptimer + 32'd1;
                end
                if (rx_valid) begin
                    ptimer <= 32'd0;
                    case (pstate)
                    P_IDLE: if (hdr_match && !rx_err) begin
                        commas <= LINK ? 3'd4 : 3'd1;
                        pstate <= P_SKIP;
                    end
                    P_SKIP: begin                        // fields before the length
                        if (!LINK && is_digit) conn_id <= rx_data;      // "+IPD,<id>,"
                        if (rx_data == ",") begin
                            if (commas == 3'd1) begin len <= 12'd0; pstate <= P_LEN; end
                            else commas <= commas - 3'd1;
                        end else if (rx_data == 8'h0D || rx_data == 8'h0A) pstate <= P_IDLE;
                    end
                    P_LEN: begin                         // decimal length
                        if (is_digit) len <= (len << 3) + (len << 1) + {8'd0, rx_data[3:0]};
                        else if (rx_data == len_term && len != 12'd0) begin
                            msg_clear <= 1'b1;
                            pstate    <= P_DATA;
                        end else pstate <= P_IDLE;
                    end
                    default: begin                       // P_DATA: 'len' payload bytes
                        msg_valid <= 1'b1;
                        msg_char  <= rx_err ? "?" : rx_data;
                        len       <= len - 12'd1;
                        if (len == 12'd1) begin msg_done <= 1'b1; pstate <= P_IDLE; end
                    end
                    endcase
                end
            end
        end
    end
endmodule
