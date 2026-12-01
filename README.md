# CCP v10 — Complex-Cursor Paradigm: fixed-point Falcon signing datapath

RTL, bit-accurate Python models, simulation vectors and synthesis scripts accompanying the
paper **"The Complex-Cursor Paradigm in Lattice-Based Signatures"** (anonymous submission to
IACR TCHES, version 10).

The repository contains a complete **Falcon-512 signer in Verilog**, simulated end to end, built
around a fixed-point complex butterfly, a stack-free tree cursor, a fixed-point SamplerZ and
one shared SHAKE-256 engine. It is written **for area, not for throughput**.

> **Read this first — what this is and is not.**
> This is a research prototype validated by simulation and open-source logic synthesis
> (Icarus Verilog, Yosys). It has **no measured maximum frequency** for the full signer, no
> power figure, no side-channel evaluation, no Xilinx/Vivado implementation, and **must not be
> used to protect real keys**. See [Limitations](#limitations).

## Headline results (n = 512)

| Item | Result |
|---|---|
| End-to-end RTL signature, real key, 100-byte message | 666/666 bytes identical to the model, accepted by the PQClean `falcon-padded-512` verifier; same signature with one flipped bit rejected |
| Cycles per signature (1 attempt) | 277 827, of which 92 % in ffSampling |
| FFT or inverse FFT core (native, n/2 points) | 1130 cycles, one butterfly per cycle |
| Logic synthesis, whole signer, 7-series (Yosys) | 28 710 LUT, 11 886 FF, 114 DSP48E1, 42 RAMB18E1 + 20 RAMB36E1 |
| Logic synthesis, whole signer, ECP5 (Yosys) | 57 525 LUT4, 19 911 FF, 115 MULT18X18D, 90 DP16KD |
| Place-and-route, ECP5-85F (nextpnr) | placed (81 % of TRELLIS_COMB), **routing not finished**; only a post-placement estimate of 21.5 MHz, which fails the 50 MHz target |
| Model signatures checked by PQClean | 100/100 (n = 512, 5 keys), 20/20 (n = 1024, 2 keys) |

All figures are post-synthesis or simulation results, not vendor post-implementation results.

## Repository layout

| Folder | Content |
|---|---|
| `rtl/` | Verilog sources. Signing top: `falcon_sign.v`. Blocks: `fft_core.v` (FFT/iFFT, banked RAM, twiddle ROM), `ffsampling.v`, `ffs_cursor.v` (stack-free FSM cursor), `samplerz.v` (CDT + polynomial Bernoulli test, **with the `rej` correction** of the acceptance test), `fxp_butterfly_k.v` (3-multiplication pipelined butterfly), `fxp_butterfly_ki.v` (bidirectional forward/inverse butterfly, `LSH = 58` combination mode), `sha3_unit.v` + `keccak_round.v` (one shared SHAKE-256), `sig_post2.v` (rounding, norm test, compression). `fxp_butterfly.v` (reference, 3 ranks) and `fxp_butterfly_p.v` (4-multiplication pipelined) are **ablation variants only** and are not used by the signer. |
| `model/` | `ccp_sign_model.py` (integer SamplerZ, FFT, ffSampling, key generation, hash-to-point, compression, verifier), `hw_model.py` (bit-exact model of the full signer RTL), `mkvec.py` (writes simulation vectors), `gen_key512.py`, `keys/*.pkl` (model keys, see below). |
| `sim/` | `tb_sign.v` + `run_sign.sh` (end-to-end signing, Icarus Verilog), `verify_ref.py` (PQClean verification of one signature), `pq_many.py` (many signatures checked by PQClean), `batch512.sh`, `sha3/` (SHAKE-256 unit vs `hashlib`), `ffs/` (ffSampling regression: `gen_ffs.py`, `tb_ffsampling.v`, `data/`), `vectors/` (`v16`, `v64`, `v512`, `w512_2`, `w512_3`, `t16_*`). |
| `syn/` | `run_yosys.sh` (Xilinx 7-series and ECP5 flows), twiddle ROM `gmc.hex`. |
| `results/` | `RESULTATS.md` (full status report, **in French**), n = 512 simulation log, PQClean outputs, gzipped Yosys logs, partial nextpnr log. |

Model keys in `model/keys/`: n = 16 (×2), n = 64 (×1), n = 512 (×5), n = 1024 (×2).
They come from the key generator of `ccp_sign_model.py` (rounded float64 Gaussian, bignum
NTRUSolve): they satisfy `fG − gF = q` and the usual norm conditions, but **they are not
reference Falcon keys**.

## Requirements

- Icarus Verilog 12
- Yosys 0.33 (and nextpnr-ecp5 for place-and-route; 0.11.1 was used for the FFT core, 0.6 for the sampler and the signer)
- Python 3 with `numpy` and `pqcrypto==0.3.4` (`pip install -r requirements.txt`)

## Reproducing the results

**1. Generate vectors and simulate the signer, n = 512** (about 25 min on one core):

```sh
python3 model/mkvec.py 512 1 100 1 $PWD/sim/vectors/v512
cd sim && ./run_sign.sh 9 vectors/v512 100 > ../results/sim_n512_key1.log
python3 verify_ref.py vectors/v512 ../results/sim_n512_key1.log   # PQClean verification of the RTL output
```

`mkvec.py` arguments: `n key_seed message_length sig_seed outdir`.
`run_sign.sh` arguments: `LOGN vecdir message_length`.

**2. Smaller cases** (fast): the n = 16 and n = 64 vectors are already in `sim/vectors/`
(`v16`, `v64`, `t16_*`, including a two-attempt retry case):

```sh
cd sim && ./run_sign.sh 4 vectors/v16 <message_length>
```

**3. SHAKE-256 unit against `hashlib`:**

```sh
cd sim/sha3 && python3 check_sha3.py
```

**4. Model signatures against PQClean** (n = 512 and n = 1024, see `sim/pq_many.py`).

**5. Logic synthesis and place-and-route:**

```sh
cd syn && ./run_yosys.sh falcon_sign top        # writes top_x7.log, top_ecp5.log, top.json
nextpnr-ecp5 --85k --package CABGA381 --speed 6 --json top.json --freq 50 --seed 1 --out-of-context
```

## Where each paper section lives

| Paper section | Files |
|---|---|
| 5.3, 5.7.3, 5.8 — butterfly and FFT core | `rtl/fxp_butterfly*.v`, `rtl/fft_core.v`, `syn/gmc.hex` |
| 5.4, 5.7 — tree cursor | `rtl/ffs_cursor.v` |
| 5.5, 5.9.6, 5.9.7 — SamplerZ and its correction | `rtl/samplerz.v` (flag `rej`), `model/ccp_sign_model.py` |
| 5.6, 5.9.8 — ffSampling module | `rtl/ffsampling.v`, `sim/ffs/` |
| 5.10 — signing flow on real keys (model) | `model/ccp_sign_model.py`, `model/hw_model.py` |
| 5.11 — complete signer | `rtl/falcon_sign.v`, `rtl/sha3_unit.v`, `rtl/keccak_round.v`, `rtl/sig_post2.v`, `sim/tb_sign.v` |

## Limitations

What is **not** done or **not included**, as stated in the paper:

- **No signer frequency.** The nextpnr run on the ECP5-85F placed the design but did not finish routing (about 38 % of connections routed); see `results/top_pnr_partial.log`. The 21.5 MHz figure is an unrouted post-placement estimate, not a result.
- **One real key in RTL.** Only one real n = 512 key (one message) was simulated end to end in RTL. `w512_2` (empty message) and `w512_3` (300-byte message) have model vectors, but their RTL simulation was not finished (`sim/batch512.sh`). The retry path was simulated in RTL for n = 16 only.
- **n = 1024 is not supported by the RTL** as written: the tree-load address (`tr_ld_addr`) has 12 bits, whereas the tree needs 13 (6144 words). n = 1024 results are model results only.
- **Sampler testbench not included.** `tb_samplerz.v` and its 3072 golden vectors, quoted in Section 5.9.6, are not in this repository.
- **Other scripts cited by the paper and not included:** the Rényi analysis scripts of Section 5.9.7, `gsa.py` (security estimate, Section 3) and `ref_fft_check.py` (FFT check, Section 2.3).
- **Not in the design:** key generation, the random seed (supplied by the host), key loading from non-volatile memory, host interface, power measurement, side-channel protection.
- **PRNG:** SHAKE-256 in counter mode, **not** the ChaCha20 of the Falcon reference code. Signatures are valid, but their distribution is not that of the reference implementation. No security claim is made on this generator.
- **Cryptographic status:** no side-channel evaluation, no masking, no constant-time claim beyond the fixed iteration latency described in the paper. The Rényi analysis covers the sampler on its own, with exact centres and σ′ (see Section 5.9.7 for its limits).
- **Not included for size:** the bundled `pqcrypto` copy (use `pip install pqcrypto==0.3.4`) and `syn/top.json` (regenerated by `run_yosys.sh`).

## Security note on the model keys

`model/keys/*.pkl` and `sim/vectors/*/ref.pkl` are **Python pickles**. Loading a pickle can execute
arbitrary code: only load these files from this repository.

## Citation

The repository accompanies an anonymous submission; citation details will be added after
review.

## License

No license file is currently included.
