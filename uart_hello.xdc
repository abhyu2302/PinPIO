## -----------------------------------------------------------------------------
## uart_hello.xdc: constraints for uart_hello_top (ZedBoard)
## -----------------------------------------------------------------------------
set_property -dict { PACKAGE_PIN Y9   IOSTANDARD LVCMOS33 } [get_ports clk]
create_clock -period 10.000 -name sys_clk [get_ports clk]

## Pmod JA pin 1: UART TX
set_property -dict { PACKAGE_PIN Y11  IOSTANDARD LVCMOS33 } [get_ports uart_tx]

## LEDs LD0..LD3
set_property -dict { PACKAGE_PIN T22  IOSTANDARD LVCMOS33 } [get_ports {led[0]}]
set_property -dict { PACKAGE_PIN T21  IOSTANDARD LVCMOS33 } [get_ports {led[1]}]
set_property -dict { PACKAGE_PIN U22  IOSTANDARD LVCMOS33 } [get_ports {led[2]}]
set_property -dict { PACKAGE_PIN U21  IOSTANDARD LVCMOS33 } [get_ports {led[3]}]

set_false_path -to [get_ports {uart_tx led[*]}]
