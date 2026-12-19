## -----------------------------------------------------------------------------
## selftest.xdc: constraints for selftest_top (ZedBoard, no Pmods needed)
##   Optional jumper wires for the external loopback: JA1 -> JA2 (UART), JB2 -> JB3 (SPI)
## -----------------------------------------------------------------------------
set_property -dict { PACKAGE_PIN Y9   IOSTANDARD LVCMOS33 } [get_ports clk]
create_clock -period 10.000 -name sys_clk [get_ports clk]

set_property -dict { PACKAGE_PIN Y11  IOSTANDARD LVCMOS33 } [get_ports ja_tx]     ;# JA1
set_property -dict { PACKAGE_PIN AA11 IOSTANDARD LVCMOS33 } [get_ports ja_rx]     ;# JA2
set_property PULLUP true [get_ports ja_rx]
set_property -dict { PACKAGE_PIN W12  IOSTANDARD LVCMOS33 } [get_ports jb_cs]     ;# JB1
set_property -dict { PACKAGE_PIN W11  IOSTANDARD LVCMOS33 } [get_ports jb_mosi]   ;# JB2
set_property -dict { PACKAGE_PIN V10  IOSTANDARD LVCMOS33 } [get_ports jb_miso]   ;# JB3
set_property PULLDOWN true [get_ports jb_miso]
set_property -dict { PACKAGE_PIN W8   IOSTANDARD LVCMOS33 } [get_ports jb_sck]    ;# JB4

set_property -dict { PACKAGE_PIN T22  IOSTANDARD LVCMOS33 } [get_ports {led[0]}]
set_property -dict { PACKAGE_PIN T21  IOSTANDARD LVCMOS33 } [get_ports {led[1]}]
set_property -dict { PACKAGE_PIN U22  IOSTANDARD LVCMOS33 } [get_ports {led[2]}]
set_property -dict { PACKAGE_PIN U21  IOSTANDARD LVCMOS33 } [get_ports {led[3]}]
set_property -dict { PACKAGE_PIN V22  IOSTANDARD LVCMOS33 } [get_ports {led[4]}]
set_property -dict { PACKAGE_PIN W22  IOSTANDARD LVCMOS33 } [get_ports {led[5]}]
set_property -dict { PACKAGE_PIN U19  IOSTANDARD LVCMOS33 } [get_ports {led[6]}]
set_property -dict { PACKAGE_PIN U14  IOSTANDARD LVCMOS33 } [get_ports {led[7]}]

## switches (bank 35) and buttons (bank 34) run from VADJ: LVCMOS18 = jumper J18 at 1.8 V
set_property -dict { PACKAGE_PIN F22  IOSTANDARD LVCMOS18 } [get_ports {sw[0]}]
set_property -dict { PACKAGE_PIN G22  IOSTANDARD LVCMOS18 } [get_ports {sw[1]}]
set_property -dict { PACKAGE_PIN H22  IOSTANDARD LVCMOS18 } [get_ports {sw[2]}]
set_property -dict { PACKAGE_PIN F21  IOSTANDARD LVCMOS18 } [get_ports {sw[3]}]
set_property -dict { PACKAGE_PIN H19  IOSTANDARD LVCMOS18 } [get_ports {sw[4]}]
set_property -dict { PACKAGE_PIN H18  IOSTANDARD LVCMOS18 } [get_ports {sw[5]}]
set_property -dict { PACKAGE_PIN H17  IOSTANDARD LVCMOS18 } [get_ports {sw[6]}]
set_property -dict { PACKAGE_PIN M15  IOSTANDARD LVCMOS18 } [get_ports {sw[7]}]
set_property -dict { PACKAGE_PIN P16  IOSTANDARD LVCMOS18 } [get_ports btnc]
set_property -dict { PACKAGE_PIN T18  IOSTANDARD LVCMOS18 } [get_ports btnu]
set_property -dict { PACKAGE_PIN N15  IOSTANDARD LVCMOS18 } [get_ports btnl]
set_property -dict { PACKAGE_PIN R18  IOSTANDARD LVCMOS18 } [get_ports btnr]
set_property -dict { PACKAGE_PIN R16  IOSTANDARD LVCMOS18 } [get_ports btnd]

set_false_path -from [get_ports {ja_rx jb_miso sw[*] btn*}]
set_false_path -to   [get_ports {ja_tx jb_cs jb_mosi jb_sck led[*]}]
