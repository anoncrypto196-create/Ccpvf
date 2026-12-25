#!/usr/bin/env python3
"""Prepare the vectors of sim/vectors/<v> of the repository for Windows.
Windows does not distinguish wf.hex / wF.hex nor wg.hex / wG.hex: they overwrite each other on extraction.
Usage: python3 prepare_vectors.py SRC_DIR DST_DIR   (run it under Linux/WSL, or on a clone that preserves case)
Writes wf_min.hex, wF_maj.hex, wg_min.hex, wG_maj.hex (the names read by tb/tb_sign.v)."""
import sys, shutil, os
src, dst = sys.argv[1:3]
os.makedirs(dst, exist_ok=True)
ren = {"wf.hex": "wf_min.hex", "wF.hex": "wF_maj.hex", "wg.hex": "wg_min.hex", "wG.hex": "wG_maj.hex"}
for f in os.listdir(src):
    if f.endswith(".pkl"): continue          # pickles: never needed here
    shutil.copy(os.path.join(src, f), os.path.join(dst, ren.get(f, f)))
print("ok:", dst)
