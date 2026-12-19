## -----------------------------------------------------------------------------
## pinpio_top.xdc: constraints for pinpio_top v8.1 (ZedBoard, XC7Z020-CLG484)
##   JA / JB / JC: Pmod ESP32, Pmod OLED and Pmod KYPD, rotated by SW6:SW5.
##   Pin numbers checked against Digilent's Zedboard-Master.xdc (JA, JB, JC are in
##   bank 13, fixed 3.3 V; LEDs in bank 33, 3.3 V; switches / buttons in banks 35 / 34).
## -----------------------------------------------------------------------------

## 100 MHz clock
set_property -dict { PACKAGE_PIN Y9   IOSTANDARD LVCMOS33 } [get_ports clk]
create_clock -period 10.000 -name sys_clk [get_ports clk]

## ---- v7: JA, JB and JC are run-time switchable PinPIO ports (SW6:SW5) ---------------
## Index = Pmod pin: [0]=1 [1]=2 [2]=3 [3]=4 [4]=7 [5]=8 [6]=9 [7]=10
## Pins from the ZedBoard Hardware User's Guide, Table 16 (bank 13, 3.3 V).
##   UART mode (Pmod ESP32): 2 TX, 3 RX, 4 CTS (held low), 8 EN, 9 SELECT (held low)
##   SPI mode  (Pmod OLED) : 1 CS, 2 MOSI, 4 SCK, 7 D/C, 8 RES, 9 VBATC, 10 VDDC
##   KEYPAD    (Pmod KYPD) : 1..4 COL4..COL1 (outputs), 7..10 ROW4..ROW1 (inputs, pulled up)
## Weak pull-ups keep undriven pins (e.g. while the Pmods are being swapped) at a safe idle level.
set_property -dict { PACKAGE_PIN Y11  IOSTANDARD LVCMOS33 PULLUP true } [get_ports {ja[0]}]   ;# JA1
set_property -dict { PACKAGE_PIN AA11 IOSTANDARD LVCMOS33 PULLUP true } [get_ports {ja[1]}]   ;# JA2
set_property -dict { PACKAGE_PIN Y10  IOSTANDARD LVCMOS33 PULLUP true } [get_ports {ja[2]}]   ;# JA3
set_property -dict { PACKAGE_PIN AA9  IOSTANDARD LVCMOS33 PULLUP true } [get_ports {ja[3]}]   ;# JA4
set_property -dict { PACKAGE_PIN AB11 IOSTANDARD LVCMOS33 PULLUP true } [get_ports {ja[4]}]   ;# JA7
set_property -dict { PACKAGE_PIN AB10 IOSTANDARD LVCMOS33 PULLUP true } [get_ports {ja[5]}]   ;# JA8
set_property -dict { PACKAGE_PIN AB9  IOSTANDARD LVCMOS33 PULLUP true } [get_ports {ja[6]}]   ;# JA9
set_property -dict { PACKAGE_PIN AA8  IOSTANDARD LVCMOS33 PULLUP true } [get_ports {ja[7]}]   ;# JA10
set_property -dict { PACKAGE_PIN W12  IOSTANDARD LVCMOS33 PULLUP true } [get_ports {jb[0]}]   ;# JB1
set_property -dict { PACKAGE_PIN W11  IOSTANDARD LVCMOS33 PULLUP true } [get_ports {jb[1]}]   ;# JB2
set_property -dict { PACKAGE_PIN V10  IOSTANDARD LVCMOS33 PULLUP true } [get_ports {jb[2]}]   ;# JB3
set_property -dict { PACKAGE_PIN W8   IOSTANDARD LVCMOS33 PULLUP true } [get_ports {jb[3]}]   ;# JB4
set_property -dict { PACKAGE_PIN V12  IOSTANDARD LVCMOS33 PULLUP true } [get_ports {jb[4]}]   ;# JB7
set_property -dict { PACKAGE_PIN W10  IOSTANDARD LVCMOS33 PULLUP true } [get_ports {jb[5]}]   ;# JB8
set_property -dict { PACKAGE_PIN V9   IOSTANDARD LVCMOS33 PULLUP true } [get_ports {jb[6]}]   ;# JB9
set_property -dict { PACKAGE_PIN V8   IOSTANDARD LVCMOS33 PULLUP true } [get_ports {jb[7]}]   ;# JB10

