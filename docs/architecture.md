# PinPIO architecture

PinPIO is a hierarchy of state machines in three layers:

1. **Top level** (`board/pinpio_top.v`): runs the whole system, picks the rotation and the SPI mode.
2. **Byte-level controllers** (`esp_link`, `oled_ctrl`, `kypd_ctrl`, `text_gen`): work only with whole bytes and never touch a pin.
3. **Ports** (`pmod_port`, one per header): a loader and two engines each. Every engine is itself a programmable state machine.

Controllers and engines exchange data only through the engines' TX and RX FIFOs.

![Data flow, default rotation](images/data_flow.png)

## Data paths

**Phone → OLED (UART in, SPI out)**

1. The phone sends text over TCP to the ESP32, which prints `+IPD,<link>,<len>:<text>` on its UART.
2. The UART RX engine samples each bit in its middle and pushes each byte into its RX FIFO; the port checks parity and the stop bit.
3. `esp_link`'s parser strips the `+IPD` header and passes exactly `<len>` bytes to `text_gen`.
4. `oled_ctrl` asks `text_gen` and `font_rom` for each character's pixels and queues the bytes for the SPI engine.
5. The SPI engine clocks them into the SSD1306 at 5 MHz.

**Keypad → phone (keypad scan in, UART out)**

1. The keypad engine pushes a 16-bit snapshot of all keys every 11 ms.
2. `kypd_ctrl` accepts a snapshot after three identical scans, turns a press into one key and builds a line (E deletes, F sends).
3. `esp_link` sends `AT+CIPSEND=<link>,<n>`, waits for `>`, sends the line plus CR LF and waits for `SEND OK`.
4. Every byte leaves through the UART TX engine; the ESP32 forwards the line to the phone.

## Top level

The global reset is `rst = ~por[4] | parked`.

| State | What happens | Leaves when |
|---|---|---|
| BOOT | first 3 clocks; the rotation is copied from SW6:SW5 | → RESET |
| RESET | `rst` = 1 for 16 clocks; each port latches its protocol, `esp_link` latches SW0–SW4 | → RUN |
| RUN | everything works | BTND → RESET; SW6:SW5 changed → PARKED |
| PARKED | `rst` = 1, every header pin high-impedance, all LEDs blink | BTNR → RESET with the new rotation |

BTNU / BTNL change the SPI mode without a global reset: a one-clock `spi_apply` pulse reloads only the SPI port, `oled_hold` restarts the OLED power-up, and for 3 s the LEDs show {SCK line, CPOL, CPHA}. UART and keypad keep running.

## Port loader

Each `pmod_port` has a three-state loader:

| State | What happens | Clocks |
|---|---|---|
| L_LATCH | choose clkdiv and options: UART 109 / 1,302 / 217 / 54 + parity + stop bits; SPI 5 + mode; keypad 25,000 | 1 |
| L_WRITE | write one 16-bit word per clock into both engines' instruction memories (addresses 0–9) | 10 |
| L_RUN | release the engines (`run` = 1); they start at word 0 | until `u_apply` or `s_apply` |

`u_apply` comes from `esp_link` (baud search and `AT+UART_CUR`); `s_apply` from BTNU / BTNL. A reload takes about 12 clocks (120 ns).

Pin map per protocol (Pmod pins 5, 6, 11, 12 are ground and 3.3 V):

| Pmod pin | UART (Pmod ESP32) | SPI (Pmod OLED) | Keypad (Pmod KYPD) |
|---|---|---|---|
| 1 | RTS, unused | CS | COL4, output |
| 2 | TX (engine 0) | MOSI | COL3, output |
| 3 | RX (engine 1) | not connected | COL2, output |
| 4 | CTS, held low | SCK (side-set) | COL1, output |
| 7 | unused | D/C | ROW4, input |
| 8 | EN | RES | ROW3, input |
| 9 | SELECT, held low | VBATC | ROW2, input |
| 10 | unused | VDDC | ROW1, input |

## Engine

![Inside one PinPIO engine](images/engine.png)

The **program counter is the state register** and the **instruction memory is the next-state and output table**. On every 100 MHz clock the engine is in one of five conditions:

| Condition | Test | What happens |
|---|---|---|
| Halted | `en` = 0 | PC held at `wrap_bottom` |
| Between ticks | `tick` = 0 | the divider counts |
| Delaying | `tick` and `dly` ≠ 0 | the delay counts down |
| Executing | `exec = en && tick && dly == 0` | the instruction runs, `dly` loads its delay, PC moves on |
| Stalled | `exec` but the instruction cannot finish | PC holds; side-set still applies |

An instruction stalls on `WAIT` (pin not at the level yet), `PULL block` with an empty TX FIFO, or `PUSH block` with a full RX FIFO. The next PC is the JMP target if the condition is true, `wrap_bottom` at `wrap_top`, otherwise PC + 1. The next instruction is read one clock early (`instr_q <= imem[pc_d]`), which keeps the memory read out of the execute cycle and lets the design meet 100 MHz.

## The programs

**UART transmit** (TX is the side-set pin; 8 ticks per bit)

```text
0  pull  block   side 1 [7]   ; stop bit / idle (high)
1  set   x, 7    side 0 [7]   ; start bit (low); x = 8 with parity on
2  out   pins, 1              ; one data bit, LSB first
3  jmp   x--, 2         [6]
4  nop           side 1 [7]   ; second stop bit (wrap point moves to 4)
```

