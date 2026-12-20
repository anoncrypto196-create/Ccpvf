# CCP v12 — Complex-Cursor Paradigm: fixed-point Falcon signing datapath

RTL, bit-accurate Python models, simulation vectors and synthesis scripts that accompany the paper
*The Complex-Cursor Paradigm in Lattice-Based Signatures* (v12).

## Layout

| Folder | Content |
|---|---|
| `RTL/` | Verilog sources. Signing top: `falcon_sign.v`; `fft_core.v`, `ffsampling.v`, `ffs_cursor.v`, `samplerz.v` (with the `rej` correction of the acceptance test), `fxp_butterfly_k.v`, `fxp_butterfly_ki.v` (bidirectional), `sha3_unit.v` + `keccak_round.v` (one shared SHAKE-256), `sig_post2.v`. `fxp_butterfly.v` (reference, 3 ranks) and `fxp_butterfly_p.v` (4-mult. pipelined) are the ablation variants of the paper; the signing top does not use them. |
| `model/` | `ccp_sign_model.py` (integer SamplerZ, FFT, ffSampling, key generation, hash-to-point, compression, verifier), `hw_model.py` (bit-exact model of the full signer RTL), `mkvec.py` (writes simulation vectors), `gen_key512.py`, `keys/*.pkl` (n = 16, 64, 512 ×5, 1024 ×2). |
| `sim/` | `tb_sign.v` + `run_sign.sh` (end-to-end signing, Icarus Verilog), `verify_ref.py` (PQClean verification), `pq_many.py` (many signatures checked by PQClean), `sha3/` (SHAKE-256 unit vs `hashlib`), `ffs/` (ffSampling regression: `gen_ffs.py`, `tb_ffsampling.v`, `data/`), `vectors/` (`v16`, `v64`, `v512`, `w512_2`, `w512_3`, `t16_*`). |
| `renyi/` | Scripts of the Rényi analysis of the SamplerZ (paper, Section 5.9.7): `renyi.py`, `table.py` (-> `table512.txt`), `keys.py`, `realkeys.py` (-> `realkeys.txt`), `leaves_*.json`, `README.txt`. They import `model/ccp_sign_model.py`. |
| `syn/` | `run_yosys.sh` (unmasked engine), `run_yosys_m2.sh` (masked engine), Xilinx 7-series and ECP5; twiddle ROM `gmc.hex`. |
| `results/` | `RESULTS.md` (status report of v10), n = 512 simulation log, PQClean outputs, gzipped Yosys logs, partial nextpnr log. |

## What is new in v12 (hardened masked Keccak, shared seed)

