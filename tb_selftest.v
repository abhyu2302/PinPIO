`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tb_selftest: selftest_top as you would use it on the board.
//   For each of the 4 formats (BTNR) and both loopbacks (BTNL: internal, then an
//   external "jumper wire" modelled in this file): set the switches, press BTNC
//   (UART) and BTNU (SPI), check the LEDs. Finally removes the wire: the test
//   must report "no answer" (LD1) instead of a false pass.
// -----------------------------------------------------------------------------
module tb_selftest;
    reg clk = 0;  always #5 clk = ~clk;
    reg [7:0] sw = 0;
    reg btnc = 0, btnu = 0, btnl = 0, btnr = 0, btnd = 0;
    reg wire_on = 0;                               // the jumper wires
    wire ja_tx, jb_cs, jb_mosi, jb_sck;
    wire [7:0] led;
    wire ja_rx   = wire_on ? ja_tx   : 1'b1;       // pull-up when no wire
    wire jb_miso = wire_on ? jb_mosi : 1'b0;       // pull-down when no wire

    selftest_top #(.CLK_PER_MS(100), .TIMEOUT_CLKS(200_000)) dut (
        .clk(clk), .sw(sw), .btnc(btnc), .btnu(btnu), .btnl(btnl), .btnr(btnr), .btnd(btnd),
        .ja_tx(ja_tx), .ja_rx(ja_rx), .jb_cs(jb_cs), .jb_mosi(jb_mosi), .jb_miso(jb_miso),
        .jb_sck(jb_sck), .led(led));

    integer errors = 0, checks = 0;
    task check(input cond, input [8*48-1:0] what);
        begin
            checks = checks + 1;
            if (!cond) begin errors = errors + 1; $display("  FAIL: %0s (LEDs %b)", what, led); end
        end
    endtask

    // press a button: held 2 "ms" (10 ms debounce is 1 ms here)
    task press(input integer b);
        begin
            case (b) 0: btnc = 1; 1: btnu = 1; 2: btnl = 1; 3: btnr = 1; default: btnd = 1; endcase
            #2_000_000;
            btnc = 0; btnu = 0; btnl = 0; btnr = 0; btnd = 0;
            #2_000_000;
        end
    endtask

    task run(input integer b, input [7:0] v, input expect_pass);
        begin
            sw = v;  press(b);
            #3_000_000;                                // longer than one 9600-baud frame and the timeout
            check(led == (expect_pass ? v : 8'h00), "received byte on the LEDs");
            press(4);                                  // status view
            check(led[0] == expect_pass && led[1] == !expect_pass, "pass / fail LED");
            check(led[2] == (b == 1), "LD2 = SPI");
            press(4);                                  // back to the data view
        end
    endtask

    integer f, l;
    initial begin
        #200_000;
        for (l = 0; l < 2; l = l + 1) begin
            for (f = 0; f < 4; f = f + 1) begin
                run(0, 8'hA5 ^ f, 1);
                run(1, 8'h3C ^ f, 1);
                $display("format %0d, %0s loopback: UART and SPI ok (errors so far %0d)",
                         f, l ? "external (wire)" : "internal", errors);
                press(3);                              // BTNR: next format
            end
            if (l == 0) begin press(2); wire_on = 1; end   // BTNL: external loopback, plug the wires
        end
        press(4);
        check(led[3] == 1'b1, "LD3 = external loopback");
        press(4);
        wire_on = 0;                                   // pull the wires out
        run(0, 8'h77, 0);
        run(1, 8'h77, 0);
        $display("wires removed: both tests report 'no answer' (LD1)");
        if (errors == 0) $display("\n*** tb_selftest PASS: %0d checks, 0 errors ***\n", checks);
        else             $display("\n*** tb_selftest FAIL: %0d errors in %0d checks ***\n", errors, checks);
        $finish;
    end
    initial begin #2_000_000_000; $display("TIMEOUT"); $finish; end
endmodule
