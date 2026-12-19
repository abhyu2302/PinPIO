`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// pmod_port (v7): one Pmod header (8 signal pins) driven by two PinPIO engines whose
//                 PROTOCOL IS CHOSEN AT RUN TIME by 'mode'.
//
//   mode = 0  UART host for a Pmod ESP32 (UART mode)
//             engine 0 runs the UART transmit program, engine 1 the UART receive program
//   mode = 1  SPI host for a Pmod OLED
//             engine 0 runs the SPI transmit program, engine 1 is stopped
//   mode = 2  keypad scanner for a Pmod KYPD (v7)
//             engine 0 runs the keypad scan program (kpd_prog), engine 1 is stopped
//
//   'mode' is read at reset. Changing it and resetting re-writes the programs into
//   the same two engines: the header changes protocol without re-synthesis.
//
//   Header pin index (hdr_*[i]) = Pmod pin:  0 -> 1, 1 -> 2, 2 -> 3, 3 -> 4,
//                                            4 -> 7, 5 -> 8, 6 -> 9, 7 -> 10
//
//   Pmod pin   UART (Pmod ESP32)        SPI (Pmod OLED)         KEYPAD (Pmod KYPD)
//   1          RTS (input, unused)      CS     e0 pin 3         COL4  e0 pin 0 (SET)
//   2          TX   e0 pin 0            MOSI   e0 pin 0         COL3  e0 pin 1 (SET)
//   3          RX   e1 pin 0            (n/c)                   COL2  e0 pin 2 (SET)
//   4          CTS, held low            SCK    e0 pin 1         COL1  e0 pin 3 (SET)
//   7          (input, unused)          D/C    e0 pin 2         ROW4  e0 pin 4 (IN)
//   8          EN  (esp_en)             RES    (oled_res)       ROW3  e0 pin 5 (IN)
//   9          SELECT, held low = UART  VBATC  (oled_vbat)      ROW2  e0 pin 6 (IN)
//   10         (input, unused)          VDDC   (oled_vdd)       ROW1  e0 pin 7 (IN)
//
//   The table above is the engines' pin mapping (on the RP2040 PIO this is the
//   GPIO base of each state machine). It is selected together with the program.
// -----------------------------------------------------------------------------
module pmod_port #(
    parameter FIFO_ABITS = 3,
    parameter SPI_DIV    = 5,          // SCK = 100 MHz / (4 * SPI_DIV) = 5 MHz
    parameter KPD_DIV    = 25000       // keypad: 250 us per tick, 11 ms per scan
)(
    input  wire        clk,
    input  wire        rst,
    input  wire [1:0]  mode,           // 0 = UART, 1 = SPI, 2 = keypad (read at reset)
    output wire        ready,          // programs loaded, engines running
    output reg  [1:0]  mode_q,         // the mode in use

    // ---- UART side (mode 0) ---------------------------------------------------------------
    input  wire [15:0] u_clkdiv,
    input  wire        u_par_en,
    input  wire        u_par_odd,
    input  wire        u_stop2,
    input  wire        u_apply,        // pulse: reload the UART programs with new settings
    input  wire [7:0]  u_tx_data,
    input  wire        u_tx_valid,
    output wire        u_tx_ready,
    output wire        u_tx_idle,
    output reg  [7:0]  u_rx_data,
    output reg         u_rx_valid,
    output reg         u_rx_perr,
    output reg         u_rx_ferr,
    output wire        u_rx_overrun,
    output wire        u_tx_overflow,
    input  wire        esp_en,

    // ---- SPI side (mode 1) ----------------------------------------------------------------
    input  wire [7:0]  s_data,
    input  wire        s_dc,
    input  wire        s_valid,
    output wire        s_ready,
    output wire        s_idle,
    input  wire        oled_res,
    input  wire        oled_vbat,
    input  wire        oled_vdd,
    input  wire [1:0]  s_mode,         // v8: SPI mode {CPOL, CPHA}, read at reset and on s_apply
    input  wire        s_apply,        // v8: pulse: reload the SPI program with the new mode

    // ---- keypad side (mode 2) -------------------------------------------------------------
    output reg  [15:0] k_scan,         // one snapshot of all 16 keys, 0 = pressed
    output reg         k_valid,        // pulse: a new snapshot

    // ---- the header ------------------------------------------------------------------------
    output reg  [7:0]  hdr_out,
    output reg  [7:0]  hdr_oe,
    input  wire [7:0]  hdr_in
);
    localparam M_UART = 2'd0, M_SPI = 2'd1, M_KEY = 2'd2;
    wire is_uart = (mode_q == M_UART);
    wire is_spi  = (mode_q == M_SPI);
    wire is_key  = (mode_q == M_KEY);

    // ---- active configuration --------------------------------------------------------------
    reg [15:0] clkdiv;
    reg        par_en, par_odd, stop2;
    reg  [1:0] smode_q;                // v8: SPI mode in use {CPOL, CPHA}

    // ---- loader: writes the programs of the selected protocol ------------------------------
    reg        run;
    reg  [3:0] ld_addr;
    reg        imem_we;
    reg  [4:0] imem_addr;
    reg [15:0] w0, w1;
    wire [15:0] rom_tx, rom_rx, rom_key;

    // engine 0: UART transmit (prog 0), SPI transmit (prog 2, SPI mode 0) or keypad scan
    // v8: the SPI mode only changes the side-set bits (SCK levels) of four program words
    prog_rom u_rom0 (.prog(is_spi ? 2'd2 : 2'd0), .nine(par_en), .spi_mode(smode_q),
                     .addr({1'b0, ld_addr}), .word(rom_tx), .len());
    kpd_prog u_romk (.addr({1'b0, ld_addr}), .word(rom_key), .len());
    // engine 1: UART receive (prog 1); unused in the other modes
    prog_rom u_rom1 (.prog(2'd1), .nine(par_en), .spi_mode(2'd0),
                     .addr({1'b0, ld_addr}), .word(rom_rx), .len());

    localparam L_LATCH = 2'd0, L_WRITE = 2'd1, L_RUN = 2'd2;
    reg [1:0] lstate;

    always @(posedge clk) begin
        imem_we <= 1'b0;
        if (rst) begin
            lstate <= L_LATCH;  run <= 1'b0;  ld_addr <= 4'd0;
            mode_q <= (mode == 2'd3) ? M_UART : mode;  smode_q <= s_mode;
            clkdiv <= 16'd109;  par_en <= 1'b0;  par_odd <= 1'b0;  stop2 <= 1'b0;
        end else case (lstate)
            L_LATCH: begin
                run <= 1'b0;
                par_en <= 1'b0;  par_odd <= 1'b0;  stop2 <= 1'b0;
                case (mode_q)
                    M_UART: begin
                        clkdiv <= u_clkdiv;  par_en <= u_par_en;  par_odd <= u_par_odd;  stop2 <= u_stop2;
                    end
                    M_SPI:   begin clkdiv <= SPI_DIV[15:0]; smode_q <= s_mode; end
                    default: clkdiv <= KPD_DIV[15:0];
                endcase
                ld_addr <= 4'd0;  lstate <= L_WRITE;
            end
            L_WRITE: begin                       // one word per clock into both engines
                imem_we   <= 1'b1;
                imem_addr <= {1'b0, ld_addr};
                w0        <= is_key ? rom_key : rom_tx;
                w1        <= rom_rx;
                ld_addr   <= ld_addr + 4'd1;
                if (ld_addr == 4'd9) lstate <= L_RUN;   // the longest program has 10 words
            end
            L_RUN: begin
                if ((u_apply && is_uart) || (s_apply && is_spi)) begin run <= 1'b0; lstate <= L_LATCH; end
                else if (!imem_we) run <= 1'b1;
            end
            default: lstate <= L_LATCH;
        endcase
    end
    assign ready = run;

    // ---- engine 0: UART transmitter, SPI transmitter or keypad scanner ---------------------
    wire        e0_full, e0_empty, e0_rx_empty;
    wire [31:0] e0_rdata;
    wire [7:0]  e0_out, e0_oe;
    wire [4:0]  e0_pc;
    wire        u_par_bit = (^u_tx_data) ^ par_odd;
    wire        e0_wr     = is_spi  ? (s_valid && s_ready) :
                            is_uart ? (u_tx_valid && u_tx_ready) : 1'b0;
    wire [31:0] e0_word   = is_spi ? {s_dc, s_data, 23'd0} : {23'd0, u_par_bit, u_tx_data};
    wire        e0_rd     = run && is_key && !e0_rx_empty;

    pio_engine #(.FIFO_ABITS(FIFO_ABITS)) u_e0 (
        .clk(clk), .rst(rst), .en(run),
        .clkdiv(clkdiv), .wrap_bottom(5'd0),
        .wrap_top       (is_spi ? 5'd9 : is_key ? 5'd8 : (stop2 ? 5'd4 : 5'd3)),
        .out_base(3'd0), .out_count(4'd1),
        .set_base       (is_key ? 3'd0 : 3'd2),
        .set_count      (is_spi ? 3'd2 : is_key ? 3'd4 : 3'd0),
        .in_base        (is_key ? 3'd4 : 3'd0),
        .side_base      (is_spi ? 3'd1 : 3'd0),
        .jmp_pin(3'd0),
        .out_shift_right(is_uart), .in_shift_right(~is_key), .pull_thresh(6'd32),
        .pins_init      (is_spi ? {6'b000010, smode_q[1], 1'b0} : is_key ? 8'h0F : 8'h01),   // SPI CS high + SCK = CPOL, keypad columns high, UART TX high
        .pindirs_init   (is_uart ? 8'h01 : 8'h0F),
        .imem_we(imem_we), .imem_addr(imem_addr), .imem_wdata(w0),
        .txf_wr(e0_wr), .txf_wdata(e0_word), .txf_full(e0_full), .txf_empty(e0_empty),
        .rxf_rd(e0_rd), .rxf_rdata(e0_rdata), .rxf_empty(e0_rx_empty), .rxf_full(),
        .err_clr(1'b0), .rx_overrun(), .tx_underflow(), .tx_overflow(u_tx_overflow),
        .pins_in(hdr_in), .pins_out(e0_out), .pins_oe(e0_oe),
        .dbg_pc(e0_pc), .dbg_tick());

    assign u_tx_ready = run && is_uart && !e0_full;
    assign u_tx_idle  = e0_empty && (e0_pc == 5'd0);
    assign s_ready    = run && is_spi && !e0_full;
    assign s_idle     = e0_empty && (e0_pc == 5'd0);

    // keypad snapshots out of engine 0's RX FIFO
    always @(posedge clk) begin
        k_valid <= 1'b0;
        if (rst) k_scan <= 16'hFFFF;
        else if (e0_rd) begin k_valid <= 1'b1; k_scan <= e0_rdata[15:0]; end
    end

    // ---- engine 1: UART receiver -------------------------------------------------------------
    wire [31:0] e1_rdata;
    wire        e1_empty;
    wire        e1_rd = run && is_uart && !e1_empty;

    pio_engine #(.FIFO_ABITS(FIFO_ABITS)) u_e1 (
        .clk(clk), .rst(rst), .en(run && is_uart),
        .clkdiv(clkdiv), .wrap_bottom(5'd0), .wrap_top(5'd7),
        .out_base(3'd0), .out_count(4'd1), .set_base(3'd0), .set_count(3'd0),
        .in_base(3'd0), .side_base(3'd0), .jmp_pin(3'd0),
        .out_shift_right(1'b1), .in_shift_right(1'b1), .pull_thresh(6'd32),
        .pins_init(8'h00), .pindirs_init(8'h00),
        .imem_we(imem_we), .imem_addr(imem_addr), .imem_wdata(w1),
        .txf_wr(1'b0), .txf_wdata(32'd0), .txf_full(), .txf_empty(),
        .rxf_rd(e1_rd), .rxf_rdata(e1_rdata), .rxf_empty(e1_empty), .rxf_full(),
        .err_clr(1'b0), .rx_overrun(u_rx_overrun), .tx_underflow(), .tx_overflow(),
        .pins_in({7'd0, hdr_in[2]}), .pins_out(), .pins_oe(),
        .dbg_pc(), .dbg_tick());

    // received frame: [31] stop, (parity), data -- as in uart_port
    wire       f_stop = e1_rdata[31];
    wire       f_par  = e1_rdata[30];
    wire [7:0] f_data = par_en ? e1_rdata[29:22] : e1_rdata[30:23];

    always @(posedge clk) begin
        u_rx_valid <= 1'b0;
        if (rst) begin
            u_rx_data <= 8'd0;  u_rx_perr <= 1'b0;  u_rx_ferr <= 1'b0;
        end else if (e1_rd) begin
            u_rx_valid <= 1'b1;
            u_rx_data  <= f_data;
            u_rx_perr  <= par_en && ((^f_data) ^ f_par ^ par_odd);
            u_rx_ferr  <= !f_stop;
        end
    end

    // ---- engine pins -> header pins (the pin mapping of the selected protocol) ---------------
    always @(*) begin
        hdr_out = 8'h00;
        hdr_oe  = 8'h00;
        case (mode_q)
        M_UART: begin                                        // UART host for the Pmod ESP32
            hdr_out[1] = e0_oe[0] ? e0_out[0] : 1'b1;   hdr_oe[1] = 1'b1;   // TX
            hdr_out[3] = 1'b0;                          hdr_oe[3] = 1'b1;   // CTS low
            hdr_out[5] = esp_en;                        hdr_oe[5] = 1'b1;   // EN
            hdr_out[6] = 1'b0;                          hdr_oe[6] = 1'b1;   // SELECT low
        end
        M_SPI: begin                                         // SPI host for the Pmod OLED
            hdr_out[0] = e0_out[3];                     hdr_oe[0] = 1'b1;   // CS
            hdr_out[1] = e0_out[0];                     hdr_oe[1] = 1'b1;   // MOSI
            hdr_out[3] = e0_out[1];                     hdr_oe[3] = 1'b1;   // SCK
            hdr_out[4] = e0_out[2];                     hdr_oe[4] = 1'b1;   // D/C
            hdr_out[5] = oled_res;                      hdr_oe[5] = 1'b1;   // RES
            hdr_out[6] = oled_vbat;                     hdr_oe[6] = 1'b1;   // VBATC
            hdr_out[7] = oled_vdd;                      hdr_oe[7] = 1'b1;   // VDDC
        end
        default: begin                                       // keypad scanner for the Pmod KYPD
            hdr_out[3:0] = e0_out[3:0];                 hdr_oe[3:0] = e0_oe[3:0];   // COL4..COL1
            // pins 7..10 (ROW4..ROW1) stay inputs; the Pmod's pull-ups hold them high
        end
        endcase
    end
endmodule
