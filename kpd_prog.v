`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// kpd_prog (v7): the PinPIO program that reads a Pmod KYPD (4 x 4 keypad matrix).
//
//   The keypad is not a serial protocol: it is a matrix of 16 switches on 8 plain
//   GPIO pins. The four column lines are driven by the FPGA, the four row lines
//   have pull-ups on the Pmod. A pressed key connects its row to its column, so the
//   row reads 0 only while that column is driven low.
//
//   The program scans the columns one at a time, exactly like Digilent's reference
//   decoder, and pushes one 16-bit snapshot of all 16 keys per scan:
//
//     0  C707  set pins, 0b0111      [7]  ; COL1 low (others high), let it settle
//     1  4004  in  pins, 4                ; read ROW4..ROW1 into the ISR
//     2  C70B  set pins, 0b1011      [7]  ; COL2 low
//     3  4004  in  pins, 4
//     4  C70D  set pins, 0b1101      [7]  ; COL3 low
//     5  4004  in  pins, 4
//     6  C70E  set pins, 0b1110      [7]  ; COL4 low
//     7  4004  in  pins, 4
//     8  8700  push noblock          [7]  ; 16-bit snapshot -> RX FIFO
//
//   Engine configuration: set_base = 0, set_count = 4 (pins 0..3 = Pmod pins 1..4 =
//   COL4, COL3, COL2, COL1), in_base = 4 (pins 4..7 = Pmod pins 7..10 = ROW4..ROW1),
//   in_shift_right = 0, wrap 0..8, pins_init = pindirs_init = 0x0F.
//   One scan = 4 x (8 + 1) + 8 = 44 ticks. With clkdiv = 25,000 (250 us per tick)
//   that is 11 ms per scan, about 90 scans per second.
//
//   Snapshot word (active low, 0 = pressed):
//     [15:12] column 1 : ROW1 ROW2 ROW3 ROW4  = keys 1 4 7 0
//     [11:8]  column 2 :                        keys 2 5 8 F
//     [7:4]   column 3 :                        keys 3 6 9 E
//     [3:0]   column 4 :                        keys A B C D
// -----------------------------------------------------------------------------
module kpd_prog (
    input  wire [4:0]  addr,
    output reg  [15:0] word,
    output wire [4:0]  len
);
    assign len = 5'd9;
    always @(*) begin
        case (addr)
            5'd0:    word = 16'hC707;          // set pins, 0b0111 [7]   COL1 low
            5'd1:    word = 16'h4004;          // in pins, 4
            5'd2:    word = 16'hC70B;          // set pins, 0b1011 [7]   COL2 low
            5'd3:    word = 16'h4004;          // in pins, 4
            5'd4:    word = 16'hC70D;          // set pins, 0b1101 [7]   COL3 low
            5'd5:    word = 16'h4004;          // in pins, 4
            5'd6:    word = 16'hC70E;          // set pins, 0b1110 [7]   COL4 low
            5'd7:    word = 16'h4004;          // in pins, 4
            5'd8:    word = 16'h8700;          // push noblock [7]
            default: word = 16'hE000;          // nop
        endcase
    end
endmodule
