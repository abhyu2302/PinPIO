`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tb_kypd (v7): the keypad path on its own.
//   pmod_port in mode 2 (keypad scan program) + kypd_ctrl + kypd_model.
//   1. kpd_prog matches programs/kpd_scan.mem word for word
//   2. a held key appears as the right 0 bit in the scan snapshot
//   3. all 16 keys decode to the right character
//   4. line editing: append, E deletes, 17th character ignored, F sends
//   5. a bounce shorter than the debounce time is ignored
// -----------------------------------------------------------------------------
module tb_kypd;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst = 1;

    tri1 [7:0] hdr;                    // the Pmod pins, pulled up like on the board
    wire [7:0] hout, hoe;
    wire [3:0] row_low;
    genvar g;
    generate for (g = 0; g < 8; g = g + 1) begin : g_pins
        assign hdr[g] = hoe[g] ? hout[g] : 1'bz;
    end endgenerate
    generate for (g = 0; g < 4; g = g + 1) begin : g_rows
        assign hdr[4 + g] = row_low[g] ? 1'b0 : 1'bz;
    end endgenerate

    wire [15:0] scan;  wire scan_valid, ready;
    pmod_port #(.KPD_DIV(250)) port (
        .clk(clk), .rst(rst), .mode(2'd2), .ready(ready), .mode_q(),
        .u_clkdiv(16'd109), .u_par_en(1'b0), .u_par_odd(1'b0), .u_stop2(1'b0), .u_apply(1'b0),
        .u_tx_data(8'd0), .u_tx_valid(1'b0), .u_tx_ready(), .u_tx_idle(),
        .u_rx_data(), .u_rx_valid(), .u_rx_perr(), .u_rx_ferr(), .u_rx_overrun(), .u_tx_overflow(),
        .esp_en(1'b0),
        .s_data(8'd0), .s_dc(1'b0), .s_valid(1'b0), .s_ready(), .s_idle(),
        .oled_res(1'b0), .oled_vbat(1'b1), .oled_vdd(1'b1), .s_mode(2'd0), .s_apply(1'b0),
        .k_scan(scan), .k_valid(scan_valid),
        .hdr_out(hout), .hdr_oe(hoe), .hdr_in(hdr));

    kypd_model kpd (.col(hdr[3:0]), .row_low(row_low));

    reg send_done = 0, send_ok = 0;
    wire key_send, key_toggle;
    wire [127:0] key_line;  wire [4:0] key_len;  wire [1:0] key_note;  wire [7:0] last_key;
    kypd_ctrl #(.CLK_PER_MS(1000)) ctrl (
        .clk(clk), .rst(rst), .scan(scan), .scan_valid(scan_valid),
        .link_up(1'b1), .key_send(key_send), .send_busy(1'b0),
        .send_done(send_done), .send_ok(send_ok),
        .key_line(key_line), .key_len(key_len), .key_note(key_note),
        .last_key(last_key), .key_toggle(key_toggle));

    integer errors = 0, checks = 0;
    task check(input cond, input [8*60-1:0] what);
        begin
            checks = checks + 1;
            if (!cond) begin errors = errors + 1; $display("  FAIL: %0s  (t=%0t)", what, $time); end
        end
    endtask

    // 1 ms hold, 1 ms gap: one scan is 44 ticks x 250 clocks = 110 us
    task key(input [7:0] c);  kpd.tap(c, 1_000_000, 1_000_000);  endtask

    // ---- 1. program vs listing ----
    reg [15:0] mem [0:8];
    wire [15:0] w;  reg [4:0] a;
    kpd_prog prog (.addr(a), .word(w), .len());

    integer i, sends = 0;
    reg [8*16-1:0] keys = "123A456B789C0FED";
    always @(posedge key_send) sends = sends + 1;

    initial begin
        $readmemh("kpd_scan.mem", mem);
        for (i = 0; i < 9; i = i + 1) begin
            a = i;  #1;
            check(w === mem[i], "kpd_prog word = kpd_scan.mem word");
        end

        #100;  rst = 0;
        wait (ready);

        // ---- 2. snapshot of one held key ----
        kpd.key = "6";  #600_000;
        check(scan == 16'hFFBF, "key 6 = bit 6 low in the snapshot");
        $display("  key 6 held: snapshot %h", scan);
        kpd.key = 8'd0;  #600_000;
        check(scan == 16'hFFFF, "no key: all ones");
        check(key_len == 1 && key_line[7:0] == "6", "holding 6 typed one 6");
        key("E");

        // ---- 3. every key ----
        for (i = 15; i >= 0; i = i - 1) begin
            if (keys[8*i +: 8] != "E" && keys[8*i +: 8] != "F") begin
                key(keys[8*i +: 8]);
                check(last_key == keys[8*i +: 8], "key decoded");
            end
        end
        key("E");  check(last_key == "E", "key E decoded");
        $display("  16 keys pressed, line holds %0d characters", key_len);
        check(key_len == 13, "14 characters typed, E deleted one (F not pressed)");

        // ---- 4. editing ----
        key("7");  key("8");  key("9");
        check(key_len == 16, "line full at 16");
        key("1");
        check(key_len == 16 && key_line[8*15 +: 8] == "9", "17th character ignored");
        repeat (16) key("E");
        check(key_len == 0, "E deletes down to empty");
        key("E");  check(key_len == 0, "E on an empty line does nothing");
        key("F");  check(sends == 0, "F on an empty line sends nothing");
        key("4");  key("2");
        key("F");
        check(sends == 1, "F asks esp_link to send");
        send_ok = 1;  send_done = 1;  @(posedge clk);  #1 send_done = 0;  @(posedge clk);  #1;
        check(key_len == 0 && key_note == 2'd1, "line cleared, note 'sent'");

        // ---- 5. a bounce of 150 us (about one scan) is not a key ----
        i = key_toggle;
        kpd.key = "5";  #150_000;  kpd.key = 8'd0;  #1_000_000;
        check(key_toggle == i, "short bounce ignored");

        if (errors == 0) $display("\n*** tb_kypd PASS: %0d checks, 0 errors ***\n", checks);
        else             $display("\n*** tb_kypd FAIL: %0d errors in %0d checks ***\n", errors, checks);
        $finish;
    end
    initial begin #200_000_000; $display("TIMEOUT"); $finish; end
endmodule
