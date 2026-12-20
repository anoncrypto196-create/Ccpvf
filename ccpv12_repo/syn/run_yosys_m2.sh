#!/bin/bash
# usage: ./run_yosys_m2.sh <top> <tag> [x7|ecp5|both]   (run from this directory; same flow as run_yosys.sh)
# Same files as run_yosys.sh, but with the masked Keccak sha3_unit_m2 instead of sha3_unit.
cd "$(dirname "$0")"
TOP=$1; T=$2; W=${3:-both}
R=../RTL; F="$R/falcon_sign.v $R/fft_core.v $R/ffsampling.v $R/ffs_cursor.v $R/fxp_butterfly_ki.v $R/fxp_butterfly_k.v $R/samplerz.v $R/sha3_unit_m2.v $R/keccak_round_m.v $R/keccak_lin.v $R/mask_src.v $R/sig_post2.v"
[ "$W" != ecp5 ] && yosys -l ${T}_x7.log   -p "read_verilog $F; synth_xilinx -top $TOP -family xc7; stat" >/dev/null 2>&1
[ "$W" != x7 ]   && yosys -l ${T}_ecp5.log -p "read_verilog $F; synth_ecp5 -top $TOP -json ${T}.json; stat" >/dev/null 2>&1
echo done > ${T}_syn.flag
