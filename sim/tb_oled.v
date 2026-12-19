`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tb_oled: oled_test_top against the SSD1306 model.
//   1. power-up order (VDD, display off, reset, charge pump, VBAT, 100 ms, display on)
//   2. every pixel of SCREEN_A, including the seconds counter on line 4
//   3. SW0 = 1: every pixel of SCREEN_B
//   4. SW1 = 1: SPI clock changed live to 1.25 MHz, SCREEN_B still correct
//   The picture is printed as # characters after each step.
// -----------------------------------------------------------------------------
module tb_oled;
    reg clk = 0;  always #5 clk = ~clk;
    reg [1:0] sw = 2'b00;
    wire cs, mosi, sck, dc, res, vbat, vdd;
    wire [3:0] led;

    // 1 "ms" = 1000 clocks so the 100 ms wait stays short
    oled_test_top #(.CLK_PER_MS(1000)) dut (
        .clk(clk), .sw(sw), .oled_cs(cs), .oled_mosi(mosi), .oled_sck(sck), .oled_dc(dc),
        .oled_res(res), .oled_vbat(vbat), .oled_vdd(vdd), .led(led));

    oled_model oled (.cs(cs), .sck(sck), .mosi(mosi), .dc(dc), .res(res), .vbat(vbat), .vdd(vdd));

    reg  [7:0] f_ch;  reg [2:0] f_col;  wire [7:0] f_bits;
    font_rom ref_font (.ch(f_ch), .col(f_col), .bits(f_bits));

    integer errors = 0, k, bad;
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
            if (bad != 0) begin
                errors = errors + 1;
                $display("  FAIL: line %0d is not \"%0s\" (%0d columns differ)", line, text, bad);
            end else $display("  line %0d shows \"%0s\"", line, text);
        end
    endtask

    // the counter digits as the design shows them right now
    wire [8*6-1:0] counter = {"t=", "0" + dut.d3, "0" + dut.d2, "0" + dut.d1, "0" + dut.d0};
    integer sck_rise, sck_period;
    always @(posedge sck) begin sck_period = $time - sck_rise; sck_rise = $time; end

    initial begin
        $dumpfile("tb_oled.vcd");  $dumpvars(0, tb_oled);
        wait (led[0] === 1'b1);
        #20_000;                                     // the last command byte (display on) is still in the SPI engine
        $display("\n1. power-up finished at %0t: %0d command bytes, %0d data bytes",
                 $time, oled.n_cmd, oled.n_data);
        if (oled.order_errors != 0) errors = errors + oled.order_errors;
        if (!oled.display_on) begin errors = errors + 1; $display("  FAIL: display not on"); end
        if (oled.t_on - oled.t_vbat < 1_000_000) begin
            errors = errors + 1; $display("  FAIL: display on less than 100 ms after VBAT");
        end
        #2_500_000;                                  // two complete redraws

        $display("\n2. SCREEN_A (SW0 = 0), SCK period %0d ns", sck_period);
        if (sck_period != 200) begin errors = errors + 1; $display("  FAIL: SCK not 5 MHz"); end
        expect_line(0, "PinPIO OLED test     ");
        expect_line(1, "Hello from PinPIO!   ");
        expect_line(2, "SPI engine at work   ");
        expect_line(3, {"ZedBoard       ", counter});
        oled.show;

        $display("\n3. SW0 = 1: SCREEN_B");
        sw[0] = 1;  #2_500_000;
        expect_line(0, "Screen B             ");
        expect_line(1, "Protocol = program   ");
        expect_line(2, "Same engine, no IP   ");
        expect_line(3, {"SW0 to switch  ", counter});

        $display("\n4. SW1 = 1: SPI clock changed live");
        sw[1] = 1;  #6_000_000;
        $display("  SCK period now %0d ns", sck_period);
        if (sck_period != 800) begin errors = errors + 1; $display("  FAIL: SCK not 1.25 MHz"); end
        expect_line(1, "Protocol = program   ");
        expect_line(3, {"SW0 to switch  ", counter});
        oled.show;

        if (errors == 0) $display("\n*** tb_oled PASS: power-up order correct, both screens match pixel for pixel ***\n");
        else             $display("\n*** tb_oled FAIL: %0d errors ***\n", errors);
        $finish;
    end
    initial begin #80_000_000; $display("TIMEOUT"); $finish; end
endmodule
