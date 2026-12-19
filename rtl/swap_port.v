`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// swap_port: ONE engine that changes protocol while the system is running.
//
//   mode = 0  the engine holds the UART transmit program: bytes leave on pin 0
//             as 115200 8N1 frames (pins 1..3 stay idle).
//   mode = 1  the engine holds the SPI transmit program: the same bytes leave as
//             SPI mode 0 frames (pin 0 = MOSI, 1 = SCK, 2 = D/C, 3 = CS).
//
//   A pulse on swap_req performs the live program swap:
//     1. wait until the engine has nothing left to send,
//     2. stop it (en = 0): program counter and registers are cleared,
//     3. write the other program into its instruction memory,
//     4. switch the pin / clock configuration and start it again (en = 1).
//   Nothing is re-synthesised: the same flip-flops and LUTs run both protocols.
// -----------------------------------------------------------------------------
module swap_port #(
    parameter FIFO_ABITS = 3,
    parameter UART_DIV   = 109,        // 100 MHz / (8 * 109)  = 114,679 baud
    parameter SPI_DIV    = 10          // 100 MHz / (4 * 10)   = 2.5 MHz SCK
)(
    input  wire        clk,
    input  wire        rst,
    input  wire        swap_req,       // pulse: change to the other protocol
    output reg         mode,           // 0 = UART, 1 = SPI
    output wire        ready,

    input  wire [7:0]  in_data,        // byte to send (ignored while busy or full)
    input  wire        in_valid,

    output wire [3:0]  pins,
    output wire [3:0]  pins_oe,
    output wire [4:0]  dbg_pc
);
    // ---- loader / swap controller ----------------------------------------------------
    reg        run, pending;
    reg  [3:0] ld_addr;
    reg        imem_we;
    reg  [4:0] imem_addr;
    reg [15:0] imem_wdata;
    wire [15:0] rom_word;
    wire [4:0]  rom_len;
    wire        txf_full, txf_empty;

    prog_rom u_rom (.prog(mode ? 2'd2 : 2'd0), .nine(1'b0), .spi_mode(2'd0),
                    .addr({1'b0, ld_addr}), .word(rom_word), .len(rom_len));

    localparam L_START = 2'd0, L_WRITE = 2'd1, L_RUN = 2'd2, L_STOP = 2'd3;
    reg [1:0] lstate;
    wire      idle = txf_empty && (dbg_pc == 5'd0);

    always @(posedge clk) begin
        imem_we <= 1'b0;
        if (rst) begin
            lstate <= L_START;  run <= 1'b0;  mode <= 1'b0;  pending <= 1'b0;  ld_addr <= 4'd0;
        end else begin
            if (swap_req) pending <= 1'b1;
            case (lstate)
                L_START: begin run <= 1'b0; ld_addr <= 4'd0; lstate <= L_WRITE; end
                L_WRITE: begin
                    imem_we    <= 1'b1;
                    imem_addr  <= {1'b0, ld_addr};
                    imem_wdata <= rom_word;
                    ld_addr    <= ld_addr + 4'd1;
                    if (ld_addr == 4'd9) lstate <= L_RUN;
                end
                L_RUN: begin
                    if (!run) begin if (!imem_we) run <= 1'b1; end
                    else if (pending && idle) begin        // step 1 done: nothing left to send
                        run <= 1'b0;  pending <= 1'b0;  lstate <= L_STOP;   // step 2
                    end
                end
                L_STOP: begin mode <= ~mode; lstate <= L_START; end          // steps 3 and 4
            endcase
        end
    end
    assign ready = run;

    // ---- the engine: its configuration follows 'mode' ----------------------------------
    wire [7:0] p_out, p_oe;
    wire       txf_wr = in_valid && run && !pending && !txf_full;

    pio_engine #(.FIFO_ABITS(FIFO_ABITS)) u_eng (
        .clk(clk), .rst(rst), .en(run),
        .clkdiv      (mode ? SPI_DIV[15:0] : UART_DIV[15:0]),
        .wrap_bottom (5'd0),
        .wrap_top    (mode ? 5'd9 : 5'd3),
        .out_base(3'd0), .out_count(4'd1),
        .set_base(3'd2), .set_count(mode ? 3'd2 : 3'd0),
        .in_base(3'd0),
        .side_base   (mode ? 3'd1 : 3'd0),
        .jmp_pin(3'd0),
        .out_shift_right(~mode), .in_shift_right(1'b1), .pull_thresh(6'd32),
        .pins_init   (mode ? 8'h08 : 8'h09),     // SPI: CS high.  UART: TX high (and pin 3 high)
        .pindirs_init(8'h0F),
        .imem_we(imem_we), .imem_addr(imem_addr), .imem_wdata(imem_wdata),
        .txf_wr(txf_wr),
        .txf_wdata   (mode ? {1'b1, in_data, 23'd0} : {24'd0, in_data}),
        .txf_full(txf_full), .txf_empty(txf_empty),
        .rxf_rd(1'b0), .rxf_rdata(), .rxf_empty(), .rxf_full(),
        .err_clr(1'b0), .rx_overrun(), .tx_underflow(), .tx_overflow(),
        .pins_in(8'h00), .pins_out(p_out), .pins_oe(p_oe),
        .dbg_pc(dbg_pc), .dbg_tick());

    assign pins    = p_out[3:0];
    assign pins_oe = p_oe[3:0];
endmodule
