`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// font_rom: 5x7 character font for the OLED (ASCII 0x20 .. 0x7E).
//
//   Each character is 5 columns wide. One column is one byte: bit 0 is the top
//   pixel, bit 6 the bottom pixel of the letter, bit 7 is always 0 (line gap).
//   col = 0..4 selects the column; col = 5..7 returns 0 (the gap between letters).
//   Characters outside 0x20..0x7E are shown as blanks.
//   Purely combinational: Vivado turns the case statement into a small LUT ROM.
// -----------------------------------------------------------------------------
module font_rom (
    input  wire [7:0] ch,
    input  wire [2:0] col,
    output reg  [7:0] bits
);
    always @(*) begin
        case ({ch, col})
            // ' '
            {8'h20, 3'd0}: bits = 8'h00; {8'h20, 3'd1}: bits = 8'h00; {8'h20, 3'd2}: bits = 8'h00; {8'h20, 3'd3}: bits = 8'h00; {8'h20, 3'd4}: bits = 8'h00;
            // '!'
            {8'h21, 3'd0}: bits = 8'h00; {8'h21, 3'd1}: bits = 8'h00; {8'h21, 3'd2}: bits = 8'h5F; {8'h21, 3'd3}: bits = 8'h00; {8'h21, 3'd4}: bits = 8'h00;
            // '"'
            {8'h22, 3'd0}: bits = 8'h00; {8'h22, 3'd1}: bits = 8'h07; {8'h22, 3'd2}: bits = 8'h00; {8'h22, 3'd3}: bits = 8'h07; {8'h22, 3'd4}: bits = 8'h00;
            // '#'
            {8'h23, 3'd0}: bits = 8'h14; {8'h23, 3'd1}: bits = 8'h7F; {8'h23, 3'd2}: bits = 8'h14; {8'h23, 3'd3}: bits = 8'h7F; {8'h23, 3'd4}: bits = 8'h14;
            // '$'
            {8'h24, 3'd0}: bits = 8'h24; {8'h24, 3'd1}: bits = 8'h2A; {8'h24, 3'd2}: bits = 8'h7F; {8'h24, 3'd3}: bits = 8'h2A; {8'h24, 3'd4}: bits = 8'h12;
            // '%'
            {8'h25, 3'd0}: bits = 8'h23; {8'h25, 3'd1}: bits = 8'h13; {8'h25, 3'd2}: bits = 8'h08; {8'h25, 3'd3}: bits = 8'h64; {8'h25, 3'd4}: bits = 8'h62;
            // '&'
            {8'h26, 3'd0}: bits = 8'h36; {8'h26, 3'd1}: bits = 8'h49; {8'h26, 3'd2}: bits = 8'h55; {8'h26, 3'd3}: bits = 8'h22; {8'h26, 3'd4}: bits = 8'h50;
            // '''
            {8'h27, 3'd0}: bits = 8'h00; {8'h27, 3'd1}: bits = 8'h05; {8'h27, 3'd2}: bits = 8'h03; {8'h27, 3'd3}: bits = 8'h00; {8'h27, 3'd4}: bits = 8'h00;
            // '('
            {8'h28, 3'd0}: bits = 8'h00; {8'h28, 3'd1}: bits = 8'h1C; {8'h28, 3'd2}: bits = 8'h22; {8'h28, 3'd3}: bits = 8'h41; {8'h28, 3'd4}: bits = 8'h00;
            // ')'
            {8'h29, 3'd0}: bits = 8'h00; {8'h29, 3'd1}: bits = 8'h41; {8'h29, 3'd2}: bits = 8'h22; {8'h29, 3'd3}: bits = 8'h1C; {8'h29, 3'd4}: bits = 8'h00;
            // '*'
            {8'h2A, 3'd0}: bits = 8'h14; {8'h2A, 3'd1}: bits = 8'h08; {8'h2A, 3'd2}: bits = 8'h3E; {8'h2A, 3'd3}: bits = 8'h08; {8'h2A, 3'd4}: bits = 8'h14;
            // '+'
            {8'h2B, 3'd0}: bits = 8'h08; {8'h2B, 3'd1}: bits = 8'h08; {8'h2B, 3'd2}: bits = 8'h3E; {8'h2B, 3'd3}: bits = 8'h08; {8'h2B, 3'd4}: bits = 8'h08;
            // ','
            {8'h2C, 3'd0}: bits = 8'h00; {8'h2C, 3'd1}: bits = 8'h50; {8'h2C, 3'd2}: bits = 8'h30; {8'h2C, 3'd3}: bits = 8'h00; {8'h2C, 3'd4}: bits = 8'h00;
            // '-'
            {8'h2D, 3'd0}: bits = 8'h08; {8'h2D, 3'd1}: bits = 8'h08; {8'h2D, 3'd2}: bits = 8'h08; {8'h2D, 3'd3}: bits = 8'h08; {8'h2D, 3'd4}: bits = 8'h08;
            // '.'
            {8'h2E, 3'd0}: bits = 8'h00; {8'h2E, 3'd1}: bits = 8'h60; {8'h2E, 3'd2}: bits = 8'h60; {8'h2E, 3'd3}: bits = 8'h00; {8'h2E, 3'd4}: bits = 8'h00;
            // '/'
            {8'h2F, 3'd0}: bits = 8'h20; {8'h2F, 3'd1}: bits = 8'h10; {8'h2F, 3'd2}: bits = 8'h08; {8'h2F, 3'd3}: bits = 8'h04; {8'h2F, 3'd4}: bits = 8'h02;
            // '0'
            {8'h30, 3'd0}: bits = 8'h3E; {8'h30, 3'd1}: bits = 8'h51; {8'h30, 3'd2}: bits = 8'h49; {8'h30, 3'd3}: bits = 8'h45; {8'h30, 3'd4}: bits = 8'h3E;
            // '1'
            {8'h31, 3'd0}: bits = 8'h00; {8'h31, 3'd1}: bits = 8'h42; {8'h31, 3'd2}: bits = 8'h7F; {8'h31, 3'd3}: bits = 8'h40; {8'h31, 3'd4}: bits = 8'h00;
            // '2'
            {8'h32, 3'd0}: bits = 8'h42; {8'h32, 3'd1}: bits = 8'h61; {8'h32, 3'd2}: bits = 8'h51; {8'h32, 3'd3}: bits = 8'h49; {8'h32, 3'd4}: bits = 8'h46;
            // '3'
            {8'h33, 3'd0}: bits = 8'h21; {8'h33, 3'd1}: bits = 8'h41; {8'h33, 3'd2}: bits = 8'h45; {8'h33, 3'd3}: bits = 8'h4B; {8'h33, 3'd4}: bits = 8'h31;
            // '4'
            {8'h34, 3'd0}: bits = 8'h18; {8'h34, 3'd1}: bits = 8'h14; {8'h34, 3'd2}: bits = 8'h12; {8'h34, 3'd3}: bits = 8'h7F; {8'h34, 3'd4}: bits = 8'h10;
            // '5'
            {8'h35, 3'd0}: bits = 8'h27; {8'h35, 3'd1}: bits = 8'h45; {8'h35, 3'd2}: bits = 8'h45; {8'h35, 3'd3}: bits = 8'h45; {8'h35, 3'd4}: bits = 8'h39;
            // '6'
            {8'h36, 3'd0}: bits = 8'h3C; {8'h36, 3'd1}: bits = 8'h4A; {8'h36, 3'd2}: bits = 8'h49; {8'h36, 3'd3}: bits = 8'h49; {8'h36, 3'd4}: bits = 8'h30;
            // '7'
            {8'h37, 3'd0}: bits = 8'h01; {8'h37, 3'd1}: bits = 8'h71; {8'h37, 3'd2}: bits = 8'h09; {8'h37, 3'd3}: bits = 8'h05; {8'h37, 3'd4}: bits = 8'h03;
            // '8'
            {8'h38, 3'd0}: bits = 8'h36; {8'h38, 3'd1}: bits = 8'h49; {8'h38, 3'd2}: bits = 8'h49; {8'h38, 3'd3}: bits = 8'h49; {8'h38, 3'd4}: bits = 8'h36;
            // '9'
            {8'h39, 3'd0}: bits = 8'h06; {8'h39, 3'd1}: bits = 8'h49; {8'h39, 3'd2}: bits = 8'h49; {8'h39, 3'd3}: bits = 8'h29; {8'h39, 3'd4}: bits = 8'h1E;
            // ':'
            {8'h3A, 3'd0}: bits = 8'h00; {8'h3A, 3'd1}: bits = 8'h36; {8'h3A, 3'd2}: bits = 8'h36; {8'h3A, 3'd3}: bits = 8'h00; {8'h3A, 3'd4}: bits = 8'h00;
            // ';'
            {8'h3B, 3'd0}: bits = 8'h00; {8'h3B, 3'd1}: bits = 8'h56; {8'h3B, 3'd2}: bits = 8'h36; {8'h3B, 3'd3}: bits = 8'h00; {8'h3B, 3'd4}: bits = 8'h00;
            // '<'
            {8'h3C, 3'd0}: bits = 8'h08; {8'h3C, 3'd1}: bits = 8'h14; {8'h3C, 3'd2}: bits = 8'h22; {8'h3C, 3'd3}: bits = 8'h41; {8'h3C, 3'd4}: bits = 8'h00;
            // '='
            {8'h3D, 3'd0}: bits = 8'h14; {8'h3D, 3'd1}: bits = 8'h14; {8'h3D, 3'd2}: bits = 8'h14; {8'h3D, 3'd3}: bits = 8'h14; {8'h3D, 3'd4}: bits = 8'h14;
            // '>'
            {8'h3E, 3'd0}: bits = 8'h00; {8'h3E, 3'd1}: bits = 8'h41; {8'h3E, 3'd2}: bits = 8'h22; {8'h3E, 3'd3}: bits = 8'h14; {8'h3E, 3'd4}: bits = 8'h08;
            // '?'
            {8'h3F, 3'd0}: bits = 8'h02; {8'h3F, 3'd1}: bits = 8'h01; {8'h3F, 3'd2}: bits = 8'h51; {8'h3F, 3'd3}: bits = 8'h09; {8'h3F, 3'd4}: bits = 8'h06;
            // '@'
            {8'h40, 3'd0}: bits = 8'h32; {8'h40, 3'd1}: bits = 8'h49; {8'h40, 3'd2}: bits = 8'h79; {8'h40, 3'd3}: bits = 8'h41; {8'h40, 3'd4}: bits = 8'h3E;
            // 'A'
            {8'h41, 3'd0}: bits = 8'h7E; {8'h41, 3'd1}: bits = 8'h11; {8'h41, 3'd2}: bits = 8'h11; {8'h41, 3'd3}: bits = 8'h11; {8'h41, 3'd4}: bits = 8'h7E;
            // 'B'
            {8'h42, 3'd0}: bits = 8'h7F; {8'h42, 3'd1}: bits = 8'h49; {8'h42, 3'd2}: bits = 8'h49; {8'h42, 3'd3}: bits = 8'h49; {8'h42, 3'd4}: bits = 8'h36;
            // 'C'
            {8'h43, 3'd0}: bits = 8'h3E; {8'h43, 3'd1}: bits = 8'h41; {8'h43, 3'd2}: bits = 8'h41; {8'h43, 3'd3}: bits = 8'h41; {8'h43, 3'd4}: bits = 8'h22;
            // 'D'
            {8'h44, 3'd0}: bits = 8'h7F; {8'h44, 3'd1}: bits = 8'h41; {8'h44, 3'd2}: bits = 8'h41; {8'h44, 3'd3}: bits = 8'h22; {8'h44, 3'd4}: bits = 8'h1C;
            // 'E'
            {8'h45, 3'd0}: bits = 8'h7F; {8'h45, 3'd1}: bits = 8'h49; {8'h45, 3'd2}: bits = 8'h49; {8'h45, 3'd3}: bits = 8'h49; {8'h45, 3'd4}: bits = 8'h41;
            // 'F'
            {8'h46, 3'd0}: bits = 8'h7F; {8'h46, 3'd1}: bits = 8'h09; {8'h46, 3'd2}: bits = 8'h09; {8'h46, 3'd3}: bits = 8'h09; {8'h46, 3'd4}: bits = 8'h01;
            // 'G'
            {8'h47, 3'd0}: bits = 8'h3E; {8'h47, 3'd1}: bits = 8'h41; {8'h47, 3'd2}: bits = 8'h49; {8'h47, 3'd3}: bits = 8'h49; {8'h47, 3'd4}: bits = 8'h7A;
            // 'H'
            {8'h48, 3'd0}: bits = 8'h7F; {8'h48, 3'd1}: bits = 8'h08; {8'h48, 3'd2}: bits = 8'h08; {8'h48, 3'd3}: bits = 8'h08; {8'h48, 3'd4}: bits = 8'h7F;
            // 'I'
            {8'h49, 3'd0}: bits = 8'h00; {8'h49, 3'd1}: bits = 8'h41; {8'h49, 3'd2}: bits = 8'h7F; {8'h49, 3'd3}: bits = 8'h41; {8'h49, 3'd4}: bits = 8'h00;
            // 'J'
            {8'h4A, 3'd0}: bits = 8'h20; {8'h4A, 3'd1}: bits = 8'h40; {8'h4A, 3'd2}: bits = 8'h41; {8'h4A, 3'd3}: bits = 8'h3F; {8'h4A, 3'd4}: bits = 8'h01;
            // 'K'
            {8'h4B, 3'd0}: bits = 8'h7F; {8'h4B, 3'd1}: bits = 8'h08; {8'h4B, 3'd2}: bits = 8'h14; {8'h4B, 3'd3}: bits = 8'h22; {8'h4B, 3'd4}: bits = 8'h41;
            // 'L'
            {8'h4C, 3'd0}: bits = 8'h7F; {8'h4C, 3'd1}: bits = 8'h40; {8'h4C, 3'd2}: bits = 8'h40; {8'h4C, 3'd3}: bits = 8'h40; {8'h4C, 3'd4}: bits = 8'h40;
            // 'M'
            {8'h4D, 3'd0}: bits = 8'h7F; {8'h4D, 3'd1}: bits = 8'h02; {8'h4D, 3'd2}: bits = 8'h0C; {8'h4D, 3'd3}: bits = 8'h02; {8'h4D, 3'd4}: bits = 8'h7F;
            // 'N'
            {8'h4E, 3'd0}: bits = 8'h7F; {8'h4E, 3'd1}: bits = 8'h04; {8'h4E, 3'd2}: bits = 8'h08; {8'h4E, 3'd3}: bits = 8'h10; {8'h4E, 3'd4}: bits = 8'h7F;
            // 'O'
            {8'h4F, 3'd0}: bits = 8'h3E; {8'h4F, 3'd1}: bits = 8'h41; {8'h4F, 3'd2}: bits = 8'h41; {8'h4F, 3'd3}: bits = 8'h41; {8'h4F, 3'd4}: bits = 8'h3E;
            // 'P'
            {8'h50, 3'd0}: bits = 8'h7F; {8'h50, 3'd1}: bits = 8'h09; {8'h50, 3'd2}: bits = 8'h09; {8'h50, 3'd3}: bits = 8'h09; {8'h50, 3'd4}: bits = 8'h06;
            // 'Q'
            {8'h51, 3'd0}: bits = 8'h3E; {8'h51, 3'd1}: bits = 8'h41; {8'h51, 3'd2}: bits = 8'h51; {8'h51, 3'd3}: bits = 8'h21; {8'h51, 3'd4}: bits = 8'h5E;
            // 'R'
            {8'h52, 3'd0}: bits = 8'h7F; {8'h52, 3'd1}: bits = 8'h09; {8'h52, 3'd2}: bits = 8'h19; {8'h52, 3'd3}: bits = 8'h29; {8'h52, 3'd4}: bits = 8'h46;
            // 'S'
            {8'h53, 3'd0}: bits = 8'h46; {8'h53, 3'd1}: bits = 8'h49; {8'h53, 3'd2}: bits = 8'h49; {8'h53, 3'd3}: bits = 8'h49; {8'h53, 3'd4}: bits = 8'h31;
            // 'T'
            {8'h54, 3'd0}: bits = 8'h01; {8'h54, 3'd1}: bits = 8'h01; {8'h54, 3'd2}: bits = 8'h7F; {8'h54, 3'd3}: bits = 8'h01; {8'h54, 3'd4}: bits = 8'h01;
            // 'U'
            {8'h55, 3'd0}: bits = 8'h3F; {8'h55, 3'd1}: bits = 8'h40; {8'h55, 3'd2}: bits = 8'h40; {8'h55, 3'd3}: bits = 8'h40; {8'h55, 3'd4}: bits = 8'h3F;
            // 'V'
            {8'h56, 3'd0}: bits = 8'h1F; {8'h56, 3'd1}: bits = 8'h20; {8'h56, 3'd2}: bits = 8'h40; {8'h56, 3'd3}: bits = 8'h20; {8'h56, 3'd4}: bits = 8'h1F;
            // 'W'
            {8'h57, 3'd0}: bits = 8'h3F; {8'h57, 3'd1}: bits = 8'h40; {8'h57, 3'd2}: bits = 8'h38; {8'h57, 3'd3}: bits = 8'h40; {8'h57, 3'd4}: bits = 8'h3F;
            // 'X'
            {8'h58, 3'd0}: bits = 8'h63; {8'h58, 3'd1}: bits = 8'h14; {8'h58, 3'd2}: bits = 8'h08; {8'h58, 3'd3}: bits = 8'h14; {8'h58, 3'd4}: bits = 8'h63;
            // 'Y'
            {8'h59, 3'd0}: bits = 8'h07; {8'h59, 3'd1}: bits = 8'h08; {8'h59, 3'd2}: bits = 8'h70; {8'h59, 3'd3}: bits = 8'h08; {8'h59, 3'd4}: bits = 8'h07;
            // 'Z'
            {8'h5A, 3'd0}: bits = 8'h61; {8'h5A, 3'd1}: bits = 8'h51; {8'h5A, 3'd2}: bits = 8'h49; {8'h5A, 3'd3}: bits = 8'h45; {8'h5A, 3'd4}: bits = 8'h43;
            // '['
            {8'h5B, 3'd0}: bits = 8'h00; {8'h5B, 3'd1}: bits = 8'h7F; {8'h5B, 3'd2}: bits = 8'h41; {8'h5B, 3'd3}: bits = 8'h41; {8'h5B, 3'd4}: bits = 8'h00;
            // '\'
            {8'h5C, 3'd0}: bits = 8'h02; {8'h5C, 3'd1}: bits = 8'h04; {8'h5C, 3'd2}: bits = 8'h08; {8'h5C, 3'd3}: bits = 8'h10; {8'h5C, 3'd4}: bits = 8'h20;
            // ']'
            {8'h5D, 3'd0}: bits = 8'h00; {8'h5D, 3'd1}: bits = 8'h41; {8'h5D, 3'd2}: bits = 8'h41; {8'h5D, 3'd3}: bits = 8'h7F; {8'h5D, 3'd4}: bits = 8'h00;
            // '^'
            {8'h5E, 3'd0}: bits = 8'h04; {8'h5E, 3'd1}: bits = 8'h02; {8'h5E, 3'd2}: bits = 8'h01; {8'h5E, 3'd3}: bits = 8'h02; {8'h5E, 3'd4}: bits = 8'h04;
            // '_'
            {8'h5F, 3'd0}: bits = 8'h40; {8'h5F, 3'd1}: bits = 8'h40; {8'h5F, 3'd2}: bits = 8'h40; {8'h5F, 3'd3}: bits = 8'h40; {8'h5F, 3'd4}: bits = 8'h40;
            // '`'
            {8'h60, 3'd0}: bits = 8'h00; {8'h60, 3'd1}: bits = 8'h01; {8'h60, 3'd2}: bits = 8'h02; {8'h60, 3'd3}: bits = 8'h04; {8'h60, 3'd4}: bits = 8'h00;
            // 'a'
            {8'h61, 3'd0}: bits = 8'h20; {8'h61, 3'd1}: bits = 8'h54; {8'h61, 3'd2}: bits = 8'h54; {8'h61, 3'd3}: bits = 8'h54; {8'h61, 3'd4}: bits = 8'h78;
            // 'b'
            {8'h62, 3'd0}: bits = 8'h7F; {8'h62, 3'd1}: bits = 8'h48; {8'h62, 3'd2}: bits = 8'h44; {8'h62, 3'd3}: bits = 8'h44; {8'h62, 3'd4}: bits = 8'h38;
            // 'c'
            {8'h63, 3'd0}: bits = 8'h38; {8'h63, 3'd1}: bits = 8'h44; {8'h63, 3'd2}: bits = 8'h44; {8'h63, 3'd3}: bits = 8'h44; {8'h63, 3'd4}: bits = 8'h20;
            // 'd'
            {8'h64, 3'd0}: bits = 8'h38; {8'h64, 3'd1}: bits = 8'h44; {8'h64, 3'd2}: bits = 8'h44; {8'h64, 3'd3}: bits = 8'h48; {8'h64, 3'd4}: bits = 8'h7F;
            // 'e'
            {8'h65, 3'd0}: bits = 8'h38; {8'h65, 3'd1}: bits = 8'h54; {8'h65, 3'd2}: bits = 8'h54; {8'h65, 3'd3}: bits = 8'h54; {8'h65, 3'd4}: bits = 8'h18;
            // 'f'
            {8'h66, 3'd0}: bits = 8'h08; {8'h66, 3'd1}: bits = 8'h7E; {8'h66, 3'd2}: bits = 8'h09; {8'h66, 3'd3}: bits = 8'h01; {8'h66, 3'd4}: bits = 8'h02;
            // 'g'
            {8'h67, 3'd0}: bits = 8'h0C; {8'h67, 3'd1}: bits = 8'h52; {8'h67, 3'd2}: bits = 8'h52; {8'h67, 3'd3}: bits = 8'h52; {8'h67, 3'd4}: bits = 8'h3E;
            // 'h'
            {8'h68, 3'd0}: bits = 8'h7F; {8'h68, 3'd1}: bits = 8'h08; {8'h68, 3'd2}: bits = 8'h04; {8'h68, 3'd3}: bits = 8'h04; {8'h68, 3'd4}: bits = 8'h78;
            // 'i'
            {8'h69, 3'd0}: bits = 8'h00; {8'h69, 3'd1}: bits = 8'h44; {8'h69, 3'd2}: bits = 8'h7D; {8'h69, 3'd3}: bits = 8'h40; {8'h69, 3'd4}: bits = 8'h00;
            // 'j'
            {8'h6A, 3'd0}: bits = 8'h20; {8'h6A, 3'd1}: bits = 8'h40; {8'h6A, 3'd2}: bits = 8'h44; {8'h6A, 3'd3}: bits = 8'h3D; {8'h6A, 3'd4}: bits = 8'h00;
            // 'k'
            {8'h6B, 3'd0}: bits = 8'h7F; {8'h6B, 3'd1}: bits = 8'h10; {8'h6B, 3'd2}: bits = 8'h28; {8'h6B, 3'd3}: bits = 8'h44; {8'h6B, 3'd4}: bits = 8'h00;
            // 'l'
            {8'h6C, 3'd0}: bits = 8'h00; {8'h6C, 3'd1}: bits = 8'h41; {8'h6C, 3'd2}: bits = 8'h7F; {8'h6C, 3'd3}: bits = 8'h40; {8'h6C, 3'd4}: bits = 8'h00;
            // 'm'
            {8'h6D, 3'd0}: bits = 8'h7C; {8'h6D, 3'd1}: bits = 8'h04; {8'h6D, 3'd2}: bits = 8'h18; {8'h6D, 3'd3}: bits = 8'h04; {8'h6D, 3'd4}: bits = 8'h78;
            // 'n'
            {8'h6E, 3'd0}: bits = 8'h7C; {8'h6E, 3'd1}: bits = 8'h08; {8'h6E, 3'd2}: bits = 8'h04; {8'h6E, 3'd3}: bits = 8'h04; {8'h6E, 3'd4}: bits = 8'h78;
            // 'o'
            {8'h6F, 3'd0}: bits = 8'h38; {8'h6F, 3'd1}: bits = 8'h44; {8'h6F, 3'd2}: bits = 8'h44; {8'h6F, 3'd3}: bits = 8'h44; {8'h6F, 3'd4}: bits = 8'h38;
            // 'p'
            {8'h70, 3'd0}: bits = 8'h7C; {8'h70, 3'd1}: bits = 8'h14; {8'h70, 3'd2}: bits = 8'h14; {8'h70, 3'd3}: bits = 8'h14; {8'h70, 3'd4}: bits = 8'h08;
            // 'q'
            {8'h71, 3'd0}: bits = 8'h08; {8'h71, 3'd1}: bits = 8'h14; {8'h71, 3'd2}: bits = 8'h14; {8'h71, 3'd3}: bits = 8'h18; {8'h71, 3'd4}: bits = 8'h7C;
            // 'r'
            {8'h72, 3'd0}: bits = 8'h7C; {8'h72, 3'd1}: bits = 8'h08; {8'h72, 3'd2}: bits = 8'h04; {8'h72, 3'd3}: bits = 8'h04; {8'h72, 3'd4}: bits = 8'h08;
            // 's'
            {8'h73, 3'd0}: bits = 8'h48; {8'h73, 3'd1}: bits = 8'h54; {8'h73, 3'd2}: bits = 8'h54; {8'h73, 3'd3}: bits = 8'h54; {8'h73, 3'd4}: bits = 8'h20;
            // 't'
            {8'h74, 3'd0}: bits = 8'h04; {8'h74, 3'd1}: bits = 8'h3F; {8'h74, 3'd2}: bits = 8'h44; {8'h74, 3'd3}: bits = 8'h40; {8'h74, 3'd4}: bits = 8'h20;
            // 'u'
            {8'h75, 3'd0}: bits = 8'h3C; {8'h75, 3'd1}: bits = 8'h40; {8'h75, 3'd2}: bits = 8'h40; {8'h75, 3'd3}: bits = 8'h20; {8'h75, 3'd4}: bits = 8'h7C;
            // 'v'
            {8'h76, 3'd0}: bits = 8'h1C; {8'h76, 3'd1}: bits = 8'h20; {8'h76, 3'd2}: bits = 8'h40; {8'h76, 3'd3}: bits = 8'h20; {8'h76, 3'd4}: bits = 8'h1C;
            // 'w'
            {8'h77, 3'd0}: bits = 8'h3C; {8'h77, 3'd1}: bits = 8'h40; {8'h77, 3'd2}: bits = 8'h30; {8'h77, 3'd3}: bits = 8'h40; {8'h77, 3'd4}: bits = 8'h3C;
            // 'x'
            {8'h78, 3'd0}: bits = 8'h44; {8'h78, 3'd1}: bits = 8'h28; {8'h78, 3'd2}: bits = 8'h10; {8'h78, 3'd3}: bits = 8'h28; {8'h78, 3'd4}: bits = 8'h44;
            // 'y'
            {8'h79, 3'd0}: bits = 8'h0C; {8'h79, 3'd1}: bits = 8'h50; {8'h79, 3'd2}: bits = 8'h50; {8'h79, 3'd3}: bits = 8'h50; {8'h79, 3'd4}: bits = 8'h3C;
            // 'z'
            {8'h7A, 3'd0}: bits = 8'h44; {8'h7A, 3'd1}: bits = 8'h64; {8'h7A, 3'd2}: bits = 8'h54; {8'h7A, 3'd3}: bits = 8'h4C; {8'h7A, 3'd4}: bits = 8'h44;
            // '{'
            {8'h7B, 3'd0}: bits = 8'h00; {8'h7B, 3'd1}: bits = 8'h08; {8'h7B, 3'd2}: bits = 8'h36; {8'h7B, 3'd3}: bits = 8'h41; {8'h7B, 3'd4}: bits = 8'h00;
            // '|'
            {8'h7C, 3'd0}: bits = 8'h00; {8'h7C, 3'd1}: bits = 8'h00; {8'h7C, 3'd2}: bits = 8'h7F; {8'h7C, 3'd3}: bits = 8'h00; {8'h7C, 3'd4}: bits = 8'h00;
            // '}'
            {8'h7D, 3'd0}: bits = 8'h00; {8'h7D, 3'd1}: bits = 8'h41; {8'h7D, 3'd2}: bits = 8'h36; {8'h7D, 3'd3}: bits = 8'h08; {8'h7D, 3'd4}: bits = 8'h00;
            // '~'
            {8'h7E, 3'd0}: bits = 8'h08; {8'h7E, 3'd1}: bits = 8'h04; {8'h7E, 3'd2}: bits = 8'h08; {8'h7E, 3'd3}: bits = 8'h10; {8'h7E, 3'd4}: bits = 8'h08;
            default: bits = 8'h00;
        endcase
    end
endmodule
