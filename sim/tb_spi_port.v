`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tb_spi_port: spi_port against an SPI slave model, all four SPI modes.
//   Part 1  transmit program (with D/C): the slave samples MOSI on the edge that
//           the mode defines, checks the idle SCK level, the D/C line, CS framing
//           and the SCK period.
//   Part 2  full-duplex program: the slave also drives MISO, changing it on the
//           opposite edge; the port must return exactly what the slave sent.
//   The mode is changed live with cfg_apply.
// -----------------------------------------------------------------------------
module tb_spi_port;
    reg clk = 0;  always #5 clk = ~clk;
    reg rst = 1;

    reg  [15:0] cfg_clkdiv = 16'd10;
    reg  [1:0]  cfg_mode = 0;
    reg         cfg_xfer = 0, cfg_apply = 0;
    reg  [7:0]  tx_data = 0;
    reg         tx_dc = 0, tx_valid = 0;
    wire        ready, tx_ready, tx_idle, rx_valid, rx_overrun;
    wire [7:0]  rx_data;
    wire        cs, sck, mosi, dc;
    reg         miso = 0;

    spi_port dut (
        .clk(clk), .rst(rst),
        .cfg_clkdiv(cfg_clkdiv), .cfg_mode(cfg_mode), .cfg_xfer(cfg_xfer),
        .cfg_apply(cfg_apply), .ready(ready),
        .tx_data(tx_data), .tx_dc(tx_dc), .tx_valid(tx_valid), .tx_ready(tx_ready), .tx_idle(tx_idle),
        .rx_data(rx_data), .rx_valid(rx_valid), .err_clr(1'b0), .rx_overrun(rx_overrun),
        .spi_cs(cs), .spi_sck(sck), .spi_mosi(mosi), .spi_dc(dc), .spi_miso(miso), .dbg_pc());

    integer errors = 0, checks = 0;
    task check(input cond, input [8*48-1:0] what);
        begin
            checks = checks + 1;
            if (!cond) begin errors = errors + 1; $display("  FAIL: %0s  (t=%0t)", what, $time); end
        end
    endtask

    wire cpol = cfg_mode[1], cpha = cfg_mode[0];
    // sampling edge: rising when CPOL == CPHA (modes 0 and 3), falling otherwise
    wire sample_rising = (cpol == cpha);

    // ---- slave model ----------------------------------------------------------------------
    reg [7:0] s_shift, s_byte, s_reply, s_out;
    reg       s_dc;
    integer   s_bits = 0, s_frames = 0, t_edge = 0, sck_period = 0;

    always @(negedge cs) begin
        s_bits = 0;
        if (sck !== cpol) begin errors = errors + 1; $display("  FAIL: SCK not idle at CS fall"); end
        s_out = s_reply;
        if (!cpha) miso = s_out[7];              // CPHA 0: first bit valid before the first edge
    end

    task slave_sample;
        begin
            if (!cs) begin
                s_shift = {s_shift[6:0], mosi};
                if (s_bits == 0) t_edge = $time;
                if (s_bits == 1) sck_period = $time - t_edge;
                s_bits = s_bits + 1;
                if (s_bits == 8) begin s_byte = s_shift; s_dc = dc; end
            end
        end
    endtask
    task slave_shift;                            // the non-sampling edge: present the next bit
        begin
            if (!cs) begin
                if (cpha) begin miso = s_out[7]; s_out = {s_out[6:0], 1'b0}; end
                else      begin s_out = {s_out[6:0], 1'b0}; miso = s_out[7]; end
            end
        end
    endtask

    always @(posedge sck) if (sample_rising) slave_sample; else slave_shift;
    always @(negedge sck) if (sample_rising) slave_shift;  else slave_sample;

    always @(posedge cs) if (ready) begin
        s_frames = s_frames + 1;
        if (s_bits != 8) begin errors = errors + 1; $display("  FAIL: %0d bits in a frame", s_bits); end
    end

    // ---- port-side helpers ------------------------------------------------------------------
    task port_send(input d_c, input [7:0] b);
        begin
            @(posedge clk); while (!tx_ready) @(posedge clk);
            tx_dc <= d_c; tx_data <= b; tx_valid <= 1;
            @(posedge clk); tx_valid <= 0;
        end
    endtask

    reg [7:0] got;  integer got_count = 0;
    always @(posedge clk) if (rx_valid) begin got = rx_data; got_count = got_count + 1; end

    task apply_cfg(input [1:0] m, input x, input [15:0] div);
        begin
            @(posedge clk);
            cfg_mode <= m; cfg_xfer <= x; cfg_clkdiv <= div; cfg_apply <= 1;
            @(posedge clk); cfg_apply <= 0;
            @(posedge clk); while (!ready) @(posedge clk);
            repeat (20) @(posedge clk);
        end
    endtask

    integer m, i, before;
    reg [7:0] pat [0:3];
    initial begin
        $dumpfile("tb_spi_port.vcd");  $dumpvars(0, tb_spi_port);
        pat[0] = 8'hA5; pat[1] = 8'h3C; pat[2] = 8'h81; pat[3] = 8'h7E;
        s_reply = 8'h00;
        repeat (5) @(posedge clk);  rst = 0;
        while (!ready) @(posedge clk);

        $display("\nPart 1: transmit program with D/C, modes 0..3, SCK = 2.5 MHz");
        for (m = 0; m < 4; m = m + 1) begin
            apply_cfg(m[1:0], 1'b0, 16'd10);
            check(sck === cpol && cs === 1'b1, "idle levels");
            for (i = 0; i < 4; i = i + 1) begin
                before = s_frames;
                port_send(i[0], pat[i]);
                while (s_frames == before) @(posedge clk);
                check(s_byte == pat[i], "slave received the byte");
                check(s_dc == i[0], "D/C level");
                check(sck_period == 400, "SCK period 400 ns");
            end
            repeat (10) @(posedge clk);
            check(sck === cpol, "SCK back at idle level");
            $display("  mode %0d (CPOL=%0d CPHA=%0d): 4 bytes ok, SCK period %0d ns, errors = %0d",
                     m, cpol, cpha, sck_period, errors);
        end

        $display("\nPart 2: full-duplex program, modes 0..3");
        for (m = 0; m < 4; m = m + 1) begin
            apply_cfg(m[1:0], 1'b1, 16'd10);
            for (i = 0; i < 4; i = i + 1) begin
                s_reply = ~pat[i] ^ 8'h0F;
                before = got_count;
                port_send(1'b0, pat[i]);
                while (got_count == before) @(posedge clk);
                check(s_byte == pat[i], "slave received the byte");
                check(got == s_reply, "port read the slave's byte");
            end
            $display("  mode %0d: sent %h, read back %h (slave sent %h), errors = %0d",
                     m, pat[3], got, s_reply, errors);
        end

        $display("\nPart 3: faster clock (clkdiv 5 -> SCK 5 MHz), mode 0 transmit");
        apply_cfg(2'd0, 1'b0, 16'd5);
        for (i = 0; i < 4; i = i + 1) begin
            before = s_frames;
            port_send(1'b1, pat[i]);
            while (s_frames == before) @(posedge clk);
            check(s_byte == pat[i] && sck_period == 200, "5 MHz byte");
        end
        $display("  SCK period %0d ns, errors = %0d", sck_period, errors);
        check(!rx_overrun, "no overrun");

        if (errors == 0) $display("\n*** tb_spi_port PASS: %0d checks, 0 errors ***\n", checks);
        else             $display("\n*** tb_spi_port FAIL: %0d errors in %0d checks ***\n", errors, checks);
        $finish;
    end

    initial begin #50_000_000; $display("TIMEOUT"); $finish; end
endmodule
