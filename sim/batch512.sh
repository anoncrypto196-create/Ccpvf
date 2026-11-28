#!/bin/sh
# Runs the two remaining n=512 vectors (w512_2: empty message, w512_3: 300-byte message). ~25 min each on one core.
cd "$(dirname "$0")"
for k in 2 3; do ml=$([ $k = 2 ] && echo 0 || echo 300); ./run_sign.sh 9 vectors/w512_$k $ml > ../results/log512_k$k.txt 2>&1; done
echo done > ../results/batch512.flag
