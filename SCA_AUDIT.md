# Side-channel (SCA) audit of the CCP signer — v9 fix, v11 and v12 additions

## What was done and verified (v9 fix)

**Fix: `RTL/sig_post2.v`, compression drain with fixed latency.**
Before: the number of cycles of the "s2" pass depended on the values of s2 (1 to 4 drain cycles per coefficient). For a *rejected* attempt (norm too large), s2 is never published: its duration therefore leaked information about a non-public vector. After: exactly 4 drain cycles per coefficient (3 byte slots + 1 output slot), whatever the value.

Evidence (Icarus Verilog 12):
- `sim/tb_post_timing.v`: 400 random passes (amplitudes 5 to 3000, including out of range); bytes, `ob_cnt`, `norm_ok`, `comp_ok` identical to the old module; duration of a pass **constant = 322 cycles** (old: 202 to 271 depending on data).
- End-to-end signatures identical byte for byte to the model: n=16 (73/73), n=16 with retry (2 attempts, 73/73, post-processing phase 300 = 2 × 150, hence identical from one attempt to the other), n=64 (145/145).
- Overhead: n=16 6034 → 6051 cycles; n=64 29 451 → 29 516 (≈ +1 cycle per coefficient).
- **Important caveat (measured)**: with the feeding rhythm of the signer (one coefficient every 4 cycles), the old module stayed at 258 cycles for small coefficients and varied (267–282) only for very large ones; on the 3 real n=512 keys its post-processing phase was 4101 cycles in all 3 cases. The dependency existed at module level but was almost entirely hidden by the pacing; the fix removes it by construction.
- **n=512 simulated in RTL (Verilator, 3 real keys, messages of 0/100/300 bytes)** with fixed post-processing + masked Keccak: signatures identical to the model (666/666), accepted by PQClean (forgery rejected), 278 628 / 274 360 / 278 122 cycles, post-processing phase 4614 in all 3 cases; total overhead for 100 bytes: +801 cycles (+0.3 %) = 513 (post) + 240 (hash) + 24 (nonce) + 24 (ffSampling).

## Review of the rest of the RTL (reading + simulation)

| Block | Secret-dependent control / addresses? | Status |
|---|---|---|
| `fft_core`, `ffs_cursor`, `ffsampling` (excluding the sampler), sequencer of `falcon_sign` | No: fixed counters and schedule | OK |
| `samplerz` — CDT | Parallel comparison, no early exit | OK in time |
| `samplerz` — rejection loop | Random number of iterations; distribution independent of µ and of the output, dependence on σ' ≤ ~1.5e-5 (Tab. 3 of the paper); 60 fixed cycles per iteration | Residual leakage accepted as in the Falcon specification; **removed by the `samplerz_ct` variant (see below)** |
| `sig_post2` | Duration depended on s2 | **Fixed** |
| Retry (norm / compression) | Number of attempts visible through timing | Public by construction (specification) |
| Hash-to-point, signature length, zero-fill | Depend on public data | OK |

## First-order masked Keccak (v11 addition) — `RTL/sha3_unit_m.v`, `keccak_round_m.v`, `keccak_lin.v`, `mask_src.v`

The SHAKE-256 engine (which absorbs the secret seed at every block of the counter-mode PRNG) is replaced in `falcon_sign` by a **2-share** version: linear layers per share, chi in DOM (1600 bits of fresh randomness per round), a register stage between cross terms and output, iota on share 0 only, 2 cycles per round (48 per permutation). The load `seed‖dom‖ctr` is shared with a fresh mask; the shares are recombined only in the output states (`S_SQ`, `S_BRDY`) and forced to 0 elsewhere.

Verified (Icarus Verilog): hash-to-point, nonce and 20 PRNG words identical to `hashlib` for 7 cases (messages of 0 to 300 bytes, up to 512 coefficients); end-to-end signatures identical to the model: n=16 (6123 cycles), n=16 with retry (13 962), n=64 (29 588), i.e. ≈ +72 cycles per attempt. n=512: see above. Area: not measured at the time of v11 (order of magnitude: state ×2 and ~8000 more flip-flops, plus the randomness source); measured after synthesis in v12 (see the v12 section).

