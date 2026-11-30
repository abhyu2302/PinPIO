`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// oled_model: simulation model of the Pmod OLED (SSD1306, 128 x 32, 4-wire SPI).
//   - samples MOSI on the rising edge of SCK while CS is low (SPI mode 0)
//   - D/C low  = command: understands page (0xB0..B3) and column (0x0n / 0x1n)
//                addressing, display on/off, and swallows the argument byte of
//                two-byte commands
//   - D/C high = data: stored in a 4 x 128 byte picture memory, column auto-increments
//   - records the power-up order so a testbench can check it
//   show() prints the picture as ASCII art.
// -----------------------------------------------------------------------------
module oled_model (
    input wire cs, sck, mosi, dc, res, vbat, vdd
);
    reg [7:0] ram [0:511];             // [page * 128 + column], bit 0 = top pixel
    reg [7:0] sh;
    integer   nbits = 0, page = 0, col = 0, argleft = 0;
    integer   n_cmd = 0, n_data = 0, order_errors = 0;
    reg       display_on = 0, seen_reset = 0, seen_off = 0, seen_pump = 0;
    time      t_vbat = 0, t_on = 0;
    reg [7:0] last_cmd = 0;
    integer   i;

    initial for (i = 0; i < 512; i = i + 1) ram[i] = 8'hxx;

    always @(negedge res) if (vdd === 1'b0) seen_reset = 1;
    always @(negedge vbat) t_vbat = $time;
    always @(negedge cs) nbits = 0;

    always @(posedge sck) if (cs === 1'b0) begin
        sh = {sh[6:0], mosi};
        nbits = nbits + 1;
        if (nbits == 8) begin
            if (vdd !== 1'b0) begin
                order_errors = order_errors + 1;
                $display("OLED model: byte received while VDD is off");
            end
            if (dc === 1'b0) command(sh); else data(sh);
        end
    end

    task command(input [7:0] c);
        begin
            n_cmd = n_cmd + 1;
            if (argleft > 0) begin
                argleft = argleft - 1;
                if (last_cmd == 8'h8D && c == 8'h14) seen_pump = 1;
            end else begin
                last_cmd = c;
                casez (c)
                    8'b1011_00??: page = c[1:0];
                    8'b0000_????: col = (col & 8'hF0) | c[3:0];
                    8'b0001_????: col = (col & 8'h0F) | (c[3:0] << 4);
                    8'hAE: begin display_on = 0; seen_off = 1; end
                    8'hAF: begin
                        display_on = 1;  t_on = $time;
                        if (vbat !== 1'b0) begin
                            order_errors = order_errors + 1;
                            $display("OLED model: display on before VBAT");
                        end
                        if (!seen_reset || !seen_off || !seen_pump) begin
                            order_errors = order_errors + 1;
                            $display("OLED model: display on before reset / off / charge pump");
                        end
                    end
                    8'h81, 8'h8D, 8'hD9, 8'hDA, 8'h20, 8'hA8, 8'hD3, 8'hD5, 8'hDB: argleft = 1;
                    default: ;
                endcase
            end
        end
    endtask

    task data(input [7:0] d);
        begin
            n_data = n_data + 1;
            ram[page * 128 + (col & 127)] = d;
            col = (col + 1) & 127;
        end
    endtask

    integer r, c2;
    task show;
        begin
            $display("+%0s+", {128{"-"}});
            for (r = 0; r < 32; r = r + 1) begin
                $write("|");
                for (c2 = 0; c2 < 128; c2 = c2 + 1)
                    $write("%s", (ram[(r / 8) * 128 + c2][r % 8] === 1'b1) ? "#" : " ");
                $write("|\n");
            end
            $display("+%0s+", {128{"-"}});
        end
    endtask
endmodule
