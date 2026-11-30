# PinPIO Instruction Set: v1.2

This is the reference contract for the RTL, the programs and the testbenches. If the RTL and this document disagree, one of them has a bug.

## 1. Execution model

- The engine advances only on a **tick**. A tick is a 1-cycle pulse every `clkdiv` system clocks (100 MHz / `clkdiv`).
- **One instruction executes per tick.** There is no pipeline and nothing takes multiple cycles, so timing is exact.
- After an instruction completes, the engine waits its **delay** field (0–7) in extra ticks before the next one.
- **Side-set** drives one pin in the *same* tick the instruction issues. It is also applied while the instruction stalls, and it overrides OUT, SET and MOV to that pin.
- **Stall:** `WAIT`, a blocking `PULL` on an empty TX FIFO and a blocking `PUSH` on a full RX FIFO all repeat every tick until their condition is met. The delay starts only after the instruction completes.
- **Program counter (PC):** after a non-jumping instruction, PC = (PC == `wrap_top`) ? `wrap_bottom` : PC + 1, so the program loops without needing a jump.
- **Disable (`en` = 0):** PC returns to `wrap_bottom`, all registers clear and the pins return to `pins_init` and `pindirs_init`. Load a new program while disabled, then re-enable. This is the live program swap.

## 2. Registers

| Register | Width | Purpose |
|---|---|---|
| PC | 5 | Program counter, 0–31 |
| X, Y | 32 | Scratch registers and loop counters |
| OSR | 32 | Output shift register: data shifted out to pins |
| ISR | 32 | Input shift register: data shifted in from pins |
| OSR count / ISR count | 6 | Bits shifted so far (saturate at 32) |
| Instruction memory | 32 × 16 | Writable at runtime through the `imem_we` port |
| TX FIFO / RX FIFO | 8 × 32 | Host → engine and engine → host queues. Depth = 2^`FIFO_ABITS` (parameter, default 3) |

## 3. Instruction format (16 bits)

```
 15  13 | 12 | 11 | 10   8 | 7                0
 opcode | SS | SV | delay  |  operand fields
```

- `SS` = side-set enable, `SV` = side-set value (drives the pin at `side_base`)
- `delay` = 0–7 extra ticks after the instruction completes

## 4. Instructions

| Opcode | Mnemonic | Operand bits [7:0] | Operation |
|---|---|---|---|
| `000` | **JMP** cond, addr | [7:5] cond, [4:0] addr | If cond, PC ← addr |
| `001` | **WAIT** pol, pin n | [7] pol, [2:0] n | Stall until pin (`in_base` + n) == pol |
| `010` | **IN** src, bits | [7:5] src, [4:0] bits (0 = 32) | Shift `bits` from src into ISR |
| `011` | **OUT** dst, bits | [7:5] dst, [4:0] bits (0 = 32) | Shift `bits` out of OSR into dst |
| `100` | **PUSH / PULL** | [7] 0 = PUSH, 1 = PULL; [5] block | PUSH: ISR → RX FIFO, clear ISR. PULL: TX FIFO → OSR |
| `101` | **MOV** dst, op src | [7:5] dst, [4:3] op, [2:0] src | dst ← op(src) |
| `110` | **SET** dst, data | [7:5] dst, [4:0] data | dst ← 5-bit immediate |
| `111` | **NOP** | ignored | Nothing (use with delay for a pure wait) |

### JMP conditions [7:5]

| Code | Syntax | Jump when |
|---|---|---|
| 000 | (always) | Always |
| 001 | `!x` | X == 0 |
| 010 | `x--` | X != 0 *before* decrement; X is decremented regardless |
| 011 | `!y` | Y == 0 |
| 100 | `y--` | Y != 0 *before* decrement; Y is decremented regardless |
| 101 | `x!=y` | X != Y |
| 110 | `pin` | Input pin `jmp_pin` == 1 |
| 111 | `!osre` | OSR not empty (OSR count < `pull_thresh`) |

### Sources and destinations

| Code | IN src | OUT dst | MOV dst | MOV src | SET dst |
|---|---|---|---|---|---|
| 000 | PINS (from `in_base`) | PINS (`out_base`, `out_count`) | PINS | PINS | PINS (`set_base`, `set_count`) |
| 001 | X | X | X | X | X |
| 010 | Y | Y | Y | Y | Y |
| 011 | NULL (zeros) | NULL (discard) | ISR (count ← 0) | NULL | – |
| 100 | – | PINDIRS | OSR (count ← 0) | ISR | PINDIRS |
| 101 | – | – | PINDIRS | OSR | – |

MOV op [4:3]: `00` none, `01` invert (~), `10` bit-reverse.

### Non-blocking PUSH / PULL (block bit = 0)

- PULL with an empty FIFO: OSR ← X, and the sticky flag `tx_underflow` is set.
- PUSH with a full FIFO: ISR is cleared, the data is dropped, and the sticky flag `rx_overrun` is set.

## 5. Shift directions (per engine configuration)

