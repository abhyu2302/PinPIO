`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// esp32_model: simulation model of the Pmod ESP32 running the AT firmware.
//   - boots when EN rises: 115200 8N1, echo on, prints "ready"
//   - receives command lines, echoes them (until ATE0) and answers "OK"
//   - ignores the very first command once (tests the FPGA's retry)
//   - AT+UART_CUR=<baud>,8,<stop>,<parity>,0 : answers, then really changes its
//     baud rate, parity (0 none, 1 odd, 2 even) and stop bits (1 or 3 = two)
//   - checks the parity and stop bit of everything the FPGA sends
//   - phone_send() plays the role of the phone: the model prints
//     "+IPD,0,<n>:<data>" exactly as the AT firmware does for TCP data
//   It uses the TRUE baud rate (e.g. 8681 ns per bit for 115200), while the FPGA
//   engines run 0.45 % slower, as on the real board.
// -----------------------------------------------------------------------------
//   v5: BOOT_BIT_NS sets the baud rate after boot (to test the FPGA's baud search);
//   the first AT+CWMODE is answered with ERROR (to test the retry on ERROR);
//   phone_connect() prints +STA_CONNECTED and 0,CONNECT like the AT firmware.
//   v7: AT+CIPSEND=<id>,<n> -> "OK", then ">" ; the next n bytes are the TCP data for
//   the phone (kept in tcp_rx, counted in n_tcp_sends), then "Recv n bytes" and
//   "SEND OK". Without an open TCP connection the answer is ERROR.
module esp32_model #(
    parameter BOOT_BIT_NS = 8681       // 115200 baud
)(
    input  wire en,
    input  wire rxd,                   // from the FPGA
    output reg  txd = 1'b1             // to the FPGA
);
    integer bit_ns = BOOT_BIT_NS, par = 0, stopbits = 1;
    reg     cwmode_err_done = 0;
    reg     echo = 1;
    integer rx_errors = 0, n_cmds = 0, ignored = 0;
    reg     saw_cwmode = 0, saw_cwsap = 0, saw_cipmux = 0, saw_server = 0, booted = 0;
    reg     tcp_open = 0;              // v7: a phone has a TCP connection open
    integer cips_left = 0, cips_n = 0, n_tcp_sends = 0;
    reg [8*32-1:0] tcp_rx = 0;         // v7: the last data sent to the phone (right-aligned)
    reg     sendok_req = 0;

    // ---- transmit ------------------------------------------------------------------------
    task send_byte(input [7:0] b);
        integer k;
        begin
            txd = 1'b0; #(bit_ns);
            for (k = 0; k < 8; k = k + 1) begin txd = b[k]; #(bit_ns); end
            if (par == 1) begin txd = ~(^b); #(bit_ns); end      // odd
            if (par == 2) begin txd =  (^b); #(bit_ns); end      // even
            txd = 1'b1; #(bit_ns * stopbits);
        end
    endtask

    task send_bad_stop(input [7:0] b);         // a frame whose stop bit is low (framing error)
        integer k;
        begin
            txd = 1'b0; #(bit_ns);
            for (k = 0; k < 8; k = k + 1) begin txd = b[k]; #(bit_ns); end
            if (par == 1) begin txd = ~(^b); #(bit_ns); end
            if (par == 2) begin txd =  (^b); #(bit_ns); end
            txd = 1'b0; #(bit_ns);
            txd = 1'b1; #(bit_ns * 12);
        end
    endtask

    task send_str(input [8*64-1:0] s);         // right-aligned text, leading zero bytes skipped
        integer k;
        for (k = 63; k >= 0; k = k - 1)
            if (s[8*k +: 8] != 8'd0) send_byte(s[8*k +: 8]);
    endtask

    task phone_connect;                        // phone joins the Wi-Fi, then opens TCP
        begin
            send_str({"+STA_CONNECTED:\"a2:b3:c4:d5:e6:f7\"", 8'h0D, 8'h0A});
            send_str({"+DIST_STA_IP:\"a2:b3:c4:d5:e6:f7\",\"192.168.4.2\"", 8'h0D, 8'h0A});
            send_str({"0,CONNECT", 8'h0D, 8'h0A});
            tcp_open = 1;
        end
    endtask

    task phone_send(input [8*64-1:0] s);       // what the AT firmware prints for TCP data
        integer k, n;
        begin
            n = 0;
            for (k = 0; k < 64; k = k + 1) if (s[8*k +: 8] != 8'd0) n = n + 1;
            send_str({8'h0D, 8'h0A, "+IPD,0,"});
            if (n >= 10) send_byte("0" + n / 10);
            send_byte("0" + n % 10);
            send_byte(":");
            send_str(s);
        end
    endtask

    // ---- boot ----------------------------------------------------------------------------
    always @(posedge en) begin
        bit_ns = BOOT_BIT_NS;  par = 0;  stopbits = 1;  echo = 1;  booted = 0;  cwmode_err_done = 0;
        saw_cwmode = 0;  saw_cwsap = 0;  saw_cipmux = 0;  saw_server = 0;
        tcp_open = 0;  cips_left = 0;
        #200_000;
        send_str({8'h0D, 8'h0A, "ready", 8'h0D, 8'h0A});
        booted = 1;
    end

    // ---- receive lines ---------------------------------------------------------------------
    reg [8*64-1:0] line = 0, cmd_line = 0;
    reg [7:0] c;  reg p, st;  integer b;
    reg       reply_req = 0;

    always @(negedge rxd) if (en) begin
        #(bit_ns / 2);
        for (b = 0; b < 8; b = b + 1) begin #(bit_ns); c[b] = rxd; end
        if (par != 0) begin
            #(bit_ns); p = rxd;
            if (p !== ((par == 1) ? ~(^c) : (^c))) begin
                rx_errors = rx_errors + 1;  $display("[%0t] ESP32 model: parity error", $time);
            end
        end
        #(bit_ns); st = rxd;
        if (st !== 1'b1) begin
            rx_errors = rx_errors + 1;  $display("[%0t] ESP32 model: framing error", $time);
        end
        if (cips_left > 0) begin                       // v7: TCP data after the '>' prompt
            tcp_rx = {tcp_rx[8*31-1:0], c};
            cips_left = cips_left - 1;
            if (cips_left == 0) sendok_req = 1;
        end else if (c == 8'h0A) begin
            cmd_line = line;  line = 0;  reply_req = 1;
        end else if (c != 8'h0D) line = {line[8*63-1:0], c};
    end

    // ---- answer (separate process so reception never blocks) ------------------------------
    integer i, v, field, nb, ns, np;
    reg [7:0] ch;
    always begin
        wait (reply_req || sendok_req);
        if (sendok_req) begin                          // v7: the TCP data has arrived
            sendok_req = 0;  n_tcp_sends = n_tcp_sends + 1;
            $display("[%0t] ESP32 model: phone receives \"%0s\" + CR LF over TCP", $time, tcp_rx >> 16);
            send_str({8'h0D, 8'h0A, "Recv "});
            if (cips_n >= 10) send_byte("0" + cips_n / 10);
            send_byte("0" + cips_n % 10);
            send_str({" bytes", 8'h0D, 8'h0A, 8'h0D, 8'h0A, "SEND OK", 8'h0D, 8'h0A});
        end else begin
        reply_req = 0;
        n_cmds = n_cmds + 1;
        $display("[%0t] ESP32 model: received \"%0s\"", $time, cmd_line);
        if (n_cmds == 1) begin
            ignored = ignored + 1;
            $display("[%0t] ESP32 model: (ignoring the first command to test the retry)", $time);
        end else begin
            if (echo) begin send_str(cmd_line); send_str({8'h0D, 8'h0A}); end
            if (cmd_line == "ATE0") echo = 0;
            if (cmd_line == "AT+CWMODE=2" && cwmode_err_done) saw_cwmode = 1;
            if (cmd_line == "AT+CWSAP=\"PinPIO\",\"pinpio123\",5,3") saw_cwsap = 1;
            if (cmd_line == "AT+CIPMUX=1") saw_cipmux = 1;
            if (cmd_line == "AT+CIPSERVER=1,8080") saw_server = 1;
            if (is_cipsend(cmd_line)) begin            // v7: AT+CIPSEND=<id>,<n>
                v = 0;  field = 0;  nb = 0;
                for (i = 63; i >= 0; i = i - 1) begin
                    ch = cmd_line[8*i +: 8];
                    if (ch == ",") field = 1;
                    else if (field == 1 && ch >= "0" && ch <= "9") nb = nb * 10 + (ch - "0");
                end
                if (tcp_open && nb > 0) begin
                    tcp_rx = 0;  cips_n = nb;  cips_left = nb;
                    send_str({8'h0D, 8'h0A, "OK", 8'h0D, 8'h0A, 8'h0D, 8'h0A, ">"});
                end else
                    send_str({"link is not valid", 8'h0D, 8'h0A, 8'h0D, 8'h0A, "ERROR", 8'h0D, 8'h0A});
            end else
            if (cmd_line == "AT+CWMODE=2" && !cwmode_err_done) begin
                cwmode_err_done = 1;
                $display("[%0t] ESP32 model: answering ERROR once (tests the FPGA's retry)", $time);
                send_str({8'h0D, 8'h0A, "ERROR", 8'h0D, 8'h0A});
            end else if (cmd_line[8*64-1 -: 8] == 8'd0 &&
                (cmd_line == "AT" || cmd_line == "ATE0" || saw_last(cmd_line) || is_uart(cmd_line)))
                send_str({8'h0D, 8'h0A, "OK", 8'h0D, 8'h0A});
            else
                send_str({8'h0D, 8'h0A, "ERROR", 8'h0D, 8'h0A});
            if (is_uart(cmd_line)) begin           // parse <baud>,8,<stop>,<parity>,0
                v = 0;  field = 0;  nb = 0;  ns = 1;  np = 0;
                for (i = 63; i >= 0; i = i - 1) begin
                    ch = cmd_line[8*i +: 8];
                    if (ch == "=") begin field = 1; v = 0; end
                    else if (field > 0 && ch == ",") begin
                        if (field == 1) nb = v;
                        if (field == 3) ns = v;
                        if (field == 4) np = v;
                        field = field + 1;  v = 0;
                    end else if (field > 0 && ch >= "0" && ch <= "9") v = v * 10 + (ch - "0");
                end
                #(2 * bit_ns);
                bit_ns   = 1000000000 / nb;
                stopbits = (ns == 3) ? 2 : 1;
                par      = np;
                $display("[%0t] ESP32 model: UART now %0d baud, parity %0d, %0d stop bit(s)",
                         $time, nb, par, stopbits);
            end
        end
        end
    end

    function saw_last(input [8*64-1:0] s);     // one of the known network commands
        saw_last = (s == "AT+CWMODE=2") || (s == "AT+CWSAP=\"PinPIO\",\"pinpio123\",5,3") ||
                   (s == "AT+CIPMUX=1") || (s == "AT+CIPSERVER=1,8080");
    endfunction
    function is_cipsend(input [8*64-1:0] s);
        integer j;
        begin
            is_cipsend = 0;
            for (j = 0; j < 53; j = j + 1)
                if (s[8*j +: 88] == "AT+CIPSEND=" && s[8*(j + 11) +: 8] == 8'd0) is_cipsend = 1;
        end
    endfunction
    function is_uart(input [8*64-1:0] s);
        integer j;
        begin
            is_uart = 0;
            for (j = 0; j < 52; j = j + 1)
                if (s[8*j +: 96] == "AT+UART_CUR=" && s[8*(j + 12) +: 8] == 8'd0) is_uart = 1;
        end
    endfunction
endmodule
