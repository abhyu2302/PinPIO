# Board guide

Bring the design up in the order below; each step needs the previous one to work. Build every top with `create_project.tcl` and choose it with `use_top <name>` in Vivado's Tcl Console (in a new Vivado session, `source pinpio_procs.tcl` first).

## Step 0: no Pmods at all (`selftest_top`)

Set a byte on SW0–SW7 and press BTNC (UART) or BTNU (SPI): the same byte comes back on LD0–LD7 through the engines. BTNR changes baud rate, parity, stop bits and SPI mode live; BTNL switches to external loopback (jumper wires JA1–JA2 and JB2–JB3); BTND shows the status LEDs (see `board/selftest_top.v`).

## Step 1: OLED alone (`oled_test_top`)

Pmod OLED in JB. The display shows SCREEN_A from `board/oled_test_top.v` (edit it to show your own text). SW0 switches to SCREEN_B, SW1 changes the SPI clock live, and the counter at the bottom right counts seconds. LD0 and LD1 are on.

## Step 2: the complete system (`pinpio_top`)

Pmod ESP32 in JA, Pmod OLED in JB, Pmod KYPD in JC, all on the full 12-pin header, pin 1 to pin 1. On the Pmod ESP32 set both SW1 switches (SPI and BOOT) to OFF. Board switches SW0–SW7 all down.

- OLED line 1 goes through `ESP32 reset`, `ESP32 booting`, `AT handshake`, `WiFi setup` and ends at `WiFi:8080 rdy`. LD0 turns on after a few seconds.
- Phone: join Wi-Fi **PinPIO**, password **pinpio123**, mobile data off. In a TCP client app connect to **192.168.4.1**, port **8080**, and send a text. It appears on the OLED; LD2 toggles with every message.
- Keypad: type a few keys (LD7 toggles per key, the bottom line shows `Key>…`), **E** deletes, **F** sends. The line appears in the phone app.

## Step 3: rotate

Set SW6:SW5 = 01; all LEDs blink. Move the keypad to JA, the ESP32 to JB and the OLED to JC, then press BTNR. Reconnect the phone app (the ESP32 restarted), send a message and type a keypad line. Then try SW6:SW5 = 10: OLED on JA, keypad on JB, ESP32 on JC. (11 behaves like 00.)

## Step 4: UART format and SPI mode

Set SW0–SW4 and press BTND. The FPGA tells the ESP32 the new format with `AT+UART_CUR` and re-programs its own UART engines to match; OLED line 4 shows it, e.g. `9600E2`.

Press BTNU to step the OLED port through SPI modes 0 → 1 → 2 → 3 → 0, BTNL to return to mode 0. For 3 s, LD1 = CPOL, LD0 = CPHA and LD7 = the SCK line. The OLED works in modes 0 and 3 and stays blank in modes 1 and 2, because the SSD1306 always reads on the rising edge.

## Controls and status

| Switch | Meaning |
|---|---|
| SW1:SW0 | 00 = 115,200, 01 = 9,600, 10 = 57,600, 11 = 230,400 baud |
| SW2 | 1 = parity on |
| SW3 | 1 = odd parity (0 = even) |
| SW4 | 1 = two stop bits |
| SW6:SW5 | header rotation, applied with BTNR |
| SW7 | raw view: OLED lines 2–3 show the characters the ESP32 sends (`|` = CR or LF) |

| LED | Meaning | LED | Meaning |
|---|---|---|---|
| LD0 | link ready | LD4 | parity error seen |
| LD1 | OLED running | LD5 | framing error seen |
| LD2 | toggles per message | LD6 | FIFO overrun seen |
| LD3 | toggles per received byte | LD7 | toggles per key press |

LD4–LD6 are sticky until the next BTND or BTNR, so even a single bad frame is visible.

## Pins

ZedBoard Hardware User's Guide, tables 13 and 16.

| Pmod pin | JA | JB | JC | UART (Pmod ESP32) | SPI (Pmod OLED) | Keypad (Pmod KYPD) |
|---|---|---|---|---|---|---|
| 1 | Y11 | W12 | AB7 | RTS (input, unused) | CS | COL4 (out) |
| 2 | AA11 | W11 | AB6 | TX to ESP32 RXD | MOSI | COL3 (out) |
| 3 | Y10 | V10 | Y4 | RX from ESP32 TXD | n/c | COL2 (out) |
| 4 | AA9 | W8 | AA4 | CTS, held low | SCK | COL1 (out) |
| 7 | AB11 | V12 | R6 | unused | D/C | ROW4 (in) |
| 8 | AB10 | W10 | T6 | EN | RES | ROW3 (in) |
| 9 | AB9 | V9 | T4 | SELECT, held low | VBATC (low = on) | ROW2 (in) |
| 10 | AA8 | V8 | U4 | unused | VDDC (low = on) | ROW1 (in) |

JC is listed in the pin order checked on our board (pin 1 = JC1_P = AB7); the Hardware User's Guide lists each pair the other way round. If your keypad on JC reads 1 as 5, set the generic `JC_SWAP = 1` and rebuild.

| Signal | FPGA pin | Where |
|---|---|---|
| clk | Y9 | 100 MHz oscillator |
| btnd, btnr | R16, R18 | buttons |
| sw[0..4], sw5, sw6, sw7 | F22, G22, H22, F21, H19, H18, H17, M15 | switches |

The Pmod headers are in bank 13 at 3.3 V (LVCMOS33) with weak pull-ups. The switches and buttons are in banks powered from VADJ (jumper J18); the XDC uses LVCMOS18 for the default 1.8 V setting. If J18 is at 2.5 V or 3.3 V, change LVCMOS18 in `board/pinpio_top.xdc` to LVCMOS25 or LVCMOS33.

## Troubleshooting

| What you see | Likely cause |
|---|---|
| OLED stays dark | Pmod in the wrong header or shifted by a pin; LD1 off means the design is not running |
| OLED blank after BTNU | SPI mode 1 or 2 is selected; press BTNL |
| OLED text mirrored or upside down | change `8'hA1` to `8'hA0` and/or `8'hC8` to `8'hC0` in `rtl/oled_ctrl.v` |
| `AT <baud> try…` cycling through all baud rates | no answer at any rate: Pmod ESP32 SPI or BOOT switch not OFF, Pmod not fully in its header, or no AT firmware. Flip SW7 to see what arrives |
| Stuck at `UART reconfig` | the ESP32 firmware did not accept the new format: set SW0–SW4 down and press BTND |
| Stuck at `WiFi setup` | a Wi-Fi command is refused; flip SW7 to read the ESP32's answers |
| Keypad does nothing | Pmod KYPD shifted by a pin, or not on the header SW6:SW5 assigns to it (bottom line `K@…`) |
| `Key: no TCP client` after F | the phone app is not connected; the line is kept, connect and press F again |
| Phone connected but nothing appears | the app is not a TCP client, or wrong address or port (192.168.4.1, 8080) |
| Negative slack in the timing summary | an old run: Reset Runs, then Generate Bitstream |
