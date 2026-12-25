# Synthese + placement-routage de la signature complete (falcon_sign). A lancer depuis C:/ccp_all
set period 5.000
set out reports/sign
file mkdir $out
set fh [open $out/clk.xdc w]
puts $fh "create_clock -name clk -period $period \[get_ports clk\]"
close $fh
read_verilog [glob *.v]
read_xdc -mode out_of_context $out/clk.xdc
synth_design -top falcon_sign -part xczu7ev-ffvc1156-2-e -mode out_of_context
opt_design
place_design
phys_opt_design
route_design
report_utilization -file $out/utilisation.txt
report_timing_summary -file $out/timing.txt
write_checkpoint -force $out/post_route.dcp
set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set msg [format "periode %.3f ns, WNS %.3f ns, Fmax estimee %.1f MHz" $period $wns [expr {1000.0/($period-$wns)}]]
puts $msg
set fh [open $out/fmax.txt w]
puts $fh $msg
close $fh
