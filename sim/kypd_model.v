`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// kypd_model (v7): simulation model of the Pmod KYPD (4 x 4 keypad matrix).
//   col[0..3]  = Pmod pins 1..4 = COL4, COL3, COL2, COL1 (driven by the FPGA)
//   row_low[0..3] = Pmod pins 7..10 = ROW4, ROW3, ROW2, ROW1: 1 = this row is pulled
//   low (the board's pull-ups hold the rows high otherwise).
//   A held key connects its row to its column: the row reads low only while the
//   column is driven low. Layout as printed on the Pmod:
//        COL1 COL2 COL3 COL4
//   ROW1  1    2    3    A
//   ROW2  4    5    6    B
//   ROW3  7    8    9    C
//   ROW4  0    F    E    D
// -----------------------------------------------------------------------------
module kypd_model (
    input  wire [3:0] col,
    output wire [3:0] row_low
);
    reg [7:0] key = 8'd0;              // ASCII of the key held down, 0 = none
    reg [2:0] r, c;                    // 1..4

    always @(*) begin
        r = 0;  c = 0;
        case (key)
            "1": begin r = 1; c = 1; end  "2": begin r = 1; c = 2; end
            "3": begin r = 1; c = 3; end  "A": begin r = 1; c = 4; end
            "4": begin r = 2; c = 1; end  "5": begin r = 2; c = 2; end
            "6": begin r = 2; c = 3; end  "B": begin r = 2; c = 4; end
            "7": begin r = 3; c = 1; end  "8": begin r = 3; c = 2; end
            "9": begin r = 3; c = 3; end  "C": begin r = 3; c = 4; end
            "0": begin r = 4; c = 1; end  "F": begin r = 4; c = 2; end
            "E": begin r = 4; c = 3; end  "D": begin r = 4; c = 4; end
            default: ;
        endcase
    end

    genvar i;
    generate for (i = 0; i < 4; i = i + 1) begin : g_row
        // ROWr is index 4 - r, COLc is index 4 - c
        assign row_low[i] = (r != 0) && (i == 4 - r) && (col[4 - c] === 1'b0);
    end endgenerate

    task tap(input [7:0] k, input integer hold_ns, input integer gap_ns);
        begin key = k; #(hold_ns); key = 8'd0; #(gap_ns); end
    endtask
endmodule
