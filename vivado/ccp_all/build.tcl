# Usage (depuis ce dossier) :
#   vivado -mode batch -source build.tcl -tclargs fft            ;# coeur FFT/iFFT : synthese + P&R
#   vivado -mode batch -source build.tcl -tclargs sign           ;# signataire complet : synthese + P&R
#   vivado -mode batch -source build.tcl -tclargs sim v16        ;# simulation XSim, n = 16 (rapide)
#   vivado -mode batch -source build.tcl -tclargs sim v512       ;# simulation XSim, n = 512
# Option : 2e argument de fft/sign = periode d'horloge en ns (defaut 10)
set here  [file normalize [file dirname [info script]]]
set mode  [expr {$argc > 0 ? [lindex $argv 0] : "fft"}]
set arg2  [expr {$argc > 1 ? [lindex $argv 1] : ""}]
set part  xczu7ev-ffvc1156-2-e

set rtl {fft_core fxp_butterfly fxp_butterfly_p fxp_butterfly_k fxp_butterfly_ki}
if {$mode ne "fft"} {
    lappend rtl falcon_sign ffsampling ffs_cursor samplerz samplerz_ct \
        sha3_unit_m2 keccak_round_m keccak_lin mask_src sig_post2
}
if {$mode ni {fft sign sim}} { error "mode inconnu : $mode (fft, sign ou sim)" }

create_project -force ccp_$mode $here/work/$mode -part $part
foreach f $rtl { add_files -norecurse $here/rtl/$f.v }

if {$mode eq "sim"} {
    set vec [expr {$arg2 eq "" ? "v16" : $arg2}]
    set dir $here/mem/$vec
    set logn [expr {$vec eq "v16" ? 4 : 9}]
    set fh [open $dir/info.txt]; set info [read $fh]; close $fh
    regexp {ncomp=([0-9]+)} $info -> ncomp
    regexp {beta2=([0-9]+)} $info -> beta2
    set fh [open $dir/msg.hex]; set mlen [llength [read $fh]]; close $fh
    add_files -fileset sim_1 -norecurse [list $here/tb/tb_sign.v $dir/gmc.hex]
    set_property file_type {Memory Initialization Files} [get_files $dir/gmc.hex]
    set_property top tb_sign [get_filesets sim_1]
    set_property generic "LOGN=$logn NCOMP=$ncomp BETA2=$beta2" [get_filesets sim_1]
    set_property -name {xsim.simulate.xsim.more_options} \
        -value "-testplusarg DIR=$dir -testplusarg MLEN=$mlen" -objects [get_filesets sim_1]
    set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets sim_1]
    launch_simulation
    close_sim
    exit
}

add_files -norecurse $here/mem/gmc.hex
set_property file_type {Memory Initialization Files} [get_files gmc.hex]
set top [expr {$mode eq "fft" ? "fft_core" : "falcon_sign"}]
set_property top $top [current_fileset]

set period [expr {$arg2 eq "" ? 10.0 : double($arg2)}]
set out $here/reports/$mode
file mkdir $out
set xdc $out/clock.xdc
set fh [open $xdc w]; puts $fh "create_clock -name clk -period $period \[get_ports clk\]"; close $fh
add_files -fileset constrs_1 -norecurse $xdc

# -flatten_hierarchy none : garde les frontieres de modules (partages du moteur masque)
set flat [expr {$mode eq "sign" ? "none" : "rebuilt"}]
synth_design -top $top -part $part -mode out_of_context -flatten_hierarchy $flat
report_utilization -file $out/utilization_synth.rpt
write_checkpoint -force $out/post_synth.dcp
opt_design
place_design
phys_opt_design
route_design
report_utilization -file $out/utilization_route.rpt
report_utilization -hierarchical -file $out/utilization_hier.rpt
report_timing_summary -file $out/timing.rpt
report_drc -file $out/drc.rpt
write_checkpoint -force $out/post_route.dcp

set path [get_timing_paths -max_paths 1 -setup]
set wns [get_property SLACK $path]
set msg [format "periode %.3f ns, WNS %.3f ns, Fmax estimee %.1f MHz" $period $wns [expr {1000.0/($period-$wns)}]]
puts $msg
set fh [open $out/fmax.txt w]; puts $fh $msg; close $fh
