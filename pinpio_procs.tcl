# -----------------------------------------------------------------------------
# pinpio_procs.tcl: two helper commands for the Vivado Tcl Console.
#   use_top <name>   choose what goes on the board:
#                      pinpio_top      the complete system (default)
#                      oled_test_top   OLED alone
#                      uart_hello_top  UART text on JA1 alone
#                      selftest_top    no Pmods: switches -> UART / SPI loopback -> LEDs
#                    (also enables the matching constraint file and disables the others)
#   use_tb <name>    choose which testbench "Run Simulation" runs, e.g. use_tb tb_uart_port
# In a new Vivado session:  source pinpio_procs.tcl
# -----------------------------------------------------------------------------
proc use_top {t} {
    set map {pinpio_top pinpio_top.xdc oled_test_top oled_test.xdc uart_hello_top uart_hello.xdc selftest_top selftest.xdc}
    if {![dict exists $map $t]} { puts "unknown top '$t'. Choose: [dict keys $map]"; return }
    dict for {top xdc} $map {
        set_property is_enabled [expr {$top eq $t}] [get_files $xdc]
    }
    set_property top $t [current_fileset]
    puts "Board top = $t, constraints = [dict get $map $t]"
}
proc use_tb {t} {
    # close a simulation that is still open, otherwise xsim keeps its log file locked
    catch {close_sim -force -quiet}
    set_property top $t [get_filesets sim_1]
    puts "Simulation top = $t. Flow Navigator -> Run Simulation -> Run Behavioral Simulation."
}
