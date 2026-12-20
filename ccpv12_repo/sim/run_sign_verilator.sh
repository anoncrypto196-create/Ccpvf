#!/bin/sh
# usage: ./run_sign_verilator.sh <LOGN> <vecdir> <mlen>   (Verilator 5, ~1 s for n = 512 instead of tens of minutes with Icarus)
HERE=$(cd "$(dirname "$0")" && pwd)
LOGN=$1; D=$(cd "$2" && pwd); ML=$3; R=$HERE/../RTL
NC=$(sed -n 's/.*ncomp=\([0-9]*\).*/\1/p' $D/info.txt); B2=$(sed -n 's/.*beta2=\([0-9]*\).*/\1/p' $D/info.txt)
cd "$HERE"
verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -O3 --x-assign fast --x-initial fast -j 4 --top-module tb_sign \
  -GCT=${CT:-0} -GNIT=${NIT:-64} -GLOGN=$LOGN -GNCOMP=$NC -GBETA2=$B2 -GGMFILE="\"$D/gmc.hex\"" -Mdir /tmp/vl_sign_$LOGN tb_sign.v \
  $R/falcon_sign.v $R/fft_core.v $R/ffsampling.v $R/ffs_cursor.v $R/fxp_butterfly_ki.v $R/fxp_butterfly_k.v $R/samplerz.v $R/samplerz_ct.v \
  $R/sha3_unit_m2.v $R/sha3_unit_m.v $R/keccak_round_m.v $R/keccak_lin.v $R/mask_src.v $R/sig_post2.v >/dev/null 2>&1 || exit 1
/tmp/vl_sign_$LOGN/Vtb_sign +DIR=$D +MLEN=$ML
