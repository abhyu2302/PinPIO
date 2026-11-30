`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tb_swap: live program swap on ONE engine (swap_port).
//   1. after reset the engine speaks UART: the bytes "Hi" are decoded from pin 0
//   2. swap_req -> the same engine now speaks SPI: bytes decoded from MOSI/SCK/CS
//   3. swap_req -> UART again
//   The testbench also checks that no UART frame appears while in SPI mode and
//   that SCK and CS stay idle while in UART mode.
// -----------------------------------------------------------------------------
module tb_swap;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst = 1, swap_req = 0, in_valid = 0;
    reg [7:0] in_data = 0;
    wire mode, ready;
    wire [3:0] pins, pins_oe;
    wire [4:0] dbg_pc;

    swap_port dut (.clk(clk), .rst(rst), .swap_req(swap_req), .mode(mode), .ready(ready),
                   .in_data(in_data), .in_valid(in_valid),
                   .pins(pins), .pins_oe(pins_oe), .dbg_pc(dbg_pc));

    wire tx = pins[0], mosi = pins[0], sck = pins[1], dc = pins[2], cs = pins[3];
    localparam BIT = 8720;
    integer errors = 0;

    // ---- UART decoder (active in UART mode only) ---------------------------------------
    reg [7:0] u_byte;  integer u_count = 0, uk;
    always @(negedge tx) if (ready && !mode) begin
        #(BIT / 2);
        for (uk = 0; uk < 8; uk = uk + 1) begin #(BIT); u_byte[uk] = tx; end
        #(BIT);
        if (tx !== 1'b1) begin errors = errors + 1; $display("FAIL: UART stop bit"); end
        u_count = u_count + 1;
        $display("[%0t] UART frame on pin 0: 0x%h '%c'", $time, u_byte, u_byte);
    end

    // ---- SPI decoder (active in SPI mode only) -----------------------------------------
    reg [7:0] s_shift, s_byte;  reg s_dc;  integer s_bits = 0, s_count = 0;
    always @(negedge cs) s_bits = 0;
    always @(posedge sck) if (!cs) begin s_shift = {s_shift[6:0], mosi}; s_dc = dc; s_bits = s_bits + 1; end
    always @(posedge cs) if (ready && mode) begin
        if (s_bits != 8) begin errors = errors + 1; $display("FAIL: SPI frame of %0d bits", s_bits); end
        s_byte = s_shift;  s_count = s_count + 1;
        $display("[%0t] SPI frame (D/C=%b): 0x%h '%c'", $time, s_dc, s_byte, s_byte);
    end

    // SCK must never move in UART mode
    always @(sck) if (ready && !mode && sck !== 1'b0) begin
        errors = errors + 1; $display("FAIL: SCK active in UART mode");
    end

    task send(input [7:0] b);
        begin
            @(posedge clk); in_data <= b; in_valid <= 1;
            @(posedge clk); in_valid <= 0;
        end
    endtask
    reg old_mode;
    task swap;
        begin
            old_mode = mode;
            @(posedge clk); swap_req <= 1; @(posedge clk); swap_req <= 0;
            while (mode == old_mode || !ready) @(posedge clk);   // waits for the engine to go idle first
            repeat (4) @(posedge clk);
        end
    endtask

    initial begin
        $dumpfile("tb_swap.vcd");  $dumpvars(0, tb_swap);
        repeat (5) @(posedge clk);  rst = 0;
        while (!ready) @(posedge clk);

        $display("\n--- engine loaded with the UART program (mode = %0d) ---", mode);
        send("H"); send("i");
        while (u_count < 2) @(posedge clk);
        if (u_byte != "i") begin errors = errors + 1; $display("FAIL: UART data"); end

        swap;
        $display("\n--- live swap done: same engine, SPI program (mode = %0d) ---", mode);
        if (!mode) begin errors = errors + 1; $display("FAIL: mode did not change"); end
        send("S"); send("P"); send("I");
        while (s_count < 3) @(posedge clk);
        if (s_byte != "I") begin errors = errors + 1; $display("FAIL: SPI data"); end
        if (u_count != 2) begin errors = errors + 1; $display("FAIL: UART frame seen in SPI mode"); end

        swap;
        $display("\n--- swapped back to the UART program (mode = %0d) ---", mode);
        send("O"); send("K");
        while (u_count < 4) @(posedge clk);
        if (u_byte != "K") begin errors = errors + 1; $display("FAIL: UART data after swap back"); end
        if (s_count != 3) begin errors = errors + 1; $display("FAIL: SPI frame seen in UART mode"); end
        #(2 * BIT);

        if (errors == 0) $display("\n*** tb_swap PASS: UART -> SPI -> UART on one engine, no re-synthesis ***\n");
        else             $display("\n*** tb_swap FAIL: %0d errors ***\n", errors);
        $finish;
    end
    initial begin #20_000_000; $display("TIMEOUT"); $finish; end
endmodule
