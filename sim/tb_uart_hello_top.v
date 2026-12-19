`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tb_uart_hello_top: simulates the board top (with a short message period)
// and decodes the JA1 line, printing the text the PC terminal would show.
// -----------------------------------------------------------------------------
module tb_uart_hello_top;
    reg clk = 0;  always #5 clk = ~clk;
    wire tx;  wire [3:0] led;

    uart_hello_top #(.MSG_PERIOD(20_000)) dut (.clk(clk), .uart_tx(tx), .led(led));

    localparam BIT_NS = 8720;
    reg [7:0] c;  integer b, n = 0;
    reg [8*32-1:0] line = 0;
    initial begin
        $dumpfile("tb_uart_hello_top.vcd");
        $dumpvars(0, tb_uart_hello_top);
        forever begin
            @(negedge tx);
            #(BIT_NS / 2);
            for (b = 0; b < 8; b = b + 1) begin #(BIT_NS); c[b] = tx; end
            #(BIT_NS);
            if (c == 8'h0A) begin
                $display("[%0t] terminal shows: \"%0s\"", $time, line);
                line = 0;  n = n + 1;
                if (n == 2) begin
                    $display("\n*** tb_uart_hello_top PASS: 2 messages received ***\n");
                    $finish;
                end
            end else if (c != 8'h0D) line = {line[8*31-1:0], c};
        end
    end
    initial begin #10_000_000; $display("TIMEOUT"); $finish; end
endmodule
