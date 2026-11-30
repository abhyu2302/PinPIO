`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// pio_fifo: small synchronous FIFO, first-word fall-through
//   rdata always shows the oldest word while !empty; rd_en pops it.
//   Writes when full and reads when empty are ignored.
// -----------------------------------------------------------------------------
module pio_fifo #(
    parameter W     = 32,
    parameter ABITS = 2            // depth = 2**ABITS (4 words)
)(
    input  wire         clk,
    input  wire         rst,
    input  wire         wr_en,
    input  wire [W-1:0] wdata,
    output wire         full,
    input  wire         rd_en,
    output wire [W-1:0] rdata,
    output wire         empty
);
    reg [W-1:0] mem [0:(1<<ABITS)-1];
    reg [ABITS:0] wptr, rptr;      // extra MSB distinguishes full from empty

    assign empty = (wptr == rptr);
    assign full  = (wptr[ABITS] != rptr[ABITS]) &&
                   (wptr[ABITS-1:0] == rptr[ABITS-1:0]);
    assign rdata = mem[rptr[ABITS-1:0]];

    always @(posedge clk) begin
        if (rst) begin
            wptr <= 0;
            rptr <= 0;
        end else begin
            if (wr_en && !full) begin
                mem[wptr[ABITS-1:0]] <= wdata;
                wptr <= wptr + 1'b1;
            end
            if (rd_en && !empty)
                rptr <= rptr + 1'b1;
        end
    end
endmodule
