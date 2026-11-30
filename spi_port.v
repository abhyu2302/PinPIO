`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// spi_port: an SPI master built from one PinPIO engine.
//
//   The engine runs one of two programs from prog_rom:
//     cfg_xfer = 0  SPI transmit with a D/C line (used for the OLED). Write only.
//     cfg_xfer = 1  SPI full-duplex transfer: sends a byte and returns the byte
//                   read on MISO at the same time.
//   cfg_mode = {CPOL, CPHA} selects SPI mode 0..3. The mode only changes the
//   side-set bits of the program, i.e. what SCK does around each data bit.
//   SCK frequency = f_clk / (4 * cfg_clkdiv). Bytes go MSB first, CS is active low
//   and is raised after every byte.
//
//   Configuration is sampled at reset and on cfg_apply (live reconfiguration).
//   Engine pins: 0 = MOSI, 1 = SCK, 2 = D/C, 3 = CS, 4 = MISO (input).
// -----------------------------------------------------------------------------
module spi_port #(
    parameter FIFO_ABITS = 3
)(
    input  wire        clk,
    input  wire        rst,

    input  wire [15:0] cfg_clkdiv,
    input  wire [1:0]  cfg_mode,
    input  wire        cfg_xfer,
    input  wire        cfg_apply,
    output wire        ready,

    input  wire [7:0]  tx_data,
    input  wire        tx_dc,          // D/C level for this byte (transmit program only)
    input  wire        tx_valid,
    output wire        tx_ready,
    output wire        tx_idle,

    output reg  [7:0]  rx_data,        // full-duplex program only
    output reg         rx_valid,

    input  wire        err_clr,
    output wire        rx_overrun,

    output wire        spi_cs,
    output wire        spi_sck,
    output wire        spi_mosi,
    output wire        spi_dc,
    input  wire        spi_miso,

    output wire [4:0]  dbg_pc
);
    reg [15:0] clkdiv;
    reg [1:0]  mode;
    reg        xfer;

    // ---- loader ---------------------------------------------------------------------
    reg        run;
    reg  [3:0] ld_addr;
    reg        imem_we;
    reg  [4:0] imem_addr;
    reg [15:0] imem_wdata;
    wire [15:0] rom_word;
    wire [4:0]  rom_len;

    prog_rom u_rom (.prog(xfer ? 2'd3 : 2'd2), .nine(1'b0), .spi_mode(mode),
                    .addr({1'b0, ld_addr}), .word(rom_word), .len(rom_len));

    localparam L_LATCH = 2'd0, L_WRITE = 2'd1, L_RUN = 2'd2;
    reg [1:0] lstate;

    always @(posedge clk) begin
        imem_we <= 1'b0;
        if (rst) begin
            lstate <= L_LATCH;  run <= 1'b0;  ld_addr <= 4'd0;
        end else case (lstate)
            L_LATCH: begin
                run     <= 1'b0;
                clkdiv  <= cfg_clkdiv;
                mode    <= cfg_mode;
                xfer    <= cfg_xfer;
                ld_addr <= 4'd0;
                lstate  <= L_WRITE;
            end
            L_WRITE: begin
                imem_we    <= 1'b1;
                imem_addr  <= {1'b0, ld_addr};
                imem_wdata <= rom_word;
                ld_addr    <= ld_addr + 4'd1;
                if (ld_addr == 4'd9) lstate <= L_RUN;
            end
            L_RUN: begin
                if (cfg_apply) begin run <= 1'b0; lstate <= L_LATCH; end
                else if (!imem_we) run <= 1'b1;
            end
            default: lstate <= L_LATCH;
        endcase
    end
    assign ready = run;

    // ---- engine ---------------------------------------------------------------------
    wire        txf_full, txf_empty, rxf_empty;
    wire [31:0] rxf_rdata;
    wire [7:0]  p_out, p_oe;
    wire        txf_wr = tx_valid && tx_ready;
    wire        rxf_rd = run && !rxf_empty;

    // transmit program: {dc, byte, 23'b0}      full-duplex program: {byte, 24'b0}
    wire [31:0] tx_word = xfer ? {tx_data, 24'd0} : {tx_dc, tx_data, 23'd0};

    pio_engine #(.FIFO_ABITS(FIFO_ABITS)) u_eng (
        .clk(clk), .rst(rst), .en(run),
        .clkdiv(clkdiv), .wrap_bottom(5'd0), .wrap_top(xfer ? 5'd7 : 5'd9),
        .out_base(3'd0), .out_count(4'd1), .set_base(3'd2), .set_count(3'd2),
        .in_base(3'd4), .side_base(3'd1), .jmp_pin(3'd0),
        .out_shift_right(1'b0), .in_shift_right(1'b0), .pull_thresh(6'd32),
        .pins_init({4'b0000, 1'b1, 1'b0, mode[1], 1'b0}),    // CS = 1, SCK = CPOL
        .pindirs_init(8'h0F),
        .imem_we(imem_we), .imem_addr(imem_addr), .imem_wdata(imem_wdata),
        .txf_wr(txf_wr), .txf_wdata(tx_word), .txf_full(txf_full), .txf_empty(txf_empty),
        .rxf_rd(rxf_rd), .rxf_rdata(rxf_rdata), .rxf_empty(rxf_empty), .rxf_full(),
        .err_clr(err_clr), .rx_overrun(rx_overrun), .tx_underflow(), .tx_overflow(),
        .pins_in({3'd0, spi_miso, 4'd0}), .pins_out(p_out), .pins_oe(p_oe),
        .dbg_pc(dbg_pc), .dbg_tick());

    assign tx_ready = run && !txf_full;
    assign tx_idle  = txf_empty && (dbg_pc == 5'd0);

    assign spi_mosi = p_out[0];
    assign spi_sck  = p_out[1];
    assign spi_dc   = p_out[2];
    assign spi_cs   = p_out[3];

    always @(posedge clk) begin
        rx_valid <= 1'b0;
        if (rst) rx_data <= 8'd0;
        else if (rxf_rd) begin
            rx_valid <= 1'b1;
            rx_data  <= rxf_rdata[7:0];       // 8 bits shifted in from the bottom
        end
    end
endmodule
