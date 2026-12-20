#!/bin/sh
# Constant-iteration sampler (samplerz_ct.v) regression with Verilator 5 and the PQClean verifier.
#   n = 16, NIT = 64 ; n = 16, NIT = 6 (the 'fail' path is exercised: attempts discarded by ffs_fail) ; n = 512, NIT = 64 on 5 keys / 3 message lengths.
# Prints one line per run: cycles, the duration of each phase, signature comparison with the model, PQClean verdict (n = 512).
cd "$(dirname "$0")"
run() { # name logn nit mlen
  CT=1 NIT=$3 sh run_sign_verilator.sh $2 vectors_ct/$1 $4 > /tmp/ct_$1.log 2>&1
  echo "$1 NIT=$3: $(grep -m1 DONE /tmp/ct_$1.log) | phases $(grep PHASE /tmp/ct_$1.log | awk '{printf "%s ", $3}') | $(grep -m1 RESULT /tmp/ct_$1.log)"
}
run v16_nit64 4 64 41
for s in 2 4 9; do run f16_nit6_seed$s 4 6 41; done
run n512_a 9 64 100; run n512_b 9 64 0; run n512_c 9 64 300; run n512_d 9 64 100; run n512_e 9 64 100; run n512_f 9 64 100
for x in a b c d e f; do echo -n "n512_$x PQClean: "; python3 verify_ref.py vectors_ct/n512_$x /tmp/ct_n512_$x.log | tr '\n' ' '; echo; done