* `RTL/sha3_unit_m2.v` replaces `sha3_unit_m.v` in `falcon_sign.v` (same function, same 48-cycle permutation, same durations). The seed enters as **two Boolean shares**: `falcon_sign` now has ports `seed0`, `seed1` (seed = seed0 ^ seed1) and registers `seed0_r`, `seed1_r` instead of `seed` / `seed_r`; the clear seed no longer exists in the signer or in the engine. The recombination of the shares is gated **before** the XOR and only the outgoing bytes are recombined (nonce, one 18-byte PRNG word, public squeezed bytes). `sha3_unit_m.v` is kept for reference and for the comparison tests.
* `sim/tb_sign.v` draws `seed1` at random and sets `seed0 = seed ^ seed1`. `run_sign.sh` and `run_sign_verilator.sh` compile `sha3_unit_m2.v`.
* Results (`results/`): `ct_regression_v12.txt` (identical, line by line, to `ct_regression_v11.txt`), `sim_n512_ct_{a..f}_v12.log` (n = 512, CT = 1, NIT = 64), `sim_n512_{v512,w512_2,w512_3}_v12.log` (n = 512, loop sampler: 278 628 / 274 360 / 278 122 cycles, 666/666 bytes), `sim_n16_v16_v12.log` (6123 cycles), `sim_n64_v64_v12.log` (29 588 cycles). All n = 512 signatures were accepted by PQClean (`sim/verify_ref.py`, pqcrypto 0.3.4), a modified copy being rejected.
* `sim/sha3/tb_sha3_m2.v` + `check_sha3_m2.py` (comparison with `hashlib`), `sim/tvla/` (value-level fixed/random test and its log `results_60_runs.log`), `analysis/` (`chi_ti_check.py`, `chi_search.py`) and `RTL/README_sha3_unit_m2.md` come from the masked-Keccak archive. The `hashlib` check and the value-level test were re-run with Verilator 5.020 for v12 (`sim/sha3/check_sha3_m2_vl.py`, `sim/tvla/run_tvla_vl.sh`; logs `results/sha3_m2_hashlib_verilator.log`, `results/tvla_verilator_60.log`, `results/tvla_verilator_400.log`: 9/9 cases identical to `hashlib`; with 400 runs per class the unmasked engine and the v11 recombined node reach |t| = 17.4 at the load cycle, v12 stays at |t| ≤ 2.5 on the shares and 0.1 on the recombined node). `analysis/chi_search.py` was not re-run; `sim/tvla/results_60_runs.log` is the log of the original archive.
* **Not covered:** `mask_src.v` is still a placeholder (xorshift), not a TRNG; the seed shares are produced by the test bench; the PRNG words reach an unmasked sampler; first-order DOM argument only, no formal proof, no hardware leakage evaluation; the `keep` attributes were not checked after synthesis. Area with the masked engine (Yosys 0.33, `syn/run_yosys_m2.sh`, `results/yosys_m2_summary.txt`): Xilinx 7-series 50 415 LUT / 21 766 FF (unmasked: 28 710 / about 11 900), ECP5 82 016 LUT4 / 29 770 FF (unmasked: 57 525 / 19 911), about 98 % of the LUT4 of an ECP5-85k; no place-and-route, no fmax. The older Yosys logs in `results/` and `syn/run_yosys.sh` are for the unmasked `sha3_unit.v`.
* The paper is `CCPv12.tex` / `CCPv12.pdf` (class `iacrtrans`, not included).

## What is new in v11 (timing hardening)

* `RTL/sig_post2.v`: the drain of the compression buffer now takes exactly 4 cycles per coefficient. Before, the duration of the s2 pass depended on the coefficients of s2, including those of rejected attempts (never published). `sim/tb_post_timing.v` checks, on 400 random passes, that the output is identical to the previous module and that a pass lasts a constant 322 cycles (previous module: 202-271).
* End-to-end signatures re-simulated and identical to the model: n = 16 (73/73 bytes), n = 16 with retry (2 attempts, 73/73), n = 64 (145/145). Cost: about +1 cycle per coefficient (n = 16: 6034 -> 6051; n = 64: 29451 -> 29516). n = 512 is covered by `sim/run_sign_verilator.sh` (see below).
* `SCA_AUDIT.md`: review of the control flow and list of what is NOT protected. This is timing only: no masking, no power/EM protection, no leakage evaluation.

```sh
cd sim
iverilog -g2005 -s tb_post_timing -o /tmp/tb_post tb_post_timing.v ../RTL/sig_post2.v sig_post2_ref_v10.v
vvp /tmp/tb_post          # expects: PASS
```

## Masked Keccak (v11)

`RTL/sha3_unit_m.v` (+ `keccak_round_m.v`, `keccak_lin.v`, `mask_src.v`) is a first-order (2-share, DOM) masked SHAKE-256 engine, used by `falcon_sign.v` in v11 in place of `sha3_unit.v` (replaced in v12 by `sha3_unit_m2.v`, see above). Check against hashlib: `cd sim/sha3 && CASES="((0,16),(41,16))" python3 check_sha3_m.py` (full list: omit `CASES`; slow). `run_sign.sh` now compiles the masked engine. Verified: n = 16 (6123 cycles), n = 16 with retry (13962), n = 64 (29588), and n = 512 on the three real keys (278628 / 274360 / 278122 cycles, 666/666 bytes identical to the model, accepted by PQClean: `python3 sim/verify_ref.py sim/vectors/v512 results/sim_n512_v512_v11.log`). Fast n = 512 run: `cd sim && ./run_sign_verilator.sh 9 vectors/v512 100` (needs Verilator 5). **`mask_src.v` is a placeholder, not a TRNG; the seed input is not shared; no leakage evaluation.** See `SCA_AUDIT.md`.

