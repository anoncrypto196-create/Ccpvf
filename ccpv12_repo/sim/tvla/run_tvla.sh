#!/bin/sh
# Value-level first-order leakage test: fixed vs random seed, 3 engines.  Usage: ./run_tvla.sh [NRUN]   (default 400 runs per class)
cd "$(dirname "$0")"; N=${1:-400}; R=../../RTL
for v in UNMASKED OLD NEW; do
  case $v in
    UNMASKED) SRC="$R/sha3_unit.v $R/keccak_round.v";;
    OLD) SRC="$R/sha3_unit_m.v $R/keccak_round_m.v $R/keccak_lin.v $R/mask_src.v";;
    NEW) SRC="$R/sha3_unit_m2.v $R/keccak_round_m.v $R/keccak_lin.v $R/mask_src.v";;
  esac
  iverilog -g2012 -D$v -s tb_tvla -P tb_tvla.NRUN=$N -o /tmp/tvla_$v tb_tvla.v $SRC || exit 1
  vvp /tmp/tvla_$v > /dev/null && mv tvla_trace.txt trace_$v.txt
done
python3 tvla_stats.py
