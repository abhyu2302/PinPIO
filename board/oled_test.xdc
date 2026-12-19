## -----------------------------------------------------------------------------
## oled_test.xdc: constraints for oled_test_top (ZedBoard, Pmod OLED on JB)
## Pmod OLED header J1: 1 CS, 2 MOSI, 3 n/c, 4 SCK, 7 D/C, 8 RES, 9 VBATC, 10 VDDC
## -----------------------------------------------------------------------------
set_property -dict { PACKAGE_PIN Y9   IOSTANDARD LVCMOS33 } [get_ports clk]
create_clock -period 10.000 -name sys_clk [get_ports clk]

set_property -dict { PACKAGE_PIN W12  IOSTANDARD LVCMOS33 } [get_ports oled_cs]     ;# JB1
set_property -dict { PACKAGE_PIN W11  IOSTANDARD LVCMOS33 } [get_ports oled_mosi]   ;# JB2
set_property -dict { PACKAGE_PIN W8   IOSTANDARD LVCMOS33 } [get_ports oled_sck]    ;# JB4
set_property -dict { PACKAGE_PIN V12  IOSTANDARD LVCMOS33 } [get_ports oled_dc]     ;# JB7
set_property -dict { PACKAGE_PIN W10  IOSTANDARD LVCMOS33 } [get_ports oled_res]    ;# JB8
set_property -dict { PACKAGE_PIN V9   IOSTANDARD LVCMOS33 } [get_ports oled_vbat]   ;# JB9
set_property -dict { PACKAGE_PIN V8   IOSTANDARD LVCMOS33 } [get_ports oled_vdd]    ;# JB10

set_property -dict { PACKAGE_PIN T22  IOSTANDARD LVCMOS33 } [get_ports {led[0]}]
set_property -dict { PACKAGE_PIN T21  IOSTANDARD LVCMOS33 } [get_ports {led[1]}]
set_property -dict { PACKAGE_PIN U22  IOSTANDARD LVCMOS33 } [get_ports {led[2]}]
set_property -dict { PACKAGE_PIN U21  IOSTANDARD LVCMOS33 } [get_ports {led[3]}]

## SW0, SW1 (bank 35, VADJ): LVCMOS18 = jumper J18 at 1.8 V
set_property -dict { PACKAGE_PIN F22  IOSTANDARD LVCMOS18 } [get_ports {sw[0]}]
set_property -dict { PACKAGE_PIN G22  IOSTANDARD LVCMOS18 } [get_ports {sw[1]}]

set_false_path -from [get_ports {sw[*]}]
set_false_path -to [get_ports {oled_* led[*]}]