**UART receive** (samples 4 ticks into the start bit, then every 8 ticks)

```text
0  wait  0 pin 0              ; start-bit edge
1  set   x, 7       [2]
2  jmp   pin, 0               ; still high mid-start = glitch, start again
3  nop              [6]       ; to the middle of bit 0
4  in    pins, 1              ; sample a bit
5  jmp   x--, 4     [6]
6  in    pins, 1              ; sample the stop bit (framing check)
7  push  noblock              ; deliver the byte
```

**SPI transmit with D/C** (SCK is the side-set pin; 4 ticks per bit; `si` = CPOL, `sa` = CPOL XOR CPHA, `sb` = NOT `sa`)

```text
0  pull  block       side si  ; idle clock level
1  out   x, 1                 ; x = D/C flag
2  jmp   !x, 5                ; 0 = command
3  set   pins, 0b01           ; D/C = 1, CS = 0
4  jmp   6
5  set   pins, 0b00           ; D/C = 0, CS = 0
6  set   y, 7                 ; 8 bits
7  out   pins, 1     side sa [1]   ; MOSI changes here
8  jmp   y--, 7      side sb [1]   ; the opposite SCK level
9  set   pins, 0b10  side si  ; CS = 1, clock back to idle
```

Only words 0, 7, 8 and 9 change between SPI modes.

| Mode | CPOL | CPHA | SCK idle | Data read on | Pmod OLED |
|---|---|---|---|---|---|
| 0 | 0 | 0 | low | rising edge | works |
| 1 | 0 | 1 | low | falling edge | blank |
| 2 | 1 | 0 | high | falling edge | blank |
| 3 | 1 | 1 | high | rising edge | works |

**Keypad scan** (clkdiv 25,000: 44 ticks = 11 ms per scan)

```text
0  set   pins, 0b0111  [7]    ; column 1 low, let the rows settle
1  in    pins, 4              ; read 4 rows
2  set   pins, 0b1011  [7]    ; column 2 low
3  in    pins, 4
4  set   pins, 0b1101  [7]    ; column 3 low
5  in    pins, 4
6  set   pins, 0b1110  [7]    ; column 4 low
7  in    pins, 4
8  push  noblock       [7]    ; 16-bit snapshot to the RX FIFO
```

## Controllers

### esp_link

Three state machines share the UART. The parser and sender run only once the sequencer reaches S_RUN.

**Sequencer:** S_RESET (EN low 100 ms) → S_BOOT (wait for `ready`, ≤ 3 s) → S_SEND ⇄ S_WAIT for each command → S_RUN. S_RECFG reloads the UART engines.

| No. | Command | Purpose |
|---|---|---|
| 0 | `AT` | link test; unanswered 3 times → next baud rate (115,200 → 9,600 → 57,600 → 230,400) |
| 1 | `ATE0` | echo off |
| 2 | `AT+UART_CUR=<baud>,8,<stop>,<parity>,0` | new UART format (skipped when the switches ask for 8N1 at the rate already found); the FPGA follows after 300 ms |
| 3 | `AT` | link test in the new format |
| 4–7 | `AT+CWMODE=2`, `AT+CWSAP="PinPIO",…`, `AT+CIPMUX=1`, `AT+CIPSERVER=1,8080` | Wi-Fi access point and TCP server |

A timeout (1 s, or 4 s for Wi-Fi commands) or `ERROR` resends the command.

**Parser:** P_IDLE (`+IPD,`) → P_SKIP (link number) → P_LEN (decimal length, `:`) → P_DATA (exactly `<len>` bytes to `text_gen`).

**Sender:** K_IDLE (`key_send`) → K_CMD (`AT+CIPSEND`) → K_PROMPT (`>`) → K_DATA (line + CR LF) → K_ACK (`SEND OK`).

### oled_ctrl

S_STEP walks the power-up script from the Pmod OLED manual: VDD on → display off → reset pulse → charge pump, pre-charge, contrast, segment and COM order, page mode → first frame → VBAT on → 100 ms → display on. Then S_FRAME ⇄ S_GAP redraws forever: per page, 3 commands and 128 data bytes (21 characters × 6 columns + 2), then a 10 ms pause.

### kypd_ctrl

Debounce (3 identical snapshots ≈ 33 ms) → key event (no key → a key) → line editing (append 0–9, A–D up to 16; E deletes; F sends via `esp_link`). Keys are ignored while a line is being sent.

## Placement

![Vivado Device view](images/device_view.png)

![Zoom on clock regions X0Y0 and X1Y0](images/device_view_zoom.png)

All logic sits in clock region X0Y0, spilling into X0Y1 and X1Y0, next to I/O bank 13:

1. **Short wires are fast.** Every fast signal enters or leaves through a Pmod pin in bank 13, and 70 % of the slowest path is routing.
2. **The design is small.** At 14 % of the LUTs it never needs to spread out.
3. **The far side is slow.** LEDs, switches and buttons (banks 33–35) change at human speed.
4. **Fewer clock regions, less clock skew.**
5. **No placement constraints.** This is Vivado's own choice.

The empty top-left block is the Zynq processing system (ARM cores), unused by this design.
