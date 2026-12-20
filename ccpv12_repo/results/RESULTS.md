# Complete Falcon-512 signature in RTL — status and results

Date: 28 November 2026 (v10 report; later changes are described in `README.md`, `SCA_AUDIT.md` and `results/yosys_m2_summary.txt`). Everything below was measured in this environment (Icarus Verilog, Yosys 0.33, nextpnr-ecp5).

## 1. Contents of the archive

| Directory | Contents |
|---|---|
| `RTL/` | `falcon_sign.v` (top), `sha3_unit.v` + `keccak_round.v` (shared SHAKE-256), `sig_post2.v`, `fft_core.v` (port `ext_*` added), `ffsampling.v` (ports `t_ld_z`, `z_rd_t`, parameter `LSH`), `fxp_butterfly_ki.v` (input `cmb`, `TC`), `samplerz.v` (fixed), `ffs_cursor.v`, `fxp_butterfly_k.v` |
| `model/` | `ccp_sign_model.py` (original model), `hw_model.py` (bit-exact model of the RTL), `mkvec.py` (vectors), `.pkl` keys |
| `sim/` | `tb_sign.v`, `run_sign.sh`, `verify_ref.py`, `sha3/` (test against hashlib), `ffs/` (ffsampling regression), vectors `v16`, `v64`, `v512`, `w512_2`, `w512_3`, cases `t16_*` |
| `syn/` | `run_yosys.sh`, `gmc.hex`, Yosys results of the top |
| `results/` | n=512 simulation logs, synthesis, PQClean verification |
| (external) | PQClean verifier (`pqcrypto` 0.3.4, see `requirements.txt`), used by `verify_ref.py` |

## 2. Implemented flow (per attempt)

nonce → hash-to-point → FFT(c) → targets t0,t1 → ffSampling → x = t − z → s2′, s1′ (two chained butterflies per output) → iFFT → rounding, norm, compression of s2 → if rejected, new attempt with a new nonce (8 at most).
The design contains **two butterflies** (the one of `fft_core`, also used for the point-wise steps, and the one of `ffsampling`) and **a single SHAKE-256 engine** (hash, nonce, PRNG, never simultaneous).

## 3. Choices that differ from the original model (RTL and `hw_model.py` aligned)

- **ℓ10 in Q6.58** (`LSH=58`) instead of Q2.62. With Q2.62 the model fails from n=64 on (0 valid signatures out of 5, overflows); with Q6.58, 5 out of 5. An n=16 ffsampling regression with `LSH=62` stays identical to the former result (6105 cycles).
- Nonce = SHAKE256(seed‖0x01‖attempt_le32)[0:40].
- Sampler PRNG in counter mode: SHAKE256(seed‖0x02‖block_le32), 7 words of 137 bits per block (18 bytes big-endian). After each ffSampling, the stream resumes at the next block.
- Compression rejects |s2| > 2047.
- The PRNG is not a ChaCha20 as in Falcon: the distribution of the signatures is therefore not that of the reference implementation, but the signatures remain valid.

## 4. Functional verification

| Test | Result |
|---|---|
| `sha3_unit` against `hashlib` (9 cases: messages of 0 to 300 bytes, n up to 512, nonce, 20 PRNG words over 3 blocks) | 0 mismatch |
| Signature n=16, messages of 0, 135 and 300 bytes | identical to the model |
| Signature n=16 with 2 attempts (retry) | identical to the model |
| Signature n=64 | identical to the model |
| **Signature n=512 (key 1, 100-byte message)** | **666/666 bytes identical to the model, 1 attempt, no overflow** |
| PQClean Falcon-padded-512 verifier on the bytes output by the RTL (n=512, key 1) | **accepted**; a copy with one flipped bit is **rejected** |

### Cycles, n=512 (key 1)

Total: **277 827 cycles**.

| Phase | Cycles |
|---|---|
| Nonce | 26 |
| Hash (absorption, hash-to-point) | 1 040 |
| Load of c into the FFT | 257 |
| Forward FFT | 1 132 |
| Targets t0, t1 | 4 096 |
| ffSampling (PRNG start included) | 256 192 |
| Computation of s2′, s1′ | 8 192 |
| Copies and iFFT (s2 and s1) | 2 778 |
| Post-processing (norm, compression) | 4 101 |
| Decision, other | 11 |

The phase counters exist only in simulation; synthesis removes them.

## 5. Synthesis (Yosys, full top, n=512; unmasked Keccak)

| Target | LUT | Registers | Multipliers | Memories |
|---|---|---|---|---|
| Xilinx 7-series (`synth_xilinx`) | ≈ 28 700 | ≈ 11 900 | 114 DSP48E1 | 42 RAMB18 + 20 RAMB36 |
| ECP5 (`synth_ecp5`) | 57 525 LUT4 | 19 911 | 115 MULT18X18D | 90 DP16KD |

On ECP5 this is about 69 % of the LUTs of an 85k device. No per-module breakdown was made. The 1600-bit Keccak state with byte access is a possible cause of this area, but this is not measured. For the masked engine of v12 see `results/yosys_m2_summary.txt`.

## 6. What is NOT done

- **Maximum frequency: not measured.** The nextpnr-ecp5 place-and-route (seed 1, 50 MHz target) was not finished when the archive was made. This report therefore contains no fmax and no signing time in milliseconds.
- **Other n=512 keys:** `w512_2` (empty message) and `w512_3` (300-byte message) are generated and checked by the model (valid), but their RTL simulation was not finished. They are run with `sim/batch512.sh`, about 25 min each on one core. (Later simulated, see `results/sim_n512_w512_*_v11.log` and `_v12.log`.)
- **Retry at n=512:** not tested in RTL (tested only at n=16).
- **n=1024:** not supported (`tr_ld_addr` is 12 bits wide, the n=1024 tree needs 13).
- **Per-module area measurements** and area optimizations: not done.

## 7. Reproduce

```
cd sim && python3 ../model/mkvec.py 512 1 100 1 $PWD/v512     # vectors (model + key files)
./run_sign.sh 9 $PWD/v512 100 > log.txt                        # RTL simulation (~25 min)
python3 verify_ref.py v512 log.txt                             # PQClean verification
cd ../syn && ./run_yosys.sh falcon_sign top                    # synthesis
nextpnr-ecp5 --85k --package CABGA381 --speed 6 --json top.json --freq 50 --seed 1 --out-of-context
```
