`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tb_flags: FIFO depth and the three sticky error flags of pio_engine.
//   - the FIFOs are 8 words deep by default (FIFO_ABITS = 3)
//   - tx_overflow  : the host writes a 9th word into the full TX FIFO
//   - tx_underflow : PULL (no-block) executes while the TX FIFO is empty
//   - rx_overrun   : PUSH (no-block) executes while the RX FIFO is full
//   - err_clr clears all three
// -----------------------------------------------------------------------------
module tb_flags;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst = 1, en = 0, imem_we = 0, txf_wr = 0, rxf_rd = 0, err_clr = 0;
    reg [4:0] imem_addr = 0, wrap_top = 0;
    reg [15:0] imem_wdata = 0;
    reg [31:0] txf_wdata = 0;
    wire txf_full, txf_empty, rxf_empty, rxf_full, rx_overrun, tx_underflow, tx_overflow;
    wire [31:0] rxf_rdata;
    wire [4:0] pc;

    pio_engine dut (
        .clk(clk), .rst(rst), .en(en),
        .clkdiv(16'd2), .wrap_bottom(5'd0), .wrap_top(wrap_top),
        .out_base(3'd0), .out_count(4'd1), .set_base(3'd0), .set_count(3'd0),
        .in_base(3'd0), .side_base(3'd0), .jmp_pin(3'd0),
        .out_shift_right(1'b1), .in_shift_right(1'b1), .pull_thresh(6'd32),
        .pins_init(8'h00), .pindirs_init(8'h00),
        .imem_we(imem_we), .imem_addr(imem_addr), .imem_wdata(imem_wdata),
        .txf_wr(txf_wr), .txf_wdata(txf_wdata), .txf_full(txf_full), .txf_empty(txf_empty),
        .rxf_rd(rxf_rd), .rxf_rdata(rxf_rdata), .rxf_empty(rxf_empty), .rxf_full(rxf_full),
        .err_clr(err_clr), .rx_overrun(rx_overrun), .tx_underflow(tx_underflow), .tx_overflow(tx_overflow),
        .pins_in(8'h00), .pins_out(), .pins_oe(), .dbg_pc(pc), .dbg_tick());

    integer errors = 0, checks = 0, i, n;
    task check(input cond, input [8*56-1:0] what);
        begin
            checks = checks + 1;
            if (cond) $display("   ok    %0s", what);
            else begin errors = errors + 1; $display("   FAIL  %0s", what); end
        end
    endtask
    task load(input [4:0] a, input [15:0] w);
        begin @(posedge clk); imem_we <= 1; imem_addr <= a; imem_wdata <= w; @(posedge clk); imem_we <= 0; end
    endtask
    task clear_flags;
        begin @(posedge clk); err_clr <= 1; @(posedge clk); err_clr <= 0; @(posedge clk); end
    endtask

    initial begin
        repeat (4) @(posedge clk);  rst = 0;

        $display("\nF1  TX FIFO depth and tx_overflow (engine stopped, host writes 9 words)");
        n = 0;
        for (i = 0; i < 9; i = i + 1) begin
            @(posedge clk); if (!txf_full) n = n + 1;
            txf_wdata <= i; txf_wr <= 1;
            @(posedge clk); txf_wr <= 0;
            if (i == 7) begin @(posedge clk); check(txf_full && !tx_overflow, "full after 8 words, no overflow yet"); end
        end
        @(posedge clk);
        check(n == 8, "TX FIFO accepted exactly 8 words");
        check(tx_overflow, "9th write sets tx_overflow");
        clear_flags;
        check(!tx_overflow, "err_clr clears tx_overflow");

        $display("\nF2  tx_underflow: 'pull noblock' on an empty FIFO");
        load(0, 16'h8080);                       // pull noblock
        wrap_top = 0;
        @(posedge clk); en <= 1;
        repeat (30) @(posedge clk);              // 8 words are pulled, then the FIFO is empty
        check(txf_empty, "engine pulled all 8 words");
        check(tx_underflow, "next pull sets tx_underflow");
        @(posedge clk); en <= 0;
        clear_flags;

        $display("\nF3  RX FIFO depth and rx_overrun: 'push noblock' 10 times");
        load(0, 16'hC021);                       // set x, 1
        load(1, 16'h4028);                       // in x, 8      (ISR gets a non-zero value)
        load(2, 16'h8000);                       // push noblock
        load(3, 16'h0003);                       // jmp 3        (stop here)
        wrap_top = 3;
        for (i = 0; i < 10; i = i + 1) begin
            @(posedge clk); en <= 1;
            wait (pc == 5'd3); @(posedge clk); en <= 0; @(posedge clk);
            if (i == 7) check(rxf_full && !rx_overrun, "full after 8 pushes, no overrun yet");
        end
        check(rx_overrun, "9th push sets rx_overrun");
        n = 0;
        while (!rxf_empty) begin
            @(posedge clk); rxf_rd <= 1; @(posedge clk); rxf_rd <= 0; n = n + 1; @(posedge clk);
        end
        check(n == 8, "exactly 8 words were kept");
        clear_flags;
        check(!rx_overrun && !tx_underflow && !tx_overflow, "err_clr clears every flag");

        if (errors == 0) $display("\n*** tb_flags PASS: %0d checks, 0 errors ***\n", checks);
        else             $display("\n*** tb_flags FAIL: %0d of %0d checks failed ***\n", errors, checks);
        $finish;
    end
    initial begin #5_000_000; $display("TIMEOUT"); $finish; end
endmodule
