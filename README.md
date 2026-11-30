# PinPIO

**A programmable protocol emulator on FPGA: one engine design that becomes a UART, an SPI master or a keypad scanner on any Pmod header, chosen at run time.**

[![Simulate](https://github.com/abhyu2302/pinpio/actions/workflows/simulate.yml/badge.svg)](https://github.com/abhyu2302/pinpio/actions/workflows/simulate.yml)
![Verilog-2005](https://img.shields.io/badge/HDL-Verilog--2005-blue)
![Board](https://img.shields.io/badge/board-ZedBoard%20XC7Z020-orange)
![No IP](https://img.shields.io/badge/IP%20cores-none-brightgreen)
[![License: MIT](https://img.shields.io/badge/license-MIT-lightgrey)](LICENSE)

<p align="center">
  <img src="docs/images/board_setup.jpg" alt="ZedBoard with Pmod KYPD on JC, Pmod OLED on JB and Pmod ESP32 on JA" width="420">
</p>

Normally every serial protocol needs its own fixed hardware block on fixed pins: a UART block does only UART, an SPI block only SPI. PinPIO takes the idea of the Raspberry Pi RP2040's **Programmable I/O (PIO)** and builds it in pure Verilog on the ZedBoard: small programmable state machines ("engines") that run a short program describing a protocol.

> **A protocol is a program.** Program + clock divider + pin map = protocol. Load another program and the same 8 pins become a different interface, with no re-synthesis.

## Highlights

- **One engine design, three interfaces.** UART TX (4–5 instructions), UART RX (8), SPI TX with D/C (10) and a 4 × 4 keypad scan (9) all run on the same `pio_engine`.
- **Any protocol on any header.** Three identical ports on JA, JB and JC; two switches rotate the ESP32, OLED and keypad across them with the same bitstream.
- **Live re-programming.** Baud rate (9,600 – 230,400), parity, stop bits and SPI mode (CPOL/CPHA) change at run time by reloading a program in about 12 clock cycles (120 ns).
- **End-to-end demo.** Phone → Wi-Fi → ESP32 → UART → FPGA → SPI → OLED, and keypad lines back to the phone over the UART transmitter.
- **No IP cores, no processor.** Only the programmable logic of the Zynq is used; the ARM cores stay off.
- **Small and fast.** 14 % of the XC7Z020's LUTs, timing met at 100 MHz.
- **Verified.** 11 self-checking testbenches with models of the ESP32, the SSD1306 OLED and the keypad, run on every push.

## Demo

| Phone messages on the OLED | One bitstream, four baud rates |
|---|---|
| ![Messages from the phone on the OLED](docs/images/oled_messages.png) | ![The OLED at 115,200, 9,600, 57,600 and 230,400 baud](docs/images/baud_rates.png) |
| **Keypad lines sent to the phone** | **Parked after a rotation: all LEDs blink until BTNR** |
| ![Typing on the keypad and the phone's TCP terminal](docs/images/keypad_to_phone.png) | ![All LEDs blinking while parked](docs/images/parked_blink.png) |

The OLED's bottom line shows the UART format and where each device is, for example `115200N1 U@A S0@B K@C` (UART on JA, SPI mode 0 on JB, keypad on JC).

## How it works

![System architecture](docs/images/system_architecture.png)

Engines (grey) handle only bit timing; controllers (white) handle only whole bytes; the engines' FIFOs are the only link between them. Each port's **loader** writes the chosen program, clock divider and pin map into its two engines. UART uses both engines (TX and RX); SPI and the keypad use one. That is why there are six engines and four run at a time: any port must be able to become the UART port after a rotation.

### The engine

![Inside one PinPIO engine](docs/images/engine.png)

Each engine executes one 16-bit instruction per **tick**, where a tick is one pulse every `clkdiv` cycles of the 100 MHz clock. The program counter is the state register and the program is the transition table, so an engine is a finite state machine you can load.

| Opcode | Instruction | What it does |
|---|---|---|
| `000` | `JMP cond, addr` | jump always, on X/Y zero or decrement, on a pin, or while the OSR has bits |
| `001` | `WAIT pol, pin` | stall until a pin reaches a level |
| `010` | `IN src, n` | shift n bits from pins or a register into the ISR |
| `011` | `OUT dst, n` | shift n bits from the OSR to pins or a register |
| `100` | `PUSH` / `PULL` | ISR → RX FIFO, or TX FIFO → OSR (blocking or not) |
| `101` | `MOV dst, op src` | copy, invert or bit-reverse between registers |
| `110` | `SET dst, data` | 5-bit constant to pins, pin directions, X or Y |
| `111` | `NOP` | nothing; with a delay, a pure wait |

Every instruction can also drive one **side-set** pin and add a **delay** of 0–7 ticks. The full specification is in [docs/ISA_spec.md](docs/ISA_spec.md).

### A protocol as a program: UART transmit

```text
0  pull  block   side 1 [7]   ; stop bit / idle (high): wait for a byte from the TX FIFO
1  set   x, 7    side 0 [7]   ; start bit (low), bit counter = 8 bits
2  out   pins, 1              ; one data bit, LSB first
3  jmp   x--, 2         [6]   ; 1 + 7 = 8 ticks per bit
4  nop           side 1 [7]   ; second stop bit (only with two stop bits)
```

baud = 100 MHz / (8 × clkdiv): clkdiv 109 → 114,679 baud (−0.45 % from 115,200). The UART receive, SPI and keypad programs, and the state machines of the whole design, are explained in [docs/architecture.md](docs/architecture.md).

## Hardware

| Part | Interface | Role |
|---|---|---|
| [Digilent ZedBoard](https://digilent.com/reference/programmable-logic/zedboard/start) (Zynq XC7Z020-CLG484) | Pmod JA, JB, JC; 100 MHz clock | host, programmable logic only |
| [Pmod ESP32](https://digilent.com/reference/pmod/pmodesp32/start) (AT firmware) | UART | Wi-Fi access point `PinPIO` and TCP server on port 8080 |
| [Pmod OLED](https://digilent.com/reference/pmod/pmodoled/start) (SSD1306, 128 × 32) | SPI | display |
| [Pmod KYPD](https://digilent.com/reference/pmod/pmodkypd/start) | 4 × 4 switch matrix | keypad input |
| Phone | any TCP client app | sends messages, receives keypad lines |

Default placement: ESP32 on **JA**, OLED on **JB**, keypad on **JC** (all three on the full 12-pin header, pin 1 to pin 1). On the Pmod ESP32, set both of its SW1 switches (SPI and BOOT) to OFF.

## Getting started

### Build and program (Vivado 2023.2)

```tcl
# In Vivado's Tcl Console, from the repository root (use forward slashes on Windows)
cd C:/path/to/pinpio
source create_project.tcl      ;# creates ./vivado_pinpio with all sources, constraints and testbenches
use_top pinpio_top             ;# the complete system (default)
```

Then **Generate Bitstream** and program the board. Other board tops for bring-up step by step: `selftest_top` (no Pmods needed), `oled_test_top` (OLED alone), `uart_hello_top` (text on JA1). See [docs/board_guide.md](docs/board_guide.md).

### Connect the phone

1. Wait until OLED line 1 reads `WiFi:8080 rdy` and LD0 is on (a few seconds).
2. Join the Wi-Fi network **PinPIO** (password `pinpio123`) with mobile data off.
3. In a TCP client app, connect to **192.168.4.1**, port **8080**, and send a message. It appears on the OLED.
4. Type on the keypad: **E** deletes, **F** sends the line to the phone.

### Simulate

**Vivado:** after `create_project.tcl`, Flow Navigator → Run Simulation → Run Behavioral Simulation (runs `tb_pinpio_top`). Choose another testbench with `use_tb tb_uart_port`.

**Icarus Verilog:**

```sh
sh sim/run_all.sh     # runs all 11 testbenches; exits with an error if any fails
```

The testbenches and what each proves are listed in [docs/verification.md](docs/verification.md).

## Board controls

| Control | Function | Takes effect |
|---|---|---|
| SW1:SW0 | UART baud: 00 = 115,200, 01 = 9,600, 10 = 57,600, 11 = 230,400 | at BTND |
| SW2 / SW3 / SW4 | parity on / odd parity / two stop bits | at BTND |
| SW6:SW5 | rotate ESP32, OLED and keypad over JA, JB, JC | parks at once; BTNR restarts |
| SW7 | OLED raw view of the ESP32's text | at once |
| BTND | restart: read SW0–SW4, bring the ESP32 up again | |
| BTNR | after moving the Pmods: start with the new rotation | |
| BTNU / BTNL | next SPI mode (0 → 1 → 2 → 3 → 0) / back to mode 0 | at once |

| LED | Normal running | 3 s after BTNU / BTNL |
|---|---|---|
| LD0 | ESP32 link ready | CPHA |
| LD1 | OLED running | CPOL |
| LD2 / LD3 | toggles per phone message / per received byte | off |
| LD4 / LD5 / LD6 | parity / framing / FIFO error seen (sticky) | off |
| LD7 | toggles per keypad key | SCK line read back from the header |

| SW6 SW5 | JA | JB | JC |
|---|---|---|---|
| 0 0 | UART (ESP32) | SPI (OLED) | keypad |
| 0 1 | keypad | UART (ESP32) | SPI (OLED) |
| 1 0 | SPI (OLED) | keypad | UART (ESP32) |

The SSD1306 reads MOSI on the rising edge of SCK, so the OLED works in SPI modes 0 and 3 and stays blank in modes 1 and 2. This is expected, and it makes the change of clock phase visible on the board.

## Results

| Resource / metric | Value |
|---|---|
| Slice LUTs | 7,469 / 53,200 (14.0 %) |
| of which LUT as memory (programs, FIFOs) | 192 / 17,400 (1.1 %) |
| Slice registers | 2,558 / 106,400 (2.4 %) |
| Block RAM / DSP | 0 / 140, 1 / 220 |
| Bonded I/O | 45 / 200 (22.5 %) |
| Clock | 100 MHz |
| Worst setup / hold slack | +0.166 ns / +0.049 ns |
| On-chip power | 0.150 W (0.106 W static) |

<p align="center">
  <img src="docs/images/luts_by_module.png" alt="Slice LUTs by module: the six engines take 76 %" width="640">
</p>

Each engine costs about 950 LUTs; the six engines are three quarters of the design. The slowest path is inside an engine (instruction register → ISR shift logic of `IN`), with 70 % of its delay in routing. Vivado placed all the logic next to I/O bank 13, where every Pmod pin and the clock enter ([details](docs/architecture.md#placement)).

## Repository layout

```text
pinpio/
├── rtl/                 engine, FIFO, ports, program ROMs and byte-level controllers
├── board/               board tops and XDC constraints (pinpio_top = the full system)
├── sim/                 testbenches, ESP32 / OLED / keypad models, run_all.sh
├── programs/            engine programs as commented .mem listings (simulation reference)
├── docs/                ISA spec, architecture, board guide, verification, images
├── create_project.tcl   builds the Vivado project in one step
└── pinpio_procs.tcl     use_top / use_tb helper commands for Vivado
```

| File | Purpose |
|---|---|
| `rtl/pio_engine.v` | the programmable engine (ISA v1.2) |
| `rtl/pio_fifo.v` | 8 × 32 first-word-fall-through FIFO |
| `rtl/pmod_port.v` | one header: two engines, the loader and the pin map for UART, SPI or keypad |
| `rtl/prog_rom.v`, `rtl/kpd_prog.v` | the UART, SPI and keypad programs as constants |
| `rtl/esp_link.v` | ESP32 bring-up with AT commands, baud search, `+IPD` parser, `AT+CIPSEND` sender |
| `rtl/oled_ctrl.v`, `rtl/text_gen.v`, `rtl/font_rom.v` | SSD1306 power-up and redraw, screen text, 5 × 8 font |
| `rtl/kypd_ctrl.v` | keypad debounce, key events, line editing |
| `rtl/debounce.v` | button synchroniser and debouncer |
| `rtl/uart_port.v`, `rtl/spi_port.v`, `rtl/swap_port.v` | single-protocol ports used by the test tops and testbenches |

## Limitations and future work

- The Pmod OLED accepts only SPI modes 0 and 3; modes 1 and 2 are there to make the phase change visible.
- The clock divider is an integer, so the baud error grows at high rates (+0.47 % at 230,400).
- Ports do not detect the device plugged in; a change of device needs SW6:SW5 and BTNR.
- **Next:** an I2C program (open-drain pins through pin directions), a fractional clock divider, and loading new programs over the UART link.

## Documentation

- [docs/architecture.md](docs/architecture.md): data paths, every state machine, the four programs, placement
- [docs/ISA_spec.md](docs/ISA_spec.md): instruction set reference
- [docs/board_guide.md](docs/board_guide.md): step-by-step bring-up, pin map, troubleshooting
- [docs/verification.md](docs/verification.md): testbenches and how to run them
- [CHANGELOG.md](CHANGELOG.md): how the design grew

## Author

**Abhyuday Pandey** ([@abhyu2302](https://github.com/abhyu2302))

## References

1. Raspberry Pi Ltd, *RP2040 Datasheet*, chapter 3: PIO.
2. Avnet / Digilent, *ZedBoard Hardware User's Guide*.
3. Digilent, *Pmod ESP32*, *Pmod OLED* and *Pmod KYPD* reference manuals.
4. Espressif Systems, *ESP-AT User Guide*.
5. Solomon Systech, *SSD1306 OLED controller datasheet*.
6. AMD Xilinx, *Vivado Design Suite User Guides* UG901 and UG906.

## License

[MIT](LICENSE)
