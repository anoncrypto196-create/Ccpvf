#!/bin/sh
# usage: ./run_sign.sh <LOGN> <vecdir> <mlen>      (run from anywhere; vecdir e.g. vectors/v512)
HERE=$(cd "$(dirname "$0")" && pwd)
LOGN=$1; D=$(cd "$2" && pwd); ML=$3; R=$HERE/../RTL
NC=$(sed -n 's/.*ncomp=\([0-9]*\).*/\1/p' $D/info.txt); B2=$(sed -n 's/.*beta2=\([0-9]*\).*/\1/p' $D/info.txt)
cd "$HERE"
iverilog -g2005 -s tb_sign -P tb_sign.LOGN=$LOGN -P tb_sign.CT=${CT:-0} -P tb_sign.NIT=${NIT:-64} -P tb_sign.NCOMP=$NC -P tb_sign.BETA2=$B2 -P "tb_sign.GMFILE=\"$D/gmc.hex\"" -o /tmp/tb_sign_$LOGN tb_sign.v \
  $R/falcon_sign.v $R/fft_core.v $R/ffsampling.v $R/ffs_cursor.v $R/fxp_butterfly_ki.v $R/fxp_butterfly_k.v $R/samplerz.v $R/samplerz_ct.v $R/sha3_unit_m2.v $R/sha3_unit_m.v $R/keccak_round_m.v $R/keccak_lin.v $R/mask_src.v $R/sig_post2.v 2>&1 | grep -v 'Unable to get'
timeout 3000 vvp /tmp/tb_sign_$LOGN +DIR=$D +MLEN=$ML
