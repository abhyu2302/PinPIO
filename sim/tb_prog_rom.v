`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tb_prog_rom: the programs exist twice: as Verilog constants in rtl/prog_rom.v
//   (used on the board) and as text files in programs/*.mem (readable listing,
//   loaded with $readmemh). This test proves the two copies are identical and
//   prints every program.
// -----------------------------------------------------------------------------
module tb_prog_rom;
    reg  [1:0]  prog;  reg nine;  reg [1:0] spi_mode;  reg [4:0] addr;
    wire [15:0] word;  wire [4:0] len;
    prog_rom dut (.prog(prog), .nine(nine), .spi_mode(spi_mode), .addr(addr), .word(word), .len(len));

    reg [15:0] file [0:31];
    integer errors = 0, total = 0, i;

    task compare(input [8*20-1:0] name, input [1:0] p, input n9, input [1:0] m);
        begin
            prog = p;  nine = n9;  spi_mode = m;  addr = 0;  #1;
            $write("%0s (%0d words):", name, len);
            for (i = 0; i < len; i = i + 1) begin
                addr = i;  #1;
                $write(" %h", word);
                total = total + 1;
                if (word !== file[i]) begin
                    errors = errors + 1;
                    $write("(file has %h!)", file[i]);
                end
            end
            $write("\n");
        end
    endtask

    initial begin
        $readmemh("uart_tx.mem", file, 0, 4);  compare("uart_tx",         2'd0, 1'b0, 2'd0);
        $readmemh("uart_tx_parity.mem", file, 0, 4);  compare("uart_tx_parity",  2'd0, 1'b1, 2'd0);
        $readmemh("uart_rx.mem", file, 0, 7);  compare("uart_rx",         2'd1, 1'b0, 2'd0);
        $readmemh("uart_rx_parity.mem", file, 0, 7);  compare("uart_rx_parity",  2'd1, 1'b1, 2'd0);
        $readmemh("spi_tx_mode0.mem", file, 0, 9);  compare("spi_tx_mode0",    2'd2, 1'b0, 2'd0);
        $readmemh("spi_tx_mode1.mem", file, 0, 9);  compare("spi_tx_mode1",    2'd2, 1'b0, 2'd1);
        $readmemh("spi_tx_mode2.mem", file, 0, 9);  compare("spi_tx_mode2",    2'd2, 1'b0, 2'd2);
        $readmemh("spi_tx_mode3.mem", file, 0, 9);  compare("spi_tx_mode3",    2'd2, 1'b0, 2'd3);
        $readmemh("spi_xfer_mode0.mem", file, 0, 7);  compare("spi_xfer_mode0",  2'd3, 1'b0, 2'd0);
        $readmemh("spi_xfer_mode1.mem", file, 0, 7);  compare("spi_xfer_mode1",  2'd3, 1'b0, 2'd1);
        $readmemh("spi_xfer_mode2.mem", file, 0, 7);  compare("spi_xfer_mode2",  2'd3, 1'b0, 2'd2);
        $readmemh("spi_xfer_mode3.mem", file, 0, 7);  compare("spi_xfer_mode3",  2'd3, 1'b0, 2'd3);
        if (errors == 0) $display("\n*** tb_prog_rom PASS: 12 programs, %0d words identical in prog_rom.v and programs/*.mem ***\n", total);
        else             $display("\n*** tb_prog_rom FAIL: %0d words differ ***\n", errors);
        $finish;
    end
endmodule
