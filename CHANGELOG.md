# Changelog

PinPIO grew in versions; each new feature went into a new version, and a working version was never changed. This repository holds the final design (v8.1).

## v8.1: SPI mode chosen live
- BTNU steps the OLED port through SPI modes 0–3, BTNL returns to mode 0. Only the side-set bits (SCK levels) of four words of the SPI program change; the SPI engine is reloaded live and the OLED restarted while UART and keypad keep running.
- For 3 s after a change: LD1 = CPOL, LD0 = CPHA, LD7 = the SCK line read back from the header; OLED line 4 shows e.g. `SPI m3 CPOL=1 CPHA=1`.

## v7.1: timing closure and JC pin order
- Timing met at 100 MHz: the instruction fetch is registered (the memory is read one clock early, at the address the PC is about to take), the clock-divider compare value is registered, and so is the character in `text_gen`. Behaviour is unchanged; all testbenches give the same results.
- JC pin order fixed to the order checked on the board (pin 1 = JC1_P = AB7).

## v7: three general-purpose headers and a keypad
- JA, JB and JC are all `pmod_port`s: two engines each, with program and pin map chosen at run time (UART, SPI or keypad scan).
- SW6:SW5 rotate the ESP32, OLED and keypad over the three headers; the system parks (all pins high-impedance, LEDs blinking) until BTNR.
- Pmod KYPD: a 9-instruction scan program; `kypd_ctrl` debounces keys and builds a line (E deletes, F sends); `esp_link` sends it to the phone with `AT+CIPSEND`.
- Fixed: powering up with the rotation switches already set no longer parks the system.

## v6 and earlier
- The phone → ESP32 → UART → FPGA → SPI → OLED path, with UART and SPI as engine programs and no IP cores.
- v5 made the ESP32 link robust: automatic baud search by re-programming the UART engines, faster retry after `ERROR`, command and retry status on the OLED, phone connection status.
- v6 had a live-swap engine on JC1–JC4 (BTNC); `rtl/swap_port.v` and `tb_swap` are kept from it.