| Setting | OUT takes | IN inserts at | Use for |
|---|---|---|---|
| `out_shift_right` = 1 | OSR LSBs first | – | UART (LSB first) |
| `out_shift_right` = 0 | OSR MSBs first | – | SPI (MSB first); host writes the byte left-aligned, e.g. `{byte, 24'b0}` |
| `in_shift_right` = 1 | – | ISR MSB end | UART RX: the received byte ends up in ISR[31:24] |
| `in_shift_right` = 0 | – | ISR LSB end | MSB-first input |

## 6. Configuration inputs (per engine)

`clkdiv`, `wrap_bottom`, `wrap_top`, `out_base`, `out_count` (1–8), `set_base`, `set_count` (0–5), `in_base`, `side_base`, `jmp_pin`, `out_shift_right`, `in_shift_right`, `pull_thresh` (0 = 32), `pins_init`, `pindirs_init`. Each engine owns an 8-pin port; the bases index into it and wrap modulo 8.

## 7. Differences from the RP2040 PIO

- Private 32-word instruction memory per engine (not shared by 4 state machines)
- Explicit NOP opcode
- Fixed 1-bit optional side-set and 3-bit delay (simpler decode)
- Integer clock divider (no fractional jitter)
- No IRQ instruction, autopush or autopull (possible future extensions)
- The engine itself is editable RTL: new opcodes can be added, which fixed silicon cannot do

## 8. FIFOs and error flags (added in v1.1)

- Both FIFOs are synchronous and first-word fall-through: `rxf_rdata` shows the oldest word whenever `rxf_empty` = 0, and `rxf_rd` removes it.
- Status outputs: `txf_full`, `txf_empty`, `rxf_full`, `rxf_empty`.
- Three sticky error flags. Each stays 1 until `err_clr` (or reset) clears it.

| Flag | Set when | Meaning |
|---|---|---|
| `rx_overrun` | a non-blocking PUSH executes while the RX FIFO is full | a received word was lost (UART overrun error) |
| `tx_underflow` | a non-blocking PULL executes while the TX FIFO is empty | the program needed data that was not there |
| `tx_overflow` | the host writes (`txf_wr`) while the TX FIFO is full | the host's word was lost |

A blocking PUSH or PULL never sets a flag: the engine stalls and nothing is lost.

## 9. Program library (rtl/prog_rom.v, listings in programs/*.mem)

| Program | Words | Options | Host word |
|---|---|---|---|
| UART transmit | 5 | 8 or 9 bits per frame (word 1). `wrap_top` = 3: one stop bit, 4: two stop bits | `{parity, data[7:0]}`, sent LSB first |
| UART receive | 8 | 8 or 9 bits per frame (word 1). Start-bit glitch rejection, stop bit sampled | `[31]` stop, then parity (if any), then data |
| SPI transmit with D/C | 10 | SPI mode 0–3 (side-set bits of words 0, 7, 8, 9) | `{dc, byte[7:0], 23'b0}`, sent MSB first |
| SPI full-duplex | 8 | SPI mode 0–3 (side-set bits of words 0, 3, 4, 5, 6) | `{byte[7:0], 24'b0}`; RX word `[7:0]` = byte read |
| Keypad scan (v1.2, `rtl/kpd_prog.v`) | 9 | none | no TX word; RX word `[15:0]` = one snapshot of all 16 keys, 0 = pressed |

Rates: UART baud = f_clk / (8 × `clkdiv`). SPI SCK = f_clk / (4 × `clkdiv`).
Keypad: one scan = 44 ticks; with `clkdiv` = 25,000 that is 11 ms.

### Keypad scan (v1.2)

The Pmod KYPD is not a serial protocol: it is a 4 × 4 matrix of switches on 8 GPIO pins
(columns driven, rows pulled up on the Pmod). Configuration: `set_base` = 0, `set_count` = 4
(pins 0–3 = Pmod pins 1–4 = COL4..COL1), `in_base` = 4 (pins 4–7 = Pmod pins 7–10 =
ROW4..ROW1), `in_shift_right` = 0, wrap 0..8, `pins_init` = `pindirs_init` = 0x0F.

```
0  C707  set pins, 0b0111 [7]   ; COL1 low, others high, settle
1  4004  in  pins, 4            ; ROW1..ROW4 -> ISR
2  C70B  set pins, 0b1011 [7]   ; COL2 low
3  4004  in  pins, 4
4  C70D  set pins, 0b1101 [7]   ; COL3 low
5  4004  in  pins, 4
6  C70E  set pins, 0b1110 [7]   ; COL4 low
7  4004  in  pins, 4
8  8700  push noblock [7]       ; snapshot -> RX FIFO
```

Snapshot: `[15:12]` column 1 (keys 1 4 7 0), `[11:8]` column 2 (2 5 8 F), `[7:4]` column 3
(3 6 9 E), `[3:0]` column 4 (A B C D); within each nibble the MSB is ROW1. Debouncing and key
names are done outside the engine (`rtl/kypd_ctrl.v`), like parity for UART.

The parity bit is computed and checked outside the engine (one XOR tree in `uart_port.v`), because the ISA has no XOR instruction. The engine only moves the ninth bit. Framing errors and breaks are detected from the stop bit that the receive program samples into the word.
