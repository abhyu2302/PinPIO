`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// debounce: cleans a push button and gives one pulse per press.
//   The raw button is synchronised to the clock with two flip-flops. The clean
//   level only changes after the input has been stable for STABLE clocks
//   (10 ms on the board). 'press' is high for one clock when the button goes down.
// -----------------------------------------------------------------------------
module debounce #(
    parameter STABLE = 1_000_000       // clocks the input must hold still (10 ms at 100 MHz)
)(
    input  wire clk,
    input  wire btn,
    output reg  level = 1'b0,
    output reg  press = 1'b0
);
    reg        s1 = 1'b0, s2 = 1'b0;
    reg [31:0] cnt = 32'd0;

    always @(posedge clk) begin
        s1 <= btn;  s2 <= s1;
        press <= 1'b0;
        if (s2 == level) cnt <= 32'd0;
        else if (cnt == STABLE - 1) begin
            cnt   <= 32'd0;
            level <= s2;
            if (s2) press <= 1'b1;
        end else cnt <= cnt + 32'd1;
    end
endmodule
