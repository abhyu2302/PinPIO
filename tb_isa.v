`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tb_isa: instruction-level test of pio_engine against docs/ISA_spec.md.
// Each test loads a short program, lets it run to a parking "jmp self", and
// checks registers, pins and FIFOs. Together the tests cover all 8 opcodes,
// all 8 JMP conditions, both shift directions, delay, side-set, stall and wrap.
// Prints one line per check and a final PASS / FAIL.
// -----------------------------------------------------------------------------
module tb_isa;
    reg clk = 0;  always #5 clk = ~clk;              // 100 MHz
    reg rst = 1, en = 0;

    // ---- configuration (changed per test) ------------------------------------------
    reg [15:0] clkdiv;
    reg [4:0]  wrap_bottom, wrap_top;
    reg [2:0]  out_base, set_base, set_count, in_base, side_base, jmp_pin;
    reg [3:0]  out_count;
    reg        out_shift_right, in_shift_right;
    reg [7:0]  pins_init, pindirs_init, pins_in;

    reg         imem_we = 0;
    reg  [4:0]  imem_addr = 0;
    reg  [15:0] imem_wdata = 0;
    reg         txf_wr = 0, rxf_rd = 0;
    reg  [31:0] txf_wdata = 0;
    wire        txf_full, rxf_empty;
    wire [31:0] rxf_rdata;
    wire [7:0]  pins_out, pins_oe;
    wire [4:0]  dbg_pc;
    wire        dbg_tick;

    pio_engine #(.FIFO_ABITS(2)) dut (      // 4-deep FIFOs for the T7 / T8 full tests
        .clk(clk), .rst(rst), .en(en),
        .clkdiv(clkdiv), .wrap_bottom(wrap_bottom), .wrap_top(wrap_top),
        .out_base(out_base), .out_count(out_count), .set_base(set_base), .set_count(set_count),
        .in_base(in_base), .side_base(side_base), .jmp_pin(jmp_pin),
        .out_shift_right(out_shift_right), .in_shift_right(in_shift_right), .pull_thresh(6'd32),
        .pins_init(pins_init), .pindirs_init(pindirs_init),
        .imem_we(imem_we), .imem_addr(imem_addr), .imem_wdata(imem_wdata),
        .txf_wr(txf_wr), .txf_wdata(txf_wdata), .txf_full(txf_full),
        .err_clr(1'b0), .rxf_rd(rxf_rd), .rxf_rdata(rxf_rdata), .rxf_empty(rxf_empty),
        .pins_in(pins_in), .pins_out(pins_out), .pins_oe(pins_oe),
        .dbg_pc(dbg_pc), .dbg_tick(dbg_tick));

    // ---- a tiny assembler: one function per instruction ---------------------------------
    localparam X = 3'd1, Y = 3'd2, PINS = 3'd0, NULL = 3'd3, PINDIRS = 3'd4;
    localparam M_ISR_D = 3'd3, M_OSR_D = 3'd4;           // MOV destinations
    localparam M_ISR_S = 3'd4, M_OSR_S = 3'd5;           // MOV sources
    localparam ALWAYS = 3'd0, NOT_X = 3'd1, X_DEC = 3'd2, NOT_Y = 3'd3,
               Y_DEC = 3'd4, X_NE_Y = 3'd5, PIN = 3'd6, NOT_OSRE = 3'd7;
    localparam NONE = 2'd0, INVERT = 2'd1, REVERSE = 2'd2;

    function [15:0] JMP (input [2:0] cond, input [4:0] addr);  JMP  = {3'b000, 5'd0, cond, addr};        endfunction
    function [15:0] WAIT(input pol, input [2:0] pin);           WAIT = {3'b001, 5'd0, pol, 4'd0, pin};     endfunction
    function [15:0] IN  (input [2:0] src, input [4:0] n);       IN   = {3'b010, 5'd0, src, n};             endfunction
    function [15:0] OUT (input [2:0] dst, input [4:0] n);       OUT  = {3'b011, 5'd0, dst, n};             endfunction
    function [15:0] PUSH(input block);                          PUSH = {3'b100, 5'd0, 2'b00, block, 5'd0}; endfunction
    function [15:0] PULL(input block);                          PULL = {3'b100, 5'd0, 2'b10, block, 5'd0}; endfunction
    function [15:0] MOV (input [2:0] dst, input [1:0] op, input [2:0] src);
                                                                MOV  = {3'b101, 5'd0, dst, op, src};       endfunction
    function [15:0] SET (input [2:0] dst, input [4:0] val);     SET  = {3'b110, 5'd0, dst, val};           endfunction
    function [15:0] NOP (input dummy);                          NOP  = 16'hE000;                           endfunction
    function [15:0] SIDE (input [15:0] i, input val);           SIDE  = i | 16'h1000 | (val << 11);        endfunction
    function [15:0] DELAY(input [15:0] i, input [2:0] d);       DELAY = i | (d << 8);                      endfunction

    // ---- helpers --------------------------------------------------------------------
    reg [15:0] prog [0:31];
    integer errors = 0, checks = 0;

    task defaults;
        begin
            clkdiv = 1; wrap_bottom = 0; wrap_top = 31;
            out_base = 0; out_count = 1; set_base = 0; set_count = 1;
            in_base = 0; side_base = 0; jmp_pin = 0;
            out_shift_right = 1; in_shift_right = 0;
            pins_init = 0; pindirs_init = 0; pins_in = 0;
        end
    endtask

    task start(input integer n);                 // reset, load n words, enable
        integer a;
        begin
            @(posedge clk); en <= 0; rst <= 1;
            repeat (2) @(posedge clk);
            rst <= 0;
            for (a = 0; a < n; a = a + 1) begin
                @(posedge clk);
                imem_we <= 1; imem_addr <= a; imem_wdata <= prog[a];
            end
            @(posedge clk) imem_we <= 0;
            repeat (3) @(posedge clk);           // let the input synchroniser settle
            en <= 1;
        end
    endtask

    task run(input integer n);  begin repeat (n) @(posedge clk); #1; end  endtask

    task chk(input [8*28-1:0] name, input [31:0] got, input [31:0] exp);
        begin
            checks = checks + 1;
            if (got !== exp) begin
                errors = errors + 1;
                $display("   FAIL  %0s: got %h, expected %h", name, got, exp);
            end else
                $display("   ok    %0s = %h", name, got);
        end
    endtask

    task tx_push(input [31:0] w);
        begin
            @(posedge clk); txf_wr <= 1; txf_wdata <= w;
            @(posedge clk); txf_wr <= 0;
        end
    endtask

    task rx_pop(input [8*28-1:0] name, input [31:0] exp);
        begin
            chk("rx fifo has data", {31'd0, ~rxf_empty}, 32'd1);
            chk(name, rxf_rdata, exp);
            @(posedge clk); rxf_rd <= 1;
            @(posedge clk); rxf_rd <= 0;
            #1;
        end
    endtask

    realtime t1, t2, t3;
    integer i;

    initial begin
        $dumpfile("tb_isa.vcd");
        $dumpvars(0, tb_isa);
        defaults;

        // ================================================================== T1
        $display("\nT1  SET and MOV (copy, invert, bit-reverse, pins, pin directions)");
        defaults; set_count = 2; out_count = 4;
        prog[0] = SET(X, 21);
        prog[1] = SET(Y, 9);
        prog[2] = MOV(M_ISR_D, NONE,    X);
        prog[3] = MOV(M_OSR_D, INVERT,  Y);
        prog[4] = MOV(X,       REVERSE, Y);
        prog[5] = SET(PINDIRS, 3);
        prog[6] = MOV(PINS,    NONE,    Y);
        prog[7] = JMP(ALWAYS, 7);
        start(8);  run(30);
        chk("x = bit-reverse(9)", dut.x, 32'h9000_0000);
        chk("y", dut.y, 32'd9);
        chk("isr = x", dut.isr, 32'd21);
        chk("osr = ~y", dut.osr, 32'hFFFF_FFF6);
        chk("isr count cleared", dut.isr_cnt, 0);
        chk("osr count cleared", dut.osr_cnt, 0);
        chk("pin directions [1:0]", pins_oe[1:0], 3);
        chk("pins [3:0] = y", pins_out[3:0], 9);
        chk("pc parked", dbg_pc, 7);

        // ================================================================== T2
        $display("\nT2  JMP conditions: !x, x!=y");
        defaults; set_count = 2;
        prog[0]  = SET(X, 0);
        prog[1]  = JMP(NOT_X, 3);        // taken
        prog[2]  = SET(Y, 31);           // must be skipped
        prog[3]  = SET(X, 5);
        prog[4]  = JMP(NOT_X, 7);        // not taken
        prog[5]  = SET(PINS, 1);         // marker A
        prog[6]  = JMP(X_NE_Y, 8);       // 5 != 0: taken
        prog[7]  = SET(Y, 30);           // must be skipped
        prog[8]  = SET(Y, 5);
        prog[9]  = JMP(X_NE_Y, 11);      // equal: not taken
        prog[10] = SET(PINS, 3);         // marker B
        prog[11] = JMP(ALWAYS, 11);
        start(12);  run(30);
        chk("x", dut.x, 5);
        chk("y (poison skipped)", dut.y, 5);
        chk("marker pins", pins_out[1:0], 3);
        chk("pc parked", dbg_pc, 11);

        $display("\nT3  JMP conditions: x--, y--, !y, pin, !osre; non-blocking PULL");
        defaults; jmp_pin = 4; pins_in = 8'h10;
        prog[0]  = SET(Y, 2);
        prog[1]  = JMP(Y_DEC, 1);        // loops twice, leaves y = FFFFFFFF
        prog[2]  = JMP(NOT_Y, 4);        // y != 0: not taken
        prog[3]  = SET(X, 7);            // marker
        prog[4]  = JMP(PIN, 6);          // pin 4 is high: taken
        prog[5]  = SET(X, 31);           // must be skipped
        prog[6]  = JMP(NOT_OSRE, 8);     // OSR empty after reset: not taken
        prog[7]  = SET(PINS, 1);         // marker
        prog[8]  = PULL(1'b0);           // non-blocking, FIFO empty: OSR <- X
        prog[9]  = JMP(NOT_OSRE, 11);    // OSR now full: taken
        prog[10] = SET(X, 30);           // must be skipped
        prog[11] = JMP(ALWAYS, 11);
        start(12);  run(30);
        chk("x (poison skipped)", dut.x, 7);
        chk("y after y-- loop", dut.y, 32'hFFFF_FFFF);
        chk("marker pin", pins_out[0], 1);
        chk("osr = x (pull noblock)", dut.osr, 7);
        chk("pc parked", dbg_pc, 11);

        defaults;
        prog[0] = SET(X, 3);
        prog[1] = JMP(X_DEC, 1);
        prog[2] = JMP(ALWAYS, 2);
        start(3);  run(20);
        chk("x after x-- loop", dut.x, 32'hFFFF_FFFF);
        chk("pc parked", dbg_pc, 2);

        // ================================================================== T4
        $display("\nT4  PULL (blocking stall), OUT to x/y/null/pindirs/pins, IN from x/y/null, PUSH");
        defaults; out_count = 2;         // OUT takes LSBs first, IN inserts at LSB end
        prog[0]  = PULL(1'b1);
        prog[1]  = OUT(X, 8);
        prog[2]  = OUT(Y, 4);
        prog[3]  = OUT(NULL, 4);
        prog[4]  = IN(X, 8);
        prog[5]  = IN(Y, 4);
        prog[6]  = IN(NULL, 4);
        prog[7]  = PUSH(1'b1);
        prog[8]  = OUT(PINDIRS, 2);
        prog[9]  = OUT(PINS, 2);
        prog[10] = JMP(ALWAYS, 10);
        start(11);  run(20);
        chk("stalled on empty TX fifo", dbg_pc, 0);
        tx_push(32'hDEAD_BEEF);  run(30);
        chk("x = low 8 bits", dut.x, 32'hEF);
        chk("y = next 4 bits", dut.y, 32'hE);
        chk("osr remainder", dut.osr, 32'h0000_0DEA);
        chk("osr shift count", dut.osr_cnt, 20);
        chk("pin directions [1:0]", pins_oe[1:0], 2'b01);
        chk("pins [1:0]", pins_out[1:0], 2'b11);
        rx_pop("pushed isr word", 32'h0000_EFE0);
        chk("rx fifo empty again", rxf_empty, 1);
        chk("pc parked", dbg_pc, 10);

        $display("\nT5  Opposite shift directions; IN from pins with in_base");
        defaults; out_shift_right = 0; in_shift_right = 1; in_base = 2; pins_in = 8'b0110_1100;
        prog[0] = PULL(1'b1);
        prog[1] = OUT(X, 8);             // MSBs first
        prog[2] = IN(X, 8);              // inserted at MSB end
        prog[3] = IN(PINS, 4);           // pins 5..2 = 1011
        prog[4] = PUSH(1'b1);
        prog[5] = JMP(ALWAYS, 5);
        start(6);  tx_push(32'hDEAD_BEEF);  run(30);
        chk("x = top 8 bits", dut.x, 32'hDE);
        chk("osr shifted left", dut.osr, 32'hADBE_EF00);
        rx_pop("pushed isr word", 32'hBDE0_0000);

        // ================================================================== T6
        $display("\nT6  WAIT stall, side-set during stall, delay, wrap (clkdiv = 4)");
        defaults; clkdiv = 4; wrap_bottom = 1; wrap_top = 3; side_base = 1;
        prog[0] = SET(X, 31);                          // below wrap_bottom: never runs
        prog[1] = SIDE(WAIT(1'b1, 3), 1'b1);           // stall until pin 3 high
        prog[2] = DELAY(SET(PINS, 1), 4);              // pin 0 high for 1 + 4 ticks
        prog[3] = SET(PINS, 0);                        // low, then wrap to 1
        start(4);  run(60);
        chk("stalled at wait", dbg_pc, 1);
        chk("side-set applied in stall", pins_out[1], 1);
        chk("pin 0 still low", pins_out[0], 0);
        chk("address 0 never executed", dut.x, 0);
        pins_in = 8'h08;
        @(posedge pins_out[0]); t1 = $realtime;
        @(negedge pins_out[0]); t2 = $realtime;
        @(posedge pins_out[0]); t3 = $realtime;
        chk("high time ns (5 ticks)", t2 - t1, 200);
        chk("low time ns (2 ticks)",  t3 - t2, 80);

        // ================================================================== T7
        $display("\nT7  PUSH non-blocking: 7 pushes into a 4-deep FIFO, last 3 dropped");
        defaults;
        prog[0] = SET(Y, 6);
        prog[1] = MOV(M_ISR_D, NONE, Y);
        prog[2] = PUSH(1'b0);
        prog[3] = JMP(Y_DEC, 1);
        prog[4] = JMP(ALWAYS, 4);
        start(5);  run(60);
        chk("pc parked", dbg_pc, 4);
        rx_pop("word 0", 6);  rx_pop("word 1", 5);  rx_pop("word 2", 4);  rx_pop("word 3", 3);
        chk("rx fifo empty (3 dropped)", rxf_empty, 1);

        $display("\nT8  PUSH blocking: engine stalls when full and loses nothing");
        prog[2] = PUSH(1'b1);
        start(5);  run(60);
        chk("stalled at push", dbg_pc, 2);
        for (i = 6; i >= 0; i = i - 1) begin
            rx_pop("word", i);
            run(8);
        end
        chk("rx fifo empty", rxf_empty, 1);
        chk("pc parked", dbg_pc, 4);

        // ================================================================== T9
        $display("\nT9  NOP with delay; disable returns the engine to its reset state");
        defaults; pins_init = 8'hA5; pindirs_init = 8'h0F; wrap_bottom = 2;
        prog[2] = SET(X, 17);
        prog[3] = DELAY(NOP(1'b0), 7);
        prog[4] = SET(Y, 4);
        prog[5] = JMP(ALWAYS, 5);
        start(6);  run(4);
        chk("x set", dut.x, 17);
        chk("y not yet set (nop delay)", dut.y, 0);
        run(12);
        chk("y set after delay", dut.y, 4);
        @(posedge clk) en <= 0;  run(2);
        chk("x cleared", dut.x, 0);
        chk("y cleared", dut.y, 0);
        chk("pc = wrap_bottom", dbg_pc, 2);
        chk("pins = pins_init", pins_out, 8'hA5);
        chk("directions = pindirs_init", pins_oe, 8'h0F);

        // ================================================================== result
        if (errors == 0) $display("\n*** tb_isa PASS: %0d checks, 0 errors ***\n", checks);
        else             $display("\n*** tb_isa FAIL: %0d of %0d checks failed ***\n", errors, checks);
        $finish;
    end

    initial begin #2_000_000; $display("TIMEOUT"); $finish; end
endmodule
