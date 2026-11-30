`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// oled_ctrl: drives the Pmod OLED (SSD1306, 128 x 32 pixels) through spi_port.
//
//   It does two jobs, both by handing bytes to the SPI engine:
//   1. Power-up, in the order given in the Pmod OLED reference manual:
//        VDD on -> display off -> reset pulse -> configuration commands
//        -> first picture -> VBAT on -> wait 100 ms -> display on
//      (VDDC and VBATC are active low: 0 switches the supply on.)
//   2. After that it redraws the whole screen again and again. For each of the
//      4 pages (a page is 8 pixel rows = one text line) it sends
//        3 command bytes : page number, column 0
//        128 data bytes  : 21 characters x (5 font columns + 1 gap) + 2 blanks
//      The character comes from text_gen, its pixels from font_rom.
//
//   The module contains no SPI logic: it only produces {D/C, byte} pairs.
// -----------------------------------------------------------------------------
module oled_ctrl #(
    parameter CLK_PER_MS = 100_000     // clocks per millisecond (reduce in simulation only)
)(
    input  wire       clk,
    input  wire       rst,

    // to spi_port
    output reg  [7:0] tx_data,
    output reg        tx_dc,           // 0 = command, 1 = pixel data
    output reg        tx_valid,
    input  wire       tx_ready,
    input  wire       tx_idle,

    // to text_gen
    output wire [1:0] txt_line,
    output wire [4:0] txt_col,
    input  wire [7:0] txt_char,

    // Pmod OLED control pins
    output reg        oled_res,        // 0 = reset
    output reg        oled_vbat,       // 0 = display supply on
    output reg        oled_vdd,        // 0 = logic supply on

    output reg        init_done        // display is on, pictures are being drawn
);
    // ---- power-up script ------------------------------------------------------------------
    // each step: {operation, argument}
    localparam OP_CMD = 3'd0, OP_WAIT = 3'd1, OP_VDD = 3'd2, OP_RES = 3'd3,
               OP_VBAT = 3'd4, OP_FRAME = 3'd5, OP_DONE = 3'd6;

    function [10:0] script(input [4:0] i);
        case (i)
            5'd0:  script = {OP_VDD,   8'd0};     // logic supply on
            5'd1:  script = {OP_WAIT,  8'd1};     // 1 ms
            5'd2:  script = {OP_CMD,   8'hAE};    // display off
            5'd3:  script = {OP_RES,   8'd0};     // reset low
            5'd4:  script = {OP_WAIT,  8'd1};
            5'd5:  script = {OP_RES,   8'd1};     // reset high
            5'd6:  script = {OP_WAIT,  8'd1};
            5'd7:  script = {OP_CMD,   8'h8D};    // charge pump ...
            5'd8:  script = {OP_CMD,   8'h14};    // ... on
            5'd9:  script = {OP_CMD,   8'hD9};    // pre-charge period ...
            5'd10: script = {OP_CMD,   8'hF1};
            5'd11: script = {OP_CMD,   8'h81};    // contrast ...
            5'd12: script = {OP_CMD,   8'h0F};
            5'd13: script = {OP_CMD,   8'hA1};    // column order (segment remap)
            5'd14: script = {OP_CMD,   8'hC8};    // row order (COM scan direction)
            5'd15: script = {OP_CMD,   8'hDA};    // COM pin layout ...
            5'd16: script = {OP_CMD,   8'h20};
            5'd17: script = {OP_CMD,   8'h20};    // memory addressing mode ...
            5'd18: script = {OP_CMD,   8'h02};    // ... page mode
            5'd19: script = {OP_FRAME, 8'd0};     // draw the first picture (clears the RAM)
            5'd20: script = {OP_VBAT,  8'd0};     // display supply on
            5'd21: script = {OP_WAIT,  8'd100};   // 100 ms
            5'd22: script = {OP_CMD,   8'hAF};    // display on
            default: script = {OP_DONE, 8'd0};
        endcase
    endfunction

    // ---- state ----------------------------------------------------------------------------
    localparam S_STEP = 3'd0, S_SEND = 3'd1, S_WAIT = 3'd2, S_FRAME = 3'd3, S_GAP = 3'd4;
    reg [2:0]  state;
    reg [4:0]  step;
    reg [31:0] timer;
    reg [7:0]  wait_ms;

    // position inside a frame
    reg [1:0]  page;                   // 0..3 = text line
    reg [7:0]  idx;                    // 0..2 commands, 3..130 data bytes
    reg [4:0]  chr;                    // character in the line, 0..20 (21 = padding)
    reg [2:0]  sub;                    // column inside the character, 0..5

    wire [10:0] cur    = script(step);
    wire [2:0]  cur_op = cur[10:8];
    wire [7:0]  cur_arg = cur[7:0];

    assign txt_line = page;
    assign txt_col  = chr;

    wire [7:0] font_bits;
    font_rom u_font (.ch(txt_char), .col(sub), .bits(font_bits));

    // the byte to send at the current frame position
    reg [7:0] frame_byte;
    reg       frame_dc;
    always @(*) begin
        frame_dc = 1'b1;
        case (idx)
            8'd0:    begin frame_dc = 1'b0; frame_byte = {6'b101100, page}; end  // 0xB0 + page
            8'd1:    begin frame_dc = 1'b0; frame_byte = 8'h00; end              // column low nibble
            8'd2:    begin frame_dc = 1'b0; frame_byte = 8'h10; end              // column high nibble
            default: frame_byte = (chr <= 5'd20 && sub <= 3'd4) ? font_bits : 8'h00;
        endcase
    end

    always @(posedge clk) begin
        if (rst) begin
            state <= S_STEP;  step <= 5'd0;  timer <= 32'd0;  wait_ms <= 8'd0;
            tx_valid <= 1'b0;  tx_data <= 8'd0;  tx_dc <= 1'b0;
            oled_res <= 1'b1;  oled_vbat <= 1'b1;  oled_vdd <= 1'b1;   // supplies off
            init_done <= 1'b0;
            page <= 2'd0;  idx <= 8'd0;  chr <= 5'd0;  sub <= 3'd0;
        end else begin
            tx_valid <= 1'b0;
            case (state)
            // ------------------------------------------------ next step of the power-up script
            S_STEP: begin
                case (cur_op)
                    OP_CMD: begin tx_data <= cur_arg; tx_dc <= 1'b0; state <= S_SEND; end
                    OP_WAIT: begin wait_ms <= cur_arg; timer <= 32'd0; state <= S_WAIT; end
                    OP_VDD:  if (tx_idle) begin oled_vdd  <= 1'b0;       step <= step + 5'd1; end
                    OP_RES:  if (tx_idle) begin oled_res  <= cur_arg[0]; step <= step + 5'd1; end
                    OP_VBAT: if (tx_idle) begin oled_vbat <= 1'b0;       step <= step + 5'd1; end
                    OP_FRAME: begin
                        page <= 2'd0; idx <= 8'd0; chr <= 5'd0; sub <= 3'd0; state <= S_FRAME;
                    end
                    default: begin                       // OP_DONE: from now on only redraw
                        init_done <= 1'b1;
                        page <= 2'd0; idx <= 8'd0; chr <= 5'd0; sub <= 3'd0; state <= S_FRAME;
                    end
                endcase
            end
            // ------------------------------------------------ hand one command byte to the SPI port
            S_SEND: if (tx_ready && !tx_valid) begin
                tx_valid <= 1'b1;
                step     <= step + 5'd1;
                state    <= S_STEP;
            end
            // ------------------------------------------------ wait (starts when SPI is idle)
            S_WAIT: begin
                if (tx_idle || timer != 32'd0) begin     // start once queued bytes have left
                    if (timer == wait_ms * CLK_PER_MS - 1) begin
                        step <= step + 5'd1;  state <= S_STEP;
                    end else timer <= timer + 32'd1;
                end
            end
            // ------------------------------------------------ one full picture
            S_FRAME: if (tx_ready && !tx_valid) begin
                tx_valid <= 1'b1;
                tx_data  <= frame_byte;
                tx_dc    <= frame_dc;
                if (idx >= 8'd3) begin                   // advance inside the text line
                    if (sub == 3'd5) begin sub <= 3'd0; chr <= chr + 5'd1; end
                    else sub <= sub + 3'd1;
                end
                if (idx == 8'd130) begin                 // page finished
                    idx <= 8'd0;  chr <= 5'd0;  sub <= 3'd0;
                    page <= page + 2'd1;
                    if (page == 2'd3) begin
                        timer <= 32'd0;
                        if (init_done) state <= S_GAP;
                        else begin step <= step + 5'd1; state <= S_STEP; end
                    end
                end else idx <= idx + 8'd1;
            end
            // ------------------------------------------------ pause between pictures (10 ms)
            default: begin
                if (timer == 10 * CLK_PER_MS - 1) state <= S_FRAME;
                else timer <= timer + 32'd1;
            end
            endcase
        end
    end
endmodule
