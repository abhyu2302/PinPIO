`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// pio_engine: PinPIO programmable protocol engine (ISA v1.0, see docs/ISA_spec.md)
//
//   One instruction per tick, tick = clk / clkdiv. 32 x 16-bit instruction
//   memory loaded at runtime, X/Y scratch registers, OSR/ISR shift registers,
//   TX/RX FIFOs (depth 2**FIFO_ABITS, default 8), 1-bit optional side-set,
//   3-bit delay, sticky error flags (rx_overrun, tx_underflow, tx_overflow).
//
//   Instruction word: [15:13] opcode | [12] SS | [11] SV | [10:8] delay | [7:0] operands
// -----------------------------------------------------------------------------
module pio_engine #(
    parameter FIFO_ABITS = 3           // FIFO depth = 2**FIFO_ABITS words
)(
    input  wire        clk,
    input  wire        rst,            // synchronous, active high
    input  wire        en,             // 1 = run; 0 = halt, restart at wrap_bottom

    // ---- configuration --------------------------------------------------------
    input  wire [15:0] clkdiv,         // tick every clkdiv clocks (0 treated as 1)
    input  wire [4:0]  wrap_bottom,
    input  wire [4:0]  wrap_top,
    input  wire [2:0]  out_base,
    input  wire [3:0]  out_count,      // 1..8 pins written by OUT/MOV PINS
    input  wire [2:0]  set_base,
    input  wire [2:0]  set_count,      // 0..5 pins written by SET PINS
    input  wire [2:0]  in_base,
    input  wire [2:0]  side_base,
    input  wire [2:0]  jmp_pin,
    input  wire        out_shift_right,
    input  wire        in_shift_right,
    input  wire [5:0]  pull_thresh,    // OSR empty when shifted >= this (0 = 32)
    input  wire [7:0]  pins_init,
    input  wire [7:0]  pindirs_init,

    // ---- instruction memory write port ---------------------------------------
    input  wire        imem_we,
    input  wire [4:0]  imem_addr,
    input  wire [15:0] imem_wdata,

    // ---- host side of the FIFOs -------------------------------------------------
    input  wire        txf_wr,
    input  wire [31:0] txf_wdata,
    output wire        txf_full,
    output wire        txf_empty,
    input  wire        rxf_rd,
    output wire [31:0] rxf_rdata,
    output wire        rxf_empty,
    output wire        rxf_full,

    // ---- sticky error flags (cleared by rst or err_clr) -------------------------
    input  wire        err_clr,
    output reg         rx_overrun,     // PUSH (no-block) found the RX FIFO full: word lost
    output reg         tx_underflow,   // PULL (no-block) found the TX FIFO empty
    output reg         tx_overflow,    // host wrote the TX FIFO while it was full: word lost

    // ---- pins ------------------------------------------------------------------
    input  wire [7:0]  pins_in,
    output reg  [7:0]  pins_out,
    output reg  [7:0]  pins_oe,        // 1 = output

    // ---- debug -----------------------------------------------------------------
    output wire [4:0]  dbg_pc,
    output wire        dbg_tick
);
    // ---------------------------------------------------------------------------
    // Opcodes
    // ---------------------------------------------------------------------------
    localparam OP_JMP  = 3'b000, OP_WAIT = 3'b001, OP_IN  = 3'b010, OP_OUT = 3'b011,
               OP_PP   = 3'b100, OP_MOV  = 3'b101, OP_SET = 3'b110, OP_NOP = 3'b111;

    // ---------------------------------------------------------------------------
    // Instruction memory (distributed RAM), initialised to NOP
    // ---------------------------------------------------------------------------
    (* ram_style = "distributed" *) reg [15:0] imem [0:31];
    integer k;
    initial for (k = 0; k < 32; k = k + 1) imem[k] = 16'hE000;
    always @(posedge clk) if (imem_we) imem[imem_addr] <= imem_wdata;

    // v7.1: registered instruction fetch. instr_q always holds imem[pc]: every clock it
    // loads the word at the address the PC is about to take (pc_d, below), so the
    // instruction memory read is no longer in the same clock as decode and execute.
    // Behaviour is unchanged at every clkdiv; only the timing path is shorter.
    reg [15:0] instr_q = 16'hE000;

    // ---------------------------------------------------------------------------
    // State
    // ---------------------------------------------------------------------------
    reg [4:0]  pc;
    reg [2:0]  dly;
    reg [31:0] x, y, osr, isr;
    reg [5:0]  osr_cnt, isr_cnt;
    reg [15:0] div_cnt;

    // 2-flop synchroniser on every input pin
    reg [7:0] in_s1, in_s2;
    always @(posedge clk) begin
        in_s1 <= pins_in;
        in_s2 <= in_s1;
    end

    // ---------------------------------------------------------------------------
    // Clock divider -> tick (clock enable, not a derived clock)
    // ---------------------------------------------------------------------------
    // v7.1: clkdiv - 1 is registered, so the tick compare has no subtractor in front of
    // it. clkdiv only changes while the engine is disabled (all ports reload it then).
    reg  [15:0] div_m1 = 16'd0;
    always @(posedge clk) div_m1 <= (clkdiv == 16'd0) ? 16'd0 : clkdiv - 16'd1;
    wire        tick = (div_cnt == div_m1);
    wire        exec = en && tick && (dly == 3'd0);

    always @(posedge clk) begin
        if (rst || !en || tick) div_cnt <= 16'd0;
        else                    div_cnt <= div_cnt + 16'd1;
    end

    // ---------------------------------------------------------------------------
    // FIFOs
    // ---------------------------------------------------------------------------
    wire [31:0] txf_dout;
    reg         txf_pop, rxf_push;
    reg  [31:0] rxf_din;

    pio_fifo #(.W(32), .ABITS(FIFO_ABITS)) u_txf (
        .clk(clk), .rst(rst),
        .wr_en(txf_wr), .wdata(txf_wdata), .full(txf_full),
        .rd_en(exec & txf_pop), .rdata(txf_dout), .empty(txf_empty));

    pio_fifo #(.W(32), .ABITS(FIFO_ABITS)) u_rxf (
        .clk(clk), .rst(rst),
        .wr_en(exec & rxf_push), .wdata(rxf_din), .full(rxf_full),
        .rd_en(rxf_rd), .rdata(rxf_rdata), .empty(rxf_empty));

    // ---------------------------------------------------------------------------
    // Decode
    // ---------------------------------------------------------------------------
    wire [15:0] instr  = instr_q;      // = imem[pc], registered (v7.1)
    wire [2:0]  op     = instr[15:13];
    wire        ss_en  = instr[12];
    wire        ss_val = instr[11];
    wire [2:0]  delay  = instr[10:8];
    wire [2:0]  fa     = instr[7:5];
    wire [4:0]  fb     = instr[4:0];
    wire [5:0]  nbits  = (fb == 5'd0) ? 6'd32 : {1'b0, fb};
    wire [5:0]  pth    = (pull_thresh == 6'd0) ? 6'd32 : pull_thresh;
    wire        osre   = (osr_cnt >= pth);
    wire [2:0]  wait_idx = in_base + instr[2:0];       // wraps modulo 8

    // ---------------------------------------------------------------------------
    // Helpers
    // ---------------------------------------------------------------------------
    function [31:0] mask;                 // n low ones, n = 1..32
        input [5:0] n;
        mask = (n >= 6'd32) ? 32'hFFFF_FFFF : ((32'h1 << n) - 32'h1);
    endfunction

    function [31:0] bitrev;
        input [31:0] v;
        integer i;
        for (i = 0; i < 32; i = i + 1) bitrev[i] = v[31 - i];
    endfunction

    function [5:0] sat_add;               // saturating shift counter
        input [5:0] a, b;
        reg [6:0] s;
        begin
            s = a + b;
            sat_add = (s > 7'd32) ? 6'd32 : s[5:0];
        end
    endfunction

    // input pins rotated so that bit 0 = pin in_base
    reg [31:0] pins_rot;
    integer r;
    always @(*) begin
        pins_rot = 32'd0;
        for (r = 0; r < 8; r = r + 1) pins_rot[r] = in_s2[(in_base + r) % 8];
    end

    // ---------------------------------------------------------------------------
    // Execute (combinational next-state)
    // ---------------------------------------------------------------------------
    reg [31:0] n_x, n_y, n_osr, n_isr, src, data;
    reg [5:0]  n_osr_cnt, n_isr_cnt;
    reg [7:0]  n_pins, n_oe;
    reg        stall, jump, cond;
    integer    i;

    always @(*) begin
        n_x = x;  n_y = y;
        n_osr = osr;  n_osr_cnt = osr_cnt;
        n_isr = isr;  n_isr_cnt = isr_cnt;
        n_pins = pins_out;  n_oe = pins_oe;
        stall = 1'b0;  jump = 1'b0;  cond = 1'b0;
        txf_pop = 1'b0;  rxf_push = 1'b0;  rxf_din = isr;
        src = 32'd0;  data = 32'd0;

        case (op)
        // ---------------------------------------------------------------- JMP
        OP_JMP: begin
            case (fa)
                3'd0: cond = 1'b1;
                3'd1: cond = (x == 32'd0);
                3'd2: begin cond = (x != 32'd0); n_x = x - 32'd1; end
                3'd3: cond = (y == 32'd0);
                3'd4: begin cond = (y != 32'd0); n_y = y - 32'd1; end
                3'd5: cond = (x != y);
                3'd6: cond = in_s2[jmp_pin];
                3'd7: cond = !osre;
            endcase
            jump = cond;
        end
        // ---------------------------------------------------------------- WAIT
        OP_WAIT: stall = (in_s2[wait_idx] != instr[7]);
        // ---------------------------------------------------------------- IN
        OP_IN: begin
            case (fa)
                3'd0:    src = pins_rot;
                3'd1:    src = x;
                3'd2:    src = y;
                default: src = 32'd0;
            endcase
            src = src & mask(nbits);
            if (in_shift_right) n_isr = (isr >> nbits) | (src << (6'd32 - nbits));
            else                n_isr = (isr << nbits) | src;
            n_isr_cnt = sat_add(isr_cnt, nbits);
        end
        // ---------------------------------------------------------------- OUT
        OP_OUT: begin
            if (out_shift_right) begin
                data  = osr & mask(nbits);
                n_osr = osr >> nbits;
            end else begin
                data  = osr >> (6'd32 - nbits);
                n_osr = osr << nbits;
            end
            n_osr_cnt = sat_add(osr_cnt, nbits);
            case (fa)
                3'd0: for (i = 0; i < 8; i = i + 1)
                          if (i < out_count) n_pins[(out_base + i) % 8] = data[i];
                3'd1: n_x = data;
                3'd2: n_y = data;
                3'd4: for (i = 0; i < 8; i = i + 1)
                          if (i < out_count) n_oe[(out_base + i) % 8] = data[i];
                default: ;                       // NULL: discard
            endcase
        end
        // ---------------------------------------------------------------- PUSH / PULL
        OP_PP: begin
            if (instr[7]) begin                  // PULL
                if (!txf_empty) begin
                    n_osr = txf_dout;  n_osr_cnt = 6'd0;  txf_pop = 1'b1;
                end else if (instr[5]) stall = 1'b1;
                else begin
                    n_osr = x;  n_osr_cnt = 6'd0;
                end
            end else begin                       // PUSH
                if (!rxf_full) begin
                    rxf_push = 1'b1;  rxf_din = isr;
                    n_isr = 32'd0;  n_isr_cnt = 6'd0;
                end else if (instr[5]) stall = 1'b1;
                else begin
                    n_isr = 32'd0;  n_isr_cnt = 6'd0;
                end
            end
        end
        // ---------------------------------------------------------------- MOV
        OP_MOV: begin
            case (instr[2:0])
                3'd0:    src = pins_rot;
                3'd1:    src = x;
                3'd2:    src = y;
                3'd4:    src = isr;
                3'd5:    src = osr;
                default: src = 32'd0;
            endcase
            case (instr[4:3])
                2'd1:    src = ~src;
                2'd2:    src = bitrev(src);
                default: ;
            endcase
            case (fa)
                3'd0: for (i = 0; i < 8; i = i + 1)
                          if (i < out_count) n_pins[(out_base + i) % 8] = src[i];
                3'd1: n_x = src;
                3'd2: n_y = src;
                3'd3: begin n_isr = src; n_isr_cnt = 6'd0; end
                3'd4: begin n_osr = src; n_osr_cnt = 6'd0; end
                3'd5: for (i = 0; i < 8; i = i + 1)
                          if (i < out_count) n_oe[(out_base + i) % 8] = src[i];
                default: ;
            endcase
        end
        // ---------------------------------------------------------------- SET
        OP_SET: begin
            case (fa)
                3'd0: for (i = 0; i < 5; i = i + 1)
                          if (i < set_count) n_pins[(set_base + i) % 8] = fb[i];
                3'd1: n_x = {27'd0, fb};
                3'd2: n_y = {27'd0, fb};
                3'd4: for (i = 0; i < 5; i = i + 1)
                          if (i < set_count) n_oe[(set_base + i) % 8] = fb[i];
                default: ;
            endcase
        end
        // ---------------------------------------------------------------- NOP
        default: ;
        endcase

        // side-set overrides any other write to its pin
        if (ss_en) n_pins[side_base] = ss_val;
    end

    // ---------------------------------------------------------------------------
    // Next PC and registered fetch (v7.1)
    // ---------------------------------------------------------------------------
    wire [4:0] pc_d = (rst || !en)     ? wrap_bottom :
                      (exec && !stall) ? (jump ? fb : (pc == wrap_top) ? wrap_bottom : pc + 5'd1) :
                                         pc;
    always @(posedge clk)
        instr_q <= (imem_we && imem_addr == pc_d) ? imem_wdata : imem[pc_d];

    // ---------------------------------------------------------------------------
    // Sequential update
    // ---------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst || !en) begin
            pc       <= wrap_bottom;
            dly      <= 3'd0;
            x        <= 32'd0;   y       <= 32'd0;
            osr      <= 32'd0;   osr_cnt <= 6'd32;    // OSR starts empty
            isr      <= 32'd0;   isr_cnt <= 6'd0;
            pins_out <= pins_init;
            pins_oe  <= pindirs_init;
        end else if (exec) begin
            if (stall) begin
                // stalled: only side-set takes effect, PC holds
                if (ss_en) pins_out[side_base] <= ss_val;
            end else begin
                x <= n_x;  y <= n_y;
                osr <= n_osr;  osr_cnt <= n_osr_cnt;
                isr <= n_isr;  isr_cnt <= n_isr_cnt;
                pins_out <= n_pins;
                pins_oe  <= n_oe;
                dly <= delay;
                pc  <= pc_d;
            end
        end else if (en && tick && dly != 3'd0) begin
            dly <= dly - 3'd1;
        end
    end

    // ---------------------------------------------------------------------------
    // Sticky error flags
    // ---------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst || err_clr) begin
            rx_overrun   <= 1'b0;
            tx_underflow <= 1'b0;
            tx_overflow  <= 1'b0;
        end else begin
            if (exec && op == OP_PP && !instr[7] && !instr[5] && rxf_full)  rx_overrun   <= 1'b1;
            if (exec && op == OP_PP &&  instr[7] && !instr[5] && txf_empty) tx_underflow <= 1'b1;
            if (txf_wr && txf_full)                                         tx_overflow  <= 1'b1;
        end
    end

    assign dbg_pc   = pc;
    assign dbg_tick = tick;
endmodule
