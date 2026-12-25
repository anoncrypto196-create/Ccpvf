# Synthesis + place-and-route of the FFT/iFFT core (top: fft_core), Vivado 2025.2, xczu7ev-ffvc1156-2-e, out-of-context.
# Usage (from vivado/):  vivado -mode batch -source scripts/impl_fft.tcl -tclargs 10.0
#   optional argument: clock period in ns (default 10.0). Rerun with 4.0, 3.6, 3.0 to bound Fmax.
set here   [file normalize [file join [file dirname [info script]] ..]]
set period [expr {$argc > 0 ? double([lindex $argv 0]) : 10.0}]
set tag    [format "%.2fns" $period]
set out    $here/reports/fft_$tag
file mkdir $out
if {![file exists $here/mem/gmc.hex]} { error "mem/gmc.hex not found: the twiddle ROM would be left uninitialised" }
# gmc.hex must be found by $readmemh: it is added to the virtual project and any missing read is made an error
set_msg_config -id {Synth 8-4445} -severity {CRITICAL WARNING} -new_severity ERROR
foreach f {fft_core fxp_butterfly_k fxp_butterfly_ki} { read_verilog $here/rtl/$f.v }
file copy -force $here/mem/gmc.hex [pwd]/gmc.hex   ;# $readmemh("gmc.hex") is relative to the current directory
read_mem $here/mem/gmc.hex
set fh [open $out/clock.xdc w]; puts $fh "create_clock -name clk -period $period \[get_ports clk\]"; close $fh
read_xdc -mode out_of_context $out/clock.xdc
synth_design -top fft_core -part xczu7ev-ffvc1156-2-e -mode out_of_context
report_utilization -file $out/utilization_synth.rpt
opt_design; place_design; phys_opt_design; route_design
report_utilization -file $out/utilization_route.rpt
report_utilization -hierarchical -file $out/utilization_hier.rpt
report_timing_summary -file $out/timing.rpt
report_drc -file $out/drc.rpt
write_checkpoint -force $out/post_route.dcp
set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set msg [format "period %.3f ns, WNS %.3f ns, estimate 1/(T-WNS) = %.1f MHz (valid only if WNS >= 0 at this period)" $period $wns [expr {1000.0/($period-$wns)}]]
puts $msg
set fh [open $out/fmax.txt w]; puts $fh $msg; close $fh
