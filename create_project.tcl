# -----------------------------------------------------------------------------
# create_project.tcl: builds the PinPIO Vivado project in one step.
# In Vivado's Tcl Console:   cd C:/path/to/pinpio   (use forward slashes)
#                            source create_project.tcl
# -----------------------------------------------------------------------------
create_project pinpio ./vivado_pinpio -part xc7z020clg484-1 -force

# design sources: the engine, the ports built from it, the system, and three board tops
add_files -norecurse {
    rtl/pio_fifo.v rtl/pio_engine.v rtl/prog_rom.v
    rtl/uart_port.v rtl/spi_port.v rtl/swap_port.v rtl/pmod_port.v
    rtl/kpd_prog.v rtl/kypd_ctrl.v
    rtl/esp_link.v rtl/text_gen.v rtl/font_rom.v rtl/oled_ctrl.v rtl/debounce.v
    board/pinpio_top.v board/oled_test_top.v board/uart_hello_top.v board/selftest_top.v
}

# constraints: one file per board top, only the one for the chosen top is enabled
add_files -fileset constrs_1 -norecurse {board/pinpio_top.xdc board/oled_test.xdc board/uart_hello.xdc board/selftest.xdc}

# simulation sources: testbenches, peripheral models, program listings
add_files -fileset sim_1 -norecurse {
    sim/tb_isa.v sim/tb_flags.v sim/tb_prog_rom.v
    sim/tb_uart_port.v sim/tb_spi_port.v sim/tb_swap.v sim/tb_kypd.v
    sim/tb_oled.v sim/tb_uart_hello_top.v sim/tb_selftest.v sim/tb_pinpio_top.v
    sim/oled_model.v sim/esp32_model.v sim/kypd_model.v
}
add_files -fileset sim_1 -norecurse [glob programs/*.mem]
set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets sim_1]

source pinpio_procs.tcl
use_top pinpio_top
use_tb  tb_pinpio_top

puts "PinPIO project created."
puts "  Simulate:  Flow Navigator -> Run Simulation -> Run Behavioral Simulation"
puts "  Other testbench:  use_tb tb_uart_port     (see docs/verification.md)"
puts "  Other board top:  use_top oled_test_top"
