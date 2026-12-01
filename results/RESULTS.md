# Complete Falcon-512 signature in RTL — status and results

Date: November 28, 2026. Everything below was measured in this environment (Icarus Verilog, Yosys 0.33, nextpnr-ecp5).

## 1. Archive contents

| Folder | Contents |
|---|---|
| `rtl/` | `falcon_sign.v` (top), `sha3_unit.v` + `keccak_round.v` (shared SHAKE-256), `sig_post2.v`, `fft_core.v` (`ext_*` port added), `ffsampling.v` (ports `t_ld_z`, `z_rd_t`, parameter `LSH`), `fxp_butterfly_ki.v` (`cmb` input, `TC`), `samplerz.v` (fixed), `ffs_cursor.v`, `fxp_butterfly_k.v` |
| `model/` | `ccp_sign_model.py` (original model), `hw_model.py` (bit-exact model of the RTL), `mkvec.py` (vectors), `.pkl` keys |
| `sim/` | `tb_sign.v`, `run_sign.sh`, `verify_ref.py`, `sha3/` (test against hashlib), `ffs/` (ffsampling regression), vectors `v16`, `v64`, `v512`, `w512_2`, `w512_3`, cases `t16_*` |
| `syn/` | `run_yosys.sh`, `gmc.hex`, Yosys results for the top level |
| `results/` | n=512 simulation logs, synthesis, PQClean verification |
| `ref/` | PQClean verifier (`pqcrypto` 0.3.4), used by `verify_ref.py` |

## 2. Implemented flow (per attempt)

nonce → hash-to-point → FFT(c) → targets t0, t1 → ffSampling → x = t − z → s2′, s1′ (two chained butterflies per output) → iFFT → rounding, norm, compression of s2 → if rejected, new attempt with a fresh nonce (8 maximum).
The design contains **two butterflies** (the one in `fft_core`, also used for the point-wise steps, and the one in `ffsampling`) and **a single SHAKE-256 engine** (hash, nonce, PRNG, never used simultaneously).

## 3. Choices that differ from the original model (RTL and `hw_model.py` aligned)

- **ℓ10 in Q6.58** (`LSH=58`) instead of Q2.62. With Q2.62, the model fails as early as n=64 (0 valid signatures out of 5, overflows); with Q6.58, 5 out of 5. An n=16 ffsampling regression with `LSH=62` remains identical to the previous result (6105 cycles).
- Nonce = SHAKE256(seed‖0x01‖attempt_le32)[0:40].
- Sampler PRNG in counter mode: SHAKE256(seed‖0x02‖block_le32), 7 words of 137 bits per block (18 bytes, big-endian). After each ffSampling, the stream resumes at the next block.
- Compression rejects |s2| > 2047.
- The PRNG is not a ChaCha20 as in Falcon: the distribution of the signatures is therefore not that of the reference implementation, but the signatures remain valid.

## 4. Functional verification

| Test | Result |
|---|---|
| `sha3_unit` against `hashlib` (9 cases: messages of 0 to 300 bytes, n up to 512, nonce, 20 PRNG words over 3 blocks) | 0 mismatches |
| n=16 signature, messages of 0, 135 and 300 bytes | identical to the model |
| n=16 signature with 2 attempts (retry) | identical to the model |
| n=64 signature | identical to the model |
| **n=512 signature (key 1, 100-byte message)** | **666/666 bytes identical to the model, 1 attempt, no overflow** |
| PQClean Falcon-padded-512 verifier on the bytes output by the RTL (n=512, key 1) | **accepted**; a copy with one bit flipped is **rejected** |

### Cycles, n=512 (key 1)

Total: **277,827 cycles**.

| Phase | Cycles |
|---|---|
| Nonce | 26 |
| Hash (absorption, hash-to-point) | 1,040 |
| Loading c into the FFT | 257 |
| Forward FFT | 1,132 |
| Targets t0, t1 | 4,096 |
| ffSampling (including PRNG startup) | 256,192 |
| Computing s2′, s1′ | 8,192 |
| Copies and iFFT (s2 and s1) | 2,778 |
| Post-processing (norm, compression) | 4,101 |
| Decision, other | 11 |

The phase counters exist only in simulation; synthesis removes them.

## 5. Synthesis (Yosys, full top level, n=512)

| Target | LUTs | Registers | Multipliers | Memories |
|---|---|---|---|---|
| Xilinx 7-series (`synth_xilinx`) | ≈ 28,700 | ≈ 11,900 | 114 DSP48E1 | 42 RAMB18 + 20 RAMB36 |
| ECP5 (`synth_ecp5`) | 57,525 LUT4 | 19,911 | 115 MULT18X18D | 90 DP16KD |

On ECP5, this represents about 69% of the LUTs of an 85k device. I did not do a per-module breakdown. The 1600-bit Keccak state with byte-wise access is a possible cause of this area, but this has not been measured.

## 6. What is NOT done

- **Maximum frequency: not measured.** The nextpnr-ecp5 place-and-route (seed 1, 50 MHz target) was not finished at the time of archiving. This report therefore contains no fmax and no signing time in milliseconds.
- **Other n=512 keys:** `w512_2` (empty message) and `w512_3` (300-byte message) are generated and verified by the model (valid), but their RTL simulation was not finished. They are launched with `sim/batch512.sh`, about 25 min each on one core.
- **Retry at n=512:** not tested in RTL (only tested at n=16).
- **n=1024:** not supported (`tr_ld_addr` is 12 bits wide, the n=1024 tree requires 13).
- **Per-module area measurements** and area optimizations: not done.

## 7. Reproducing

```
cd sim && python3 ../model/mkvec.py 512 1 100 1 $PWD/v512     # vectors (model + key files)
./run_sign.sh 9 $PWD/v512 100 > log.txt                        # RTL simulation (~25 min)
python3 verify_ref.py v512 log.txt                             # PQClean verification
cd ../syn && ./run_yosys.sh falcon_sign top                    # synthesis
nextpnr-ecp5 --85k --package CABGA381 --speed 6 --json top.json --freq 50 --seed 1 --out-of-context
```
