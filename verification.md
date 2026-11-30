# Verification

Every testbench is self-checking: it compares the design's behaviour with the expected result, counts errors and prints one result line (`*** <name> PASS: … ***` or `*** <name> FAIL: … ***`). Peripheral models make the whole system run end to end in simulation:

- `sim/esp32_model.v`: answers AT commands, reports phone messages as `+IPD`, accepts `AT+CIPSEND`, and can boot at any baud rate.
- `sim/oled_model.v`: decodes the SPI stream into SSD1306 commands and pixels.
- `sim/kypd_model.v`: a 4 × 4 key matrix with contact bounce.

## Testbenches

| Testbench | What it proves | Checks |
|---|---|---|
| `tb_isa` | every instruction of the engine, cycle-exact | 76 |
| `tb_flags` | FIFO depth 8 and the three sticky error flags | 10 |
| `tb_prog_rom` | `prog_rom.v` and `programs/*.mem` are identical | 12 programs |
| `tb_uart_port` | 3 baud rates × parity none / even / odd × 1 / 2 stop bits; injected parity, framing, break, glitch and overrun errors | 192 |
| `tb_spi_port` | SPI modes 0–3, transmit and full duplex, 2.5 and 5 MHz | 93 |
| `tb_swap` | one engine changes UART → SPI → UART without reset | pass / fail |
| `tb_kypd` | keypad program, all 16 keys, E / F editing, 16-key limit, bounce ignored | 36 |
| `tb_oled` | OLED power-up order, both test screens pixel for pixel, live SPI clock change | pass / fail |
| `tb_selftest` | the no-Pmod board test: 4 formats × internal / external loopback | 55 |
| `tb_uart_hello_top` | the smallest board top | 2 messages |
| `tb_pinpio_top` | the whole system in all three rotations: bring-up, phone message to OLED pixels, keypad line with a delete sent over TCP, send with no TCP client, framing error, BTND, park and BTNR, SPI mode changes | 71 |

`tb_pinpio_top` has two parameters: `ESP_BIT`, the ESP32's bit time after boot (8681 ns = 115,200 baud; 104167 = 9,600, which exercises the baud search), and `SW`, the board switches (default `5'b00000` = 115,200 8N1; e.g. `5'b11111` = 230,400 baud, odd parity, two stop bits).

## Running them

**Icarus Verilog** (Verilog-2005 mode):

```sh
sh sim/run_all.sh
```

It runs all 11 testbenches in `sim_out/`, prints each result line and exits with an error if any fails. `tb_pinpio_top` takes several minutes. The same script runs in GitHub Actions on every push (`.github/workflows/simulate.yml`).

**Vivado:** `source create_project.tcl`, then Flow Navigator → Run Simulation → Run Behavioral Simulation. The Tcl Console prints the result line. To run another testbench, close the simulation, type `use_tb tb_uart_port` and run again.

## On the board

All demonstrations ran on a ZedBoard with one bitstream: phone messages on the OLED at all four baud rates, parity and two stop bits with no error LEDs, SPI modes 0–3 (OLED working in 0 and 3, blank in 1 and 2), all three rotations, and keypad lines received in the phone's TCP terminal.
