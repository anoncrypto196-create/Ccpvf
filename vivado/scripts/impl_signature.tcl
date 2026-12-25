# Synthesis + place-and-route of the complete signer (top: falcon_sign), Vivado 2025.2, xczu7ev-ffvc1156-2-e, out-of-context.
# Usage (from vivado/):  vivado -mode batch -source scripts/impl_signature.tcl -tclargs BASE_RTL 5.0
#   BASE_RTL: the RTL/ folder of the main repository (unmodified sources); the files of rtl/ in this folder replace them.
# GUARD: any uninitialised ROM (gmc.hex missing) makes the run fail (a first run without gmc.hex was discarded).
set here   [file normalize [file join [file dirname [info script]] ..]]
set base   [file normalize [lindex $argv 0]]
set period [expr {$argc > 1 ? double([lindex $argv 1]) : 5.0}]
set out    $here/reports/sign_[format "%.2fns" $period]
file mkdir $out
if {![file exists $here/mem/gmc.hex]} { error "mem/gmc.hex not found" }
set_msg_config -id {Synth 8-4445} -severity {CRITICAL WARNING} -new_severity ERROR
# files: base sources, except those redefined in vivado/rtl
set mine [glob -tails -directory $here/rtl *.v]
foreach f [glob -tails -directory $base *.v] {
    if {$f in $mine} { read_verilog $here/rtl/$f } else { read_verilog $base/$f }
}
file copy -force $here/mem/gmc.hex [pwd]/gmc.hex   ;# $readmemh("gmc.hex") is relative to the current directory
read_mem $here/mem/gmc.hex
set fh [open $out/clk.xdc w]; puts $fh "create_clock -name clk -period $period \[get_ports clk\]"; close $fh
read_xdc -mode out_of_context $out/clk.xdc
synth_design -top falcon_sign -part xczu7ev-ffvc1156-2-e -mode out_of_context
report_utilization -file $out/utilization_synth.rpt
opt_design; place_design; phys_opt_design; route_design
report_utilization -file $out/utilisation.txt
report_utilization -hierarchical -file $out/utilization_hier.rpt
report_timing_summary -file $out/timing.txt
report_drc -file $out/drc.rpt
write_checkpoint -force $out/post_route.dcp
set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set msg [format "period %.3f ns, WNS %.3f ns, estimate 1/(T-WNS) = %.1f MHz" $period $wns [expr {1000.0/($period-$wns)}]]
puts $msg
set fh [open $out/fmax.txt w]; puts $fh $msg; close $fh