## Constant-iteration sampler (v11)

`RTL/samplerz_ct.v` (always NIT = 64 iterations, `fail` flag) is selected by the parameter `CT=1` of `falcon_sign` / `ffsampling` (default `CT=0` keeps the loop sampler and the original vectors). The model uses exactly NIT words per call when `CCP_NIT=<NIT>` is set: `CCP_NIT=64 python3 model/mkvec.py 512 1 100 1 out`. Regression (Verilator 5, about 4 minutes): `cd sim && ./run_ct_regression.sh` (vectors in `sim/vectors_ct/`, output in `results/ct_regression_v11.txt`). n = 512: 5 keys, 6 signatures identical to the model and accepted by PQClean, ffSampling always 4080676 cycles, total about 4.10 M cycles (14.8x the loop sampler). Timing property only; see `SCA_AUDIT.md`.

## Reproduce

Requirements: Icarus Verilog 12, Yosys 0.33, nextpnr-ecp5 0.11, Python 3 with `numpy` and `pqcrypto` (`pip install -r requirements.txt`).

```sh
# vectors (model + key files) and RTL simulation, n = 512 (~25 min on one core)
python3 model/mkvec.py 512 1 100 1 $PWD/sim/vectors/v512
cd sim && ./run_sign.sh 9 vectors/v512 100 > ../results/sim_n512_key1.log
python3 verify_ref.py vectors/v512 ../results/sim_n512_key1.log    # PQClean verification of the RTL output

# SHAKE-256 unit vs hashlib
cd sim/sha3 && python3 check_sha3.py

# synthesis
cd syn && ./run_yosys.sh falcon_sign top
nextpnr-ecp5 --85k --package CABGA381 --speed 6 --json top.json --freq 50 --seed 1 --out-of-context
```

`mkvec.py` arguments: `n key_seed message_length sig_seed outdir`. `run_sign.sh` arguments: `LOGN vecdir message_length`.

## Status (see `results/RESULTS.md`)

* n = 512, key 1, 100-byte message: RTL signature identical to the model (666/666 bytes), 277 827 cycles, accepted by the PQClean Falcon-padded-512 verifier, a one-bit-modified copy rejected.
* n = 16 (messages of 0, 135, 300 bytes, and a retry case) and n = 64: identical to the model.
* The model signatures (n = 512 ×5 keys, n = 1024 ×2 keys) are accepted by PQClean (`results/pqclean_many.txt`); these are model results, not RTL.
* Yosys, n = 512 top: ≈ 28.7k LUT / 114 DSP48E1 (7-series); 57 525 LUT4 / 115 MULT18X18D / 90 DP16KD (ECP5).

## Not done / not in this repository

* No maximum frequency: the nextpnr run was not finished (`results/top_pnr_partial.log`).
* `w512_2` and `w512_3` have model vectors but their RTL simulation was not finished (`sim/batch512.sh`). Retry at n = 512 was only tested in RTL at n = 16.
* n = 1024 is not supported by the top (`tr_ld_addr` has 12 bits, the tree needs 13).
* The paper also cites `tb_samplerz.v` (self-checking SamplerZ testbench and its 3072 golden vectors), `gsa.py` and `ref_fft_check.py`. They were not part of the files used to build this repository and are not included. The Rényi scripts are in `renyi/`; the threshold control at the end of `renyi.py` also needs the older model with the saturating acceptance test (`CCP_MODEL_OLD`), which is not included.
* Not included for size: the bundled `pqcrypto` copy (use `pip install pqcrypto`; results were obtained with 0.3.4), `syn/top.json` (regenerated by `run_yosys.sh`).
* The PRNG is SHAKE-256 in counter mode, not ChaCha20: signatures are valid but their distribution is not that of the reference implementation. No side-channel evaluation.
* `model/keys/*.pkl` are Python pickles: load them only from this repository.
