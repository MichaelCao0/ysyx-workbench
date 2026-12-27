# Strict Production-Style SDC (ICSprout55 55nm PDK, mode=reg2reg_unc)
# Target: T = 5.0000 ns (200.00 MHz) | PDK cap unit = 1 pF
# Ports: 70 non-clock input bits, 107 output bits
set clk_period 5.0000
create_clock -name clock -period $clk_period [get_ports clock]
set_clock_uncertainty -setup 0.1500 [get_clocks clock]
set_clock_uncertainty -hold 0.0500 [get_clocks clock]
# reg2reg + clock uncertainty only (no boundary I/O delay/load) for isolating core Fmax
