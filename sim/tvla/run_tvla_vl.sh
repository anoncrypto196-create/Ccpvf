#!/bin/sh
# Same test as run_tvla.sh but with Verilator 5 (--binary --timing), much faster than Icarus Verilog.
# Usage: ./run_tvla_vl.sh [NRUN]   (NRUN runs per class, default 400; 2*NRUN runs in total per engine)
cd "$(dirname "$0")"; N=${1:-400}; R=../../RTL
for v in UNMASKED OLD NEW; do
  case $v in
    UNMASKED) SRC="$R/sha3_unit.v $R/keccak_round.v";;
    OLD) SRC="$R/sha3_unit_m.v $R/keccak_round_m.v $R/keccak_lin.v $R/mask_src.v";;
    NEW) SRC="$R/sha3_unit_m2.v $R/keccak_round_m.v $R/keccak_lin.v $R/mask_src.v";;
  esac
  rm -rf /tmp/vl_tvla_$v
  verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -D$v --top-module tb_tvla -GNRUN=$N -Mdir /tmp/vl_tvla_$v -o tvla tb_tvla.v $SRC >/dev/null 2>&1 || exit 1
  /tmp/vl_tvla_$v/tvla > /dev/null && mv tvla_trace.txt trace_$v.txt
done
python3 tvla_stats.py
