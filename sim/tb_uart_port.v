`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tb_uart_port: uart_port against an independent bit-level UART model.
//   Part 1  every combination of 3 baud rates x parity none/even/odd x 1/2 stop bits:
//           the port transmits, the model decodes the wire (bit period, parity, stop
//           bits); the model transmits (1.5 % fast), the port must receive.
//           The configuration is changed live with cfg_apply (no reset in between).
//   Part 2  error injection: wrong parity, stop bit low, break, start-bit glitch,
//           receive overrun, transmit overflow.
// -----------------------------------------------------------------------------
module tb_uart_port;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst = 1;

    reg  [15:0] cfg_clkdiv = 16'd109;
    reg         cfg_pen = 0, cfg_podd = 0, cfg_stop2 = 0, cfg_apply = 0;
    reg  [7:0]  tx_data = 0;
    reg         tx_valid = 0, rx_ready = 1, err_clr = 0;
    wire        ready, tx_ready, tx_idle, rx_valid, rx_perr, rx_ferr, rx_break;
    wire        rx_overrun, tx_overflow, txd;
    wire [7:0]  rx_data;
    reg         rxd = 1;

    uart_port dut (
        .clk(clk), .rst(rst),
        .cfg_clkdiv(cfg_clkdiv), .cfg_parity_en(cfg_pen), .cfg_parity_odd(cfg_podd),
        .cfg_stop2(cfg_stop2), .cfg_apply(cfg_apply), .ready(ready),
        .tx_data(tx_data), .tx_valid(tx_valid), .tx_ready(tx_ready), .tx_idle(tx_idle),
        .rx_data(rx_data), .rx_valid(rx_valid), .rx_perr(rx_perr), .rx_ferr(rx_ferr),
        .rx_break(rx_break), .rx_ready(rx_ready),
        .err_clr(err_clr), .rx_overrun(rx_overrun), .tx_overflow(tx_overflow),
        .uart_txd(txd), .uart_rxd(rxd), .dbg_pc_tx(), .dbg_pc_rx());

    integer errors = 0, checks = 0;
    integer bit_ns;                      // nominal bit period of the current configuration

    task check(input cond, input [8*48-1:0] what);
        begin
            checks = checks + 1;
            if (!cond) begin errors = errors + 1; $display("  FAIL: %0s  (t=%0t)", what, $time); end
        end
    endtask

    // ---- model transmitter: drives rxd ----------------------------------------------
    // par: 0 none, 1 correct, 2 inverted (error).  stop_ok = 0 sends a low stop bit.
    task model_send(input [7:0] b, input integer par, input stop_ok, input integer tbit);
        integer k;  reg p;
        begin
            p = (^b) ^ cfg_podd;
            rxd = 0; #(tbit);
            for (k = 0; k < 8; k = k + 1) begin rxd = b[k]; #(tbit); end
            if (par == 1) begin rxd = p;  #(tbit); end
            if (par == 2) begin rxd = ~p; #(tbit); end
            rxd = stop_ok; #(tbit);
            rxd = 1;
        end
    endtask

    // ---- model receiver: decodes txd -----------------------------------------------------
    reg [7:0] m_byte;  reg m_par, m_stop1, m_stop2;
    integer   m_count = 0, m_t0, m_period;
    reg [7:0] m_last;
    integer   mk;
    always @(negedge txd) if (ready) begin
        m_t0 = $time;
        #(bit_ns / 2);
        if (txd !== 1'b0) begin errors = errors + 1; $display("  FAIL: start bit not low"); end
        for (mk = 0; mk < 8; mk = mk + 1) begin #(bit_ns); m_byte[mk] = txd; end
        if (cfg_pen) begin
            #(bit_ns); m_par = txd;
            if (m_par !== ((^m_byte) ^ cfg_podd)) begin
                errors = errors + 1; $display("  FAIL: TX parity bit wrong for %h", m_byte);
            end
        end
        #(bit_ns); m_stop1 = txd;
        if (m_stop1 !== 1'b1) begin errors = errors + 1; $display("  FAIL: stop bit not high"); end
        if (cfg_stop2) begin
            #(bit_ns); m_stop2 = txd;
            if (m_stop2 !== 1'b1) begin errors = errors + 1; $display("  FAIL: 2nd stop bit not high"); end
        end
        m_last = m_byte;  m_count = m_count + 1;
    end

    // measure one bit period on the wire: time from start edge to the first rising edge
    // when the byte 0xFF is sent equals exactly one bit
    integer t_fall, t_rise;
    always @(negedge txd) t_fall = $time;
    always @(posedge txd) t_rise = $time;

    // ---- port-side helpers --------------------------------------------------------------
    task port_send(input [7:0] b);
        begin
            @(posedge clk); while (!tx_ready) @(posedge clk);
            tx_data <= b; tx_valid <= 1;
            @(posedge clk); tx_valid <= 0;
        end
    endtask

    reg [7:0] got_data;  reg got_perr, got_ferr, got_break;  integer got_count = 0;
    always @(posedge clk) if (rx_valid) begin
        got_data = rx_data;  got_perr = rx_perr;  got_ferr = rx_ferr;  got_break = rx_break;
        got_count = got_count + 1;
    end

    task apply_cfg(input [15:0] div, input pen, input podd, input s2);
        begin
            @(posedge clk);
            cfg_clkdiv <= div; cfg_pen <= pen; cfg_podd <= podd; cfg_stop2 <= s2;
            cfg_apply <= 1;
            @(posedge clk); cfg_apply <= 0;
            @(posedge clk); while (!ready) @(posedge clk);
            bit_ns = 8 * div * 10;
            #(2 * bit_ns);
        end
    endtask

    // ---- test sequence -------------------------------------------------------------------
    integer d, p, s, n, i, before;
    reg [15:0] divs [0:2];
    reg [7:0]  pat  [0:3];
    initial begin
        $dumpfile("tb_uart_port.vcd");  $dumpvars(0, tb_uart_port);
        divs[0] = 16'd54;  divs[1] = 16'd109;  divs[2] = 16'd217;   // 230400, 115200, 57600
        pat[0] = 8'h55; pat[1] = 8'hA3; pat[2] = 8'h00; pat[3] = 8'hFF;
        bit_ns = 8 * 109 * 10;
        repeat (5) @(posedge clk);  rst = 0;
        while (!ready) @(posedge clk);

        $display("\nPart 1: baud x parity x stop bits (live reconfiguration, no reset)");
        for (d = 0; d < 3; d = d + 1)
        for (p = 0; p < 3; p = p + 1)
        for (s = 0; s < 2; s = s + 1) begin
            apply_cfg(divs[d], p != 0, p == 2, s == 1);
            // port -> model
            before = m_count;
            for (i = 0; i < 4; i = i + 1) port_send(pat[i]);
            while (m_count < before + 4) @(posedge clk);
            check(m_last == 8'hFF, "model decoded the last byte");
            check(t_rise - t_fall == bit_ns, "bit period on the wire");
            // model -> port, sender 1.5 % fast, frames back to back
            before = got_count;
            for (i = 0; i < 4; i = i + 1) begin
                model_send(pat[i], (p != 0) ? 1 : 0, 1'b1, bit_ns - bit_ns * 15 / 1000);
                @(posedge clk); @(posedge clk); @(posedge clk);
                check(got_count == before + i + 1 && got_data == pat[i], "port received the byte");
                check(!got_perr && !got_ferr && !got_break, "no error flags");
            end
            #(3 * bit_ns);
            $display("  clkdiv %0d (%0d baud)  parity %0s  stop %0d : ok so far, errors = %0d",
                     divs[d], 100000000 / (8 * divs[d]),
                     p == 0 ? "none" : (p == 1 ? "even" : "odd "), s + 1, errors);
        end
        check(!rx_overrun && !tx_overflow, "no sticky flags after part 1");

        $display("\nPart 2: error injection");
        apply_cfg(16'd109, 1'b1, 1'b0, 1'b0);                  // 115200 8E1

        before = got_count;
        model_send(8'h3C, 2, 1'b1, bit_ns);  #(2 * bit_ns);
        check(got_count == before + 1 && got_perr && !got_ferr, "parity error flagged");
        $display("  wrong parity bit      -> rx_perr = %b", got_perr);

        before = got_count;
        model_send(8'h3C, 1, 1'b0, bit_ns);  #(4 * bit_ns);
        check(got_count >= before + 1 && got_ferr, "framing error flagged");
        $display("  stop bit low          -> rx_ferr = %b", got_ferr);
        #(12 * bit_ns);

        before = got_count;
        rxd = 0; #(25 * bit_ns); rxd = 1; #(3 * bit_ns);        // break: low for 25 bit times
        check(got_count > before && got_break, "break flagged");
        $display("  line low 25 bit times -> rx_break = %b (%0d break frames)", got_break, got_count - before);
        #(12 * bit_ns);

        before = got_count;
        rxd = 0; #(bit_ns / 4); rxd = 1; #(14 * bit_ns);       // glitch: quarter of a bit
        check(got_count == before, "start-bit glitch rejected");
        $display("  quarter-bit glitch    -> frames received = %0d (expected 0)", got_count - before);

        before = got_count;
        model_send(8'hC5, 1, 1'b1, bit_ns);  #(2 * bit_ns);
        check(got_count == before + 1 && got_data == 8'hC5 && !got_perr && !got_ferr,
              "normal reception after the errors");

        // overrun: consumer stops reading, 8-deep FIFO, send 11 frames
        check(!rx_overrun, "overrun flag clear before the test");
        rx_ready = 0;
        for (i = 0; i < 11; i = i + 1) model_send(8'h10 + i, 1, 1'b1, bit_ns);
        #(2 * bit_ns);
        check(rx_overrun, "overrun flagged");
        $display("  11 frames, no reader  -> rx_overrun = %b", rx_overrun);
        before = got_count;  rx_ready = 1;
        repeat (20) @(posedge clk);
        check(got_count == before + 8 && got_data == 8'h17, "first 8 frames kept, later ones dropped");
        @(posedge clk); err_clr <= 1; @(posedge clk); err_clr <= 0; @(posedge clk);
        check(!rx_overrun, "err_clr clears the flag");

        // transmit overflow: host ignores tx_ready
        check(!tx_overflow, "tx_overflow clear before the test");
        for (i = 0; i < 12; i = i + 1) begin
            @(posedge clk); tx_data <= 8'h40 + i; tx_valid <= 1;
        end
        @(posedge clk); tx_valid <= 0;
        // tx_valid without tx_ready is ignored by the port, so nothing is lost:
        repeat (4) @(posedge clk);
        check(!tx_overflow, "port never writes a full TX FIFO");
        $display("  host ignores tx_ready -> tx_overflow = %b (port gates the write)", tx_overflow);
        while (!tx_idle) @(posedge clk);
        #(3 * bit_ns);

        if (errors == 0) $display("\n*** tb_uart_port PASS: %0d checks, 0 errors ***\n", checks);
        else             $display("\n*** tb_uart_port FAIL: %0d errors in %0d checks ***\n", errors, checks);
        $finish;
    end

    initial begin #400_000_000; $display("TIMEOUT"); $finish; end
endmodule
