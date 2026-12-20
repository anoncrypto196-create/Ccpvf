#!/bin/bash
# usage: ./run_yosys.sh <top> <tag>     (run from this directory; LOGN=9, GMFILE=gmc.hex defaults)
# e.g.   ./run_yosys.sh falcon_sign top   -> top_x7.log (Xilinx 7-series), top_ecp5.log + top.json (ECP5)
cd "$(dirname "$0")"
TOP=$1; T=$2
R=../RTL; F="$R/falcon_sign.v $R/fft_core.v $R/ffsampling.v $R/ffs_cursor.v $R/fxp_butterfly_ki.v $R/fxp_butterfly_k.v $R/samplerz.v $R/sha3_unit.v $R/keccak_round.v $R/sig_post2.v"
yosys -l ${T}_x7.log   -p "read_verilog $F; synth_xilinx -top $TOP -family xc7; stat" >/dev/null 2>&1
yosys -l ${T}_ecp5.log -p "read_verilog $F; synth_ecp5 -top $TOP -json ${T}.json; stat" >/dev/null 2>&1
echo done > ${T}_syn.flag
