#!/bin/sh
# Runs every testbench with Icarus Verilog (Vivado users do not need this file).
# Usage: sh sim/run_all.sh        (from the repository root; needs iverilog and vvp)
# Exits with an error if any testbench reports FAIL or prints no result line.
set -e
cd "$(dirname "$0")/.."
mkdir -p sim_out && cp programs/*.mem sim_out/ && cd sim_out
RTL="../rtl/*.v"
: > results.txt
run() {
    name=$1; shift
    iverilog -g2005 -o $name.vvp $RTL "$@" ../sim/$name.v
    line=$(vvp -n $name.vvp | grep -a '\*\*\*' || true)
    [ -n "$line" ] || line="*** $name FAIL: no result line ***"
    echo "$line" | tee -a results.txt
}
run tb_isa
run tb_flags
run tb_prog_rom
run tb_uart_port
run tb_spi_port
run tb_swap
run tb_kypd           ../sim/kypd_model.v
run tb_oled           ../board/oled_test_top.v ../sim/oled_model.v
run tb_uart_hello_top ../board/uart_hello_top.v
run tb_selftest       ../board/selftest_top.v
run tb_pinpio_top     ../board/pinpio_top.v ../sim/oled_model.v ../sim/esp32_model.v ../sim/kypd_model.v

if grep -q FAIL results.txt; then
    echo "Some testbenches failed."; exit 1
fi
echo "All testbenches passed."
