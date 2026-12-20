# Hardened first-order masked Keccak — `sha3_unit_m2.v`

**Warning: this is not a "100 % masked" Keccak, nor a "100 % proven constant-time" one.** It is the 2-share DOM structure of v11 with three structural fixes. The exact status is given below.

## Files
- `RTL/sha3_unit_m2.v`: hardened SHAKE-256 engine (same function and same duration as `sha3_unit_m.v`: 48 cycles per permutation).
- `RTL/keccak_round_m.v`, `keccak_lin.v`, `mask_src.v`: unchanged from v11 (DOM round, linear layers, placeholder randomness source).
- `RTL/sha3_unit.v`, `keccak_round.v`, `sha3_unit_m.v`: unmasked and v11 engines, provided for the comparative leakage test.
- `sim/sha3/`: `tb_sha3_m2.v` + `check_sha3_m2.py` (comparison with `hashlib`).
- `sim/tvla/`: value-level leakage test (`tb_tvla.v`, `run_tvla.sh`, `tvla_stats.py`) and its output (`results_60_runs.log`).
- `analysis/`: `chi_ti_check.py`, `chi_search.py` (exhaustive search for a uniform 3-share chi: none found among 512).

## What changes with respect to v11
1. The seed enters as **two shares** (`seed0`, `seed1`): it never exists in clear in the module.
2. The recombination of the shares is **gated before the XOR** (v11: XOR of the whole state at every cycle, then AND). `keep` attributes added, **not verified** after synthesis.
3. Only the outgoing bytes are recombined: 40 (nonce), the served 18-byte word (PRNG), the public squeezed bytes (hash-to-point).

## Verified
- Re-run for v12 with Verilator 5.020 (`sim/sha3/check_sha3_m2_vl.py`, log `results/sha3_m2_hashlib_verilator.log`): 9 cases against `hashlib` (messages of 0 to 300 bytes, up to 512 coefficients): hash-to-point, nonce and 20 PRNG words identical, 0 failures. (The original archive reported the same check with Icarus Verilog 12.)
- Fixed-versus-random leakage test (`sim/tvla/run_tvla_vl.sh`, Verilator 5.020), three engines. With 400 runs per class (`results/tvla_verilator_400.log`): unmasked engine |t| = 17.4 at the load cycle; v11 recombined node 17.4 at the load cycle, shares ≤ 2.8; v12 shares ≤ 2.5, recombined node 0.1. With 60 runs per class (`results/tvla_verilator_60.log`): unmasked 6.2, v11 recombined node 6.2, v12 shares ≤ 3.4, recombined node 0. The original archive log is `sim/tvla/results_60_runs.log` (Icarus, 60 runs per class).

## NOT done / limits
- **Integration:** this archive was first delivered without integration into `falcon_sign`. It is integrated in v12 (`falcon_sign` has ports `seed0`, `seed1` and two share registers; the test bench supplies the shares). End-to-end simulations are in `results/` (`*_v12.log`).
- `mask_src.v` is a **placeholder** (xorshift), not a TRNG; the fresh randomness required is 1600 bits every 2 cycles.
- The leakage test is a sanity test: values only, no glitch or noise, a single nonce block, one fixed seed, low power (60 runs per class). It does not validate the masking.
- First-order DOM argument only, without formal proof or evaluation on hardware.
- The PRNG words leave in clear towards an unmasked sampler.
- Durations: none depends on a secret; those that vary depend on public data (message length, hash rejection, sampler pacing).
- `tb_tvla.v` uses a slow popcount function (loop): with Icarus the 3 engines take about twenty minutes; with Verilator (`run_tvla_vl.sh`) 400 runs per class take under a minute.
