# =============================================================================
# Strict Production-Style SDC Template (ICSprout55 55nm PDK)
# =============================================================================
# PDK Liberty units (verified from ics55_LLSC_H7CR_typ_tt_1p2_25_nldm.lib):
#   time_unit            : 1 ns
#   capacitive_load_unit : 1 pF  (INVX1H7R max_capacitance = 0.0551 pF = 55.1 fF)
#   voltage_unit         : 1 V   (nom_voltage = 1.2 V)
#   leakage_power_unit   : 1 nW
#
# Target period T (ns) is substituted by run_ppa_signoff.py (default below: 5.0 ns = 200 MHz).
#
# Note on ECC iSTA vs OpenSTA port collection syntax:
#   - Standard OpenSTA/Synopsys idiom (used in OpenSTA cross-check & templates):
#       set_input_delay  [expr $clk_period * 0.20] -clock clock [remove_from_collection [all_inputs] [get_ports clock]]
#       set_output_delay [expr $clk_period * 0.20] -clock clock [all_outputs]
#       set_load 0.02 [all_outputs]
#   - ECC alpha12 iSTA does not implement all_inputs / all_outputs / remove_from_collection,
#     and Yosys splitnets flattens bus ports foo[N:0] -> foo_0 .. foo_N.
#     Therefore run_ppa_signoff.py instantiates per-design strict SDCs enumerating 100% of
#     split top-level input/output ports via [get_ports {...}], and asserts 0 SDC warnings
#     in sta.log.
# =============================================================================

set clk_period 5.0
create_clock -name clock -period $clk_period [get_ports clock]
set_clock_uncertainty -setup 0.15 [get_clocks clock]
set_clock_uncertainty -hold  0.05 [get_clocks clock]

set io_delay [expr $clk_period * 0.20]
set_input_delay  $io_delay -clock clock [remove_from_collection [all_inputs] [get_ports clock]]
set_output_delay $io_delay -clock clock [all_outputs]
set_load 0.02 [all_outputs]