**Limits, not to be passed over in silence:**
1. `mask_src.v` is a **placeholder** (25 xorshift64), neither a TRNG nor a cryptographic generator; a real source (1600 bits/cycle) is needed to claim anything.
2. The 256-bit seed arrives **unshared** (port `seed`, register `seed_r` of `falcon_sign`): its leakage at load time is not addressed (changed in v12, see below).
3. The PRNG words leave recombined and go to the **unmasked** sampler: the masking protects only the internal Keccak state.
4. First-order DOM argument only, without formal proof (no composition check) and **without leakage evaluation** (TVLA/CPA). No higher-order protection.

## Constant-iteration sampler (v11 addition) — `RTL/samplerz_ct.v` (supplied by the author), parameters `CT`, `NIT`

Always NIT = 64 iterations, the first accepted candidate is kept by a multiplexer (no branch), 64 random words consumed per call, 8 + 60·64 = 3848 cycles per call. If no iteration accepts, `fail` is raised; `ffsampling` keeps it (sticky) and `falcon_sign` abandons the attempt. Failure probability ≈ 2^-79 per call (≈ 2^-69 per attempt), **not included in the Rényi analysis**.

Verified (Verilator 5.020, `sim/run_ct_regression.sh`, results in `results/ct_regression_v11.txt`):
- n=16, NIT=64: signature identical to the model (126 303 cycles).
- n=16, NIT=6 (3 cases with a failing call): `ffs_fail` raised exactly as the model counts it; number of attempts (3, 2, 5) and bytes identical; ffSampling phase of 13 956 cycles at each attempt. In these cases the norm also fails (a failing call returns 0): the path is exercised, but the filtering by the flag is not independently necessary there.
- n=512, NIT=64, 5 keys, messages of 0/100/300 bytes: 6 signatures identical to the model (666/666) and accepted by PQClean (forgery rejected). All phases have the same duration, except the hash-to-point (1025–1721 cycles) and the zero-fill (12 or 16 cycles), which depend only on public data. ffSampling = 4 080 676 cycles (= 1024·3848 + 140 324) in all 6 cases, against 252 256–256 216 with the loop.
- Cost: 4 102 838 to 4 103 530 cycles in total, i.e. ≈ 14.8× the loop configuration (278 628); ≈ 82 ms at 50 MHz **as an arithmetic figure** (signer frequency not obtained).

Limits: the number of attempts remains observable (public failure event); only NIT = 64 is studied (plus 6 for the failure test); the sample multiplexer, the registers and the multiplier are not masked (**timing** property only); area not measured; default value `CT=0` to keep the old vectors valid.

## What is NOT resistant

1. **Multiplications by the key** (`T_P3_*`: x·f, x·F, x·g, x·G) and butterflies: unmasked; *shuffling* the order of j is a low-cost hardening but without proof.
2. **SamplerZ**: `z0`, `zz`, the threshold `acc >> se` and the shared multiplier are unmasked; full masking is a research topic.
3. No leakage evaluation was done.

## Suggested order of work
(1) a real randomness source + sharing of the seed; (2) TVLA evaluation of the masked Keccak on a real FPGA; (3) shuffling of the point-wise passes; (4) masking of the sampler.

## v12 — masked Keccak hardened, seed in two shares

`falcon_sign` now uses `RTL/sha3_unit_m2.v`: the seed enters as two shares (`seed0`, `seed1`) held in two registers, the clear seed no longer exists in the signer or the engine (limit 2 of the v11 list is removed for the engine and the signer registers; the shares themselves come from the test bench), and the recombination is gated before the XOR so that the unmasked node is constant 0 outside output cycles. Timings are unchanged: `results/ct_regression_v12.txt` is identical to `results/ct_regression_v11.txt`; loop-sampler n = 512: 278 628 / 274 360 / 278 122 cycles; n = 16: 6123; n = 64: 29 588; all signatures identical to the model and accepted by PQClean (n = 512).

Still open: placeholder mask source (no TRNG); no source of seed shares in the design; PRNG words go to the unmasked sampler; first-order DOM only, no formal proof; no hardware leakage evaluation (the value-level test in `sim/tvla/`, re-run with Verilator for v12 with 400 runs per class — unmasked engine and v11 recombined node |t| = 17.4 at load, v12 ≤ 2.5 on the shares and 0.1 on the recombined node, see `results/tvla_verilator_400.log` — is a zero-delay sanity check and does not validate the masking); `keep` attributes unverified after synthesis; area measured only after Yosys synthesis (see `results/yosys_m2_summary.txt`: +76 % LUT on Xilinx 7-series, +43 % LUT4 on ECP5), no place-and-route; multiplications by the key and SamplerZ unmasked.
