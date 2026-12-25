#!/bin/sh
# End-to-end signer simulation with Verilator 5 using the FOUR RESTRUCTURED files of vivado/rtl/ over RTL/.
# usage (from anywhere): vivado/scripts/run_verilator_restructured.sh <LOGN> <vecdir> <mlen> [orig]
#   LOGN: 4 (n=16), 6 (n=64), 9 (n=512); vecdir: e.g. sim/vectors/v512; mlen: message length (v512: 100, w512_2: 0, w512_3: 300, v16/v64: 41)
#   4th argument "orig": use the unmodified RTL/ instead (reference run).
# Needs sim/vectors/<dir>/wf.hex and wG.hex (see vivado/vectors_fix/). Output: the log of tb_sign on stdout.
HERE=$(cd "$(dirname "$0")" && pwd)
TOP=$(cd "$HERE/../.." && pwd)          # repository root (contains RTL/ and sim/)
LOGN=$1; D=$(cd "$2" && pwd); ML=$3
W=$(mktemp -d /tmp/ccp_rtl.XXXXXX)
cp "$TOP"/RTL/*.v "$W"/
[ "$4" = "orig" ] || cp "$HERE"/../rtl/fft_core.v "$HERE"/../rtl/fxp_butterfly_k.v "$HERE"/../rtl/fxp_butterfly_ki.v "$HERE"/../rtl/sig_post2.v "$W"/
NC=$(sed -n 's/.*ncomp=\([0-9]*\).*/\1/p' "$D/info.txt"); B2=$(sed -n 's/.*beta2=\([0-9]*\).*/\1/p' "$D/info.txt")
cd "$TOP/sim"
verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -O3 --x-assign fast --x-initial fast -j 4 --top-module tb_sign \
  -GCT=${CT:-0} -GNIT=${NIT:-64} -GLOGN=$LOGN -GNCOMP=$NC -GBETA2=$B2 -GGMFILE="\"$D/gmc.hex\"" -Mdir "$W/obj" tb_sign.v \
  $W/falcon_sign.v $W/fft_core.v $W/ffsampling.v $W/ffs_cursor.v $W/fxp_butterfly_ki.v $W/fxp_butterfly_k.v $W/samplerz.v $W/samplerz_ct.v \
  $W/sha3_unit_m2.v $W/sha3_unit_m.v $W/keccak_round_m.v $W/keccak_lin.v $W/mask_src.v $W/sig_post2.v >/dev/null 2>&1 || { echo "verilator build failed"; exit 1; }
"$W/obj/Vtb_sign" +DIR="$D" +MLEN=$ML
rm -rf "$W"
