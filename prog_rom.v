`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// prog_rom: the PinPIO program library.
//
//   Every protocol the system speaks is a short program for pio_engine. This
//   module holds those programs as constants. A loader reads them out word by
//   word (addr = 0 .. len-1) and writes them into an engine's instruction memory.
//   The same words are stored as text in programs/*.mem for simulation
//   (tb_prog_rom checks that the two copies are identical).
//
//   prog  program                         options
//   ----  ------------------------------  ----------------------------------------
//    0    UART transmit                   nine = 0: 8 bits per frame
//    1    UART receive                    nine = 1: 9 bits per frame (8 data + parity)
//    2    SPI transmit with D/C (OLED)    spi_mode = {CPOL, CPHA}  (modes 0..3)
//    3    SPI full-duplex transfer        spi_mode = {CPOL, CPHA}
//
//   Instruction word: [15:13] opcode | [12] side-set enable | [11] side-set value
//                     | [10:8] delay | [7:5] field A | [4:0] field B
// -----------------------------------------------------------------------------
module prog_rom (
    input  wire [1:0]  prog,
    input  wire        nine,           // UART: 9 bits per frame (parity enabled)
    input  wire [1:0]  spi_mode,       // SPI: {CPOL, CPHA}
    input  wire [4:0]  addr,
    output reg  [15:0] word,
    output reg  [4:0]  len             // number of words in the selected program
);
    localparam P_UART_TX = 2'd0, P_UART_RX = 2'd1, P_SPI_TX = 2'd2, P_SPI_XFER = 2'd3;
    localparam NOP = 16'hE000;

    // SPI clock levels derived from the mode
    wire cpol = spi_mode[1];
    wire cpha = spi_mode[0];
    wire si   = cpol;                  // SCK level while idle
    wire sa   = cpol ^ cpha;           // SCK level while the master changes MOSI
    wire sb   = ~sa;                   // SCK level after the sampling edge

    // number of bits per UART frame, minus one (loop counter start value)
    wire [4:0] nbm1 = nine ? 5'd8 : 5'd7;

    always @(*) begin
        word = NOP;
        len  = 5'd0;
        case (prog)
        // ------------------------------------------------------------------ UART TX
        // pin 0 = TX (OUT pin and side-set pin). Host word = {parity, data[7:0]}, LSB first.
        // wrap_top = 3 gives 1 stop bit, wrap_top = 4 gives 2 stop bits.
        P_UART_TX: begin
            len = 5'd5;
            case (addr)
                5'd0: word = 16'h9FA0;                 // pull block     side 1 [7] ; stop bit / idle
                5'd1: word = {11'b110_1_0_111_001, nbm1}; // set x, n-1  side 0 [7] ; start bit
                5'd2: word = 16'h6001;                 // out pins, 1               ; data bit
                5'd3: word = 16'h0642;                 // jmp x-- 2             [6] ; 8 ticks per bit
                5'd4: word = 16'hFF00;                 // nop            side 1 [7] ; second stop bit
                default: word = NOP;
            endcase
        end
        // ------------------------------------------------------------------ UART RX
        // pin 0 = RX (IN pin, WAIT pin and JMP pin). Pushes {stop, [parity,] data} per frame.
        P_UART_RX: begin
            len = 5'd8;
            case (addr)
                5'd0: word = 16'h2000;                 // wait 0 pin 0              ; start-bit edge
                5'd1: word = {11'b110_0_0_010_001, nbm1}; // set x, n-1         [2] ; bit counter
                5'd2: word = 16'h00C0;                 // jmp pin 0                 ; mid-start high = glitch
                5'd3: word = 16'hE600;                 // nop                   [6] ; move to mid-bit 0
                5'd4: word = 16'h4001;                 // in pins, 1                ; sample a bit
                5'd5: word = 16'h0644;                 // jmp x-- 4             [6] ; 8 ticks per bit
                5'd6: word = 16'h4001;                 // in pins, 1                ; sample the stop bit
                5'd7: word = 16'h8000;                 // push noblock              ; deliver (overrun if full)
                default: word = NOP;
            endcase
        end
        // ------------------------------------------------------------------ SPI TX (with D/C)
        // pins: 0 = MOSI (OUT), 1 = SCK (side-set), 2 = D/C, 3 = CS (SET, 2 pins)
        // Host word = {dc, byte[7:0], 23'b0}, MSB first.
        P_SPI_TX: begin
            len = 5'd10;
            case (addr)
                5'd0: word = {4'b1001, si, 11'b000_101_00000}; // pull block   side idle
                5'd1: word = 16'h6021;                 // out x, 1                  ; X = D/C flag
                5'd2: word = 16'h0025;                 // jmp !x 5                  ; 0 = command
                5'd3: word = 16'hC001;                 // set pins, 0b01            ; D/C = 1, CS = 0
                5'd4: word = 16'h0006;                 // jmp 6
                5'd5: word = 16'hC000;                 // set pins, 0b00            ; D/C = 0, CS = 0
                5'd6: word = 16'hC047;                 // set y, 7                  ; 8 bits
                5'd7: word = {4'b0111, sa, 11'b001_000_00001}; // out pins, 1  side A [1]
                5'd8: word = {4'b0001, sb, 11'b001_100_00111}; // jmp y-- 7    side B [1]
                5'd9: word = {4'b1101, si, 11'b000_000_00010}; // set pins, 0b10 side idle ; CS = 1
                default: word = NOP;
            endcase
        end
        // ------------------------------------------------------------------ SPI full duplex
        // pins as above, IN pin = MISO. Host word = {byte[7:0], 24'b0}; pushes the byte read.
        default: begin
            len = 5'd8;
            case (addr)
                5'd0: word = {4'b1001, si, 11'b000_101_00000}; // pull block   side idle
                5'd1: word = 16'hC000;                 // set pins, 0b00            ; CS = 0
                5'd2: word = 16'hC047;                 // set y, 7                  ; 8 bits
                5'd3: word = {4'b0111, sa, 11'b001_000_00001}; // out pins, 1  side A [1]
                5'd4: word = {4'b0101, sb, 11'b000_000_00001}; // in pins, 1   side B     ; sample MISO
                5'd5: word = {4'b0001, sb, 11'b000_100_00011}; // jmp y-- 3    side B
                5'd6: word = {4'b1101, si, 11'b000_000_00010}; // set pins, 0b10 side idle ; CS = 1
                5'd7: word = 16'h8000;                 // push noblock
                default: word = NOP;
            endcase
        end
        endcase
    end
endmodule