## ---- JC: full Pmod header. Bank 13, 3.3 V.
## v7.1: pin order checked on our ZedBoard with the Pmod KYPD: Pmod pin 1 of each pair is
## the _P pin (as on the board silkscreen), not the _N pin listed first in the Hardware
## User's Guide. With the guide's order the keypad read 1 as 5, B as 3, 7 as F.
## If a board ever shows that pattern with these pins, set the generic JC_SWAP = 1.
set_property -dict { PACKAGE_PIN AB7  IOSTANDARD LVCMOS33 PULLUP true } [get_ports {jc[0]}]   ;# JC1  (JC1_P)
set_property -dict { PACKAGE_PIN AB6  IOSTANDARD LVCMOS33 PULLUP true } [get_ports {jc[1]}]   ;# JC2  (JC1_N)
set_property -dict { PACKAGE_PIN Y4   IOSTANDARD LVCMOS33 PULLUP true } [get_ports {jc[2]}]   ;# JC3  (JC2_P)
set_property -dict { PACKAGE_PIN AA4  IOSTANDARD LVCMOS33 PULLUP true } [get_ports {jc[3]}]   ;# JC4  (JC2_N)
set_property -dict { PACKAGE_PIN R6   IOSTANDARD LVCMOS33 PULLUP true } [get_ports {jc[4]}]   ;# JC7  (JC3_P)
set_property -dict { PACKAGE_PIN T6   IOSTANDARD LVCMOS33 PULLUP true } [get_ports {jc[5]}]   ;# JC8  (JC3_N)
set_property -dict { PACKAGE_PIN T4   IOSTANDARD LVCMOS33 PULLUP true } [get_ports {jc[6]}]   ;# JC9  (JC4_P)
set_property -dict { PACKAGE_PIN U4   IOSTANDARD LVCMOS33 PULLUP true } [get_ports {jc[7]}]   ;# JC10 (JC4_N)

## ---- LEDs LD0..LD7 (bank 33, 3.3 V) ---------------------------------------------
set_property -dict { PACKAGE_PIN T22  IOSTANDARD LVCMOS33 } [get_ports {led[0]}]
set_property -dict { PACKAGE_PIN T21  IOSTANDARD LVCMOS33 } [get_ports {led[1]}]
set_property -dict { PACKAGE_PIN U22  IOSTANDARD LVCMOS33 } [get_ports {led[2]}]
set_property -dict { PACKAGE_PIN U21  IOSTANDARD LVCMOS33 } [get_ports {led[3]}]
set_property -dict { PACKAGE_PIN V22  IOSTANDARD LVCMOS33 } [get_ports {led[4]}]
set_property -dict { PACKAGE_PIN W22  IOSTANDARD LVCMOS33 } [get_ports {led[5]}]
set_property -dict { PACKAGE_PIN U19  IOSTANDARD LVCMOS33 } [get_ports {led[6]}]
set_property -dict { PACKAGE_PIN U14  IOSTANDARD LVCMOS33 } [get_ports {led[7]}]

## ---- switches SW0..SW7 and buttons (banks 35 / 34, powered from VADJ) ---------------
## The I/O standard must match the VADJ jumper J18 on the board:
## 1.8 V -> LVCMOS18 (as written), 2.5 V -> LVCMOS25, 3.3 V -> LVCMOS33.
set_property -dict { PACKAGE_PIN F22  IOSTANDARD LVCMOS18 } [get_ports {sw[0]}]
set_property -dict { PACKAGE_PIN G22  IOSTANDARD LVCMOS18 } [get_ports {sw[1]}]
set_property -dict { PACKAGE_PIN H22  IOSTANDARD LVCMOS18 } [get_ports {sw[2]}]
set_property -dict { PACKAGE_PIN F21  IOSTANDARD LVCMOS18 } [get_ports {sw[3]}]
set_property -dict { PACKAGE_PIN H19  IOSTANDARD LVCMOS18 } [get_ports {sw[4]}]
set_property -dict { PACKAGE_PIN H18  IOSTANDARD LVCMOS18 } [get_ports sw5]
set_property -dict { PACKAGE_PIN H17  IOSTANDARD LVCMOS18 } [get_ports sw6]
set_property -dict { PACKAGE_PIN M15  IOSTANDARD LVCMOS18 } [get_ports sw7]
set_property -dict { PACKAGE_PIN R16  IOSTANDARD LVCMOS18 } [get_ports btnd]
set_property -dict { PACKAGE_PIN T18  IOSTANDARD LVCMOS18 } [get_ports btnu]   ;# v8: next SPI mode
set_property -dict { PACKAGE_PIN N15  IOSTANDARD LVCMOS18 } [get_ports btnl]   ;# v8: SPI mode 0
set_property -dict { PACKAGE_PIN R18  IOSTANDARD LVCMOS18 } [get_ports btnr]

## ---- everything outside the FPGA is asynchronous to the clock ----------------------
set_false_path -from [get_ports {ja[*] jb[*] jc[*] btnd btnr btnu btnl sw[*] sw5 sw6 sw7}]
set_false_path -to   [get_ports {ja[*] jb[*] jc[*] led[*]}]
