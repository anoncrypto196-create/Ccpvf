# vivado/ — Vivado 2025.2 (xsim and implementation) of the CCP design

Complement to the paper *The Complex-Cursor Paradigm in Lattice-Based Signatures* (`paper/CCP_TCHES.pdf`).
Everything here was produced on Windows with Vivado/xsim 2025.2, device `xczu7ev-ffvc1156-2-e` (the XCZU7EV of the ZCU104),
out-of-context mode. The sources in `../RTL` are **not modified**; `rtl/` holds the four files that differ.

## What was run, and what it shows

| Item | Result | Evidence |
|---|---|---|
| `mul65_groups` (65×65 multiplier), xsim | 1007/1007 products correct (7 directed + 1000 random) | `tb/tb_mul65.v` |
| Bidirectional butterfly `fxp_butterfly_ki`, xsim, 3 modes × 200 vectors | 600/600 bit-exact vs. Python integer model | `tests/butterfly/` |
| `ffsampling`, n = 16, xsim | 16/16 words identical (data are in format `LSH=62`, run with `-generic_top LSH=62`) | `tests/ffs/` |
| Complete signer (masked engine), n = 512, Vivado place-and-route, 5 ns | WNS +0.272 ns, WHS +0.030 ns; 31 390 LUT, 19 942 FF, 121 DSP48E2, 24 RAMB36 + 2 RAMB18 + 4 URAM | `reports/sign_5.00ns/` |
| Complete signer, n = 16, 41-byte message, loop sampler, xsim | `RESULT bytes_bad=0 of 73`, PASS, 6125 cycles (6123 with Icarus/Verilator, 2-cycle difference not analysed) | `logs/xsim_n16_PASS.log` |
| Complete signer, restructured RTL (`vivado/rtl/` over `RTL/`), **Verilator 5.020**, n = 16 / 64 / 512 (3 real keys), loop sampler, masked engine | 5/5 vectors: 0 bad bytes, same cycles as the unmodified RTL (6123, 29 588, 278 628, 274 360, 278 122), PQClean accepts the three n = 512 signatures and rejects a modified copy | `logs/verilator/`, `scripts/run_verilator_restructured.sh` |
| `fft_core` (FFT+iFFT, native n = 512), Vivado synthesis + place-and-route | 10 ns: WNS +6.384 ns, 3023 LUT, 2489 FF, 52 DSP48E2, 6 RAMB36. **3.6 ns (277.8 MHz): WNS +0.848 ns, WHS +0.039 ns, 3021 LUT**, same FF/DSP/BRAM | `reports/fft_10.00ns/`, `reports/fft_3.60ns/`, `logs/vivado_fft_build.log` (10 ns), `logs/vivado_fft_3.60ns.log` (3.6 ns) |

### Caveats — please read

1. **Which RTL was simulated vs. synthesised.** The xsim n = 16 signer run (6125 cycles, PASS) compiled the *unmodified*
   `fft_core.v`, `fxp_butterfly_k.v`, `fxp_butterfly_ki.v` plus the `sig_post2.v` of `rtl/`. The Vivado implementations used the restructured
   files in `rtl/` (see `rtl/diffs/`). To close that gap, the complete signer was simulated end to end **with the four restructured files,
   in Verilator 5.020** (not xsim): n = 16, n = 64 and the three real n = 512 keys give signatures identical to the model and to the run with the
   unmodified files, with identical cycle counts (6123 / 29 588 / 278 628 / 274 360 / 278 122), accepted by PQClean (`logs/verilator/`, summary in
   `logs/verilator/SUMMARY.txt`, command `scripts/run_verilator_restructured.sh`). Still not done: an xsim run of the restructured files, the
   constant-iteration sampler (CT = 1) with them, and any post-synthesis / post-route netlist simulation.
2. **Signer implementation.** The reported run (`reports/sign_5.00ns/`) used `mem/gmc.hex`; its log is `logs/vivado_sign_5.00ns.log`. It contains two `Synth 8-3876` lines (`gmc.hex` read successfully, in `fft_core.v` and in `ffsampling.v`) and no `Synth 8-4445` message (the string only appears in the `set_msg_config` command that turns that message into an error). A first run without `gmc.hex` was discarded and its reports are not included. Timing is met at 5 ns; the critical path is a SHAKE-FSM fan-out to a sampler clock enable; 1/(T-WNS)=211.5 MHz is an extrapolation only; I/O unconstrained. It used the restructured RTL (simulated end to end with Verilator, see caveat 1).
3. **The FFT frequency is a lower bound.** Timing is met at 3.6 ns (277.8 MHz); the critical path is then in the arithmetic (operand register to a DSP input of `mul65_groups`, 6 levels, 5 CARRY8). `1/(T-WNS) = 363 MHz` is only an extrapolation. Tighter periods (3.0, 2.5) were not run. I/O timing is unconstrained (out-of-context).
4. DSP count: 52 = 3×16 in the three `mul65_groups` + 4 in the butterfly wrapper (`G_KI.bf`); Yosys (7-series) reported 48. BRAM: 6 RAMB36 (Yosys: 4).
5. No post-synthesis/post-route netlist simulation, no power analysis, no n = 512 xsim run.

## Changes in `rtl/` (diffs in `rtl/diffs/`)

* `sig_post2.v` — `assign ob_cnt = cnt;` moved after the declaration of `cnt` (Icarus accepts the forward use; xvlog fails with VRFC 10-3380, Vivado synthesis only warns, Synth 8-6901).
* `fxp_butterfly_k.v`, `fxp_butterfly_ki.v` — the sticky overflow flag `ovf` was assigned from two `always` blocks; merged into the single block that already resets/clears it, keeping "set has priority over clear".
* `fft_core.v` — the data-path registers `dl_a/dl_b/wx/wy` (no reset needed) moved to their own clocked block, so the reset branch of the control FSM no longer shares an `always` with them.

## Missing vector files in `sim/vectors/` (add them)

Each vector folder of the main repository (`v16`, `v64`, `v512`, `w512_2`, `w512_3`) lacks `wf.hex` and `wG.hex` (they differ from `wF.hex` / `wg.hex` only by case and were lost on a case-insensitive file system); `tb_sign.v` reads them, and without them the simulation fails (`$readmem file not found`, `bytes_bad` almost 666). `vectors_fix/<vector>/` contains them, regenerated with `model/mkvec.py` (`n key_seed msg_len sig_seed`: v16 `16 1 41 1`, v64 `64 1 41 1`, v512 `512 1 100 1`, w512_2 `512 2 0 7`, w512_3 `512 3 300 8`); every other file of these folders is reproduced byte for byte. Copy `vectors_fix/<vector>/*` into `sim/vectors/<vector>/` on a case-sensitive file system (Linux, macOS case-sensitive volume, WSL) — not on a default Windows checkout, where they would overwrite `wF.hex` / `wg.hex`.

## Windows pitfalls found (and handled here)


* `sim/vectors/*/wf.hex` vs `wF.hex` and `wg.hex` vs `wG.hex` collide on case-insensitive file systems. `tb/tb_sign.v` reads `wf_min/wF_maj/wg_min/wG_maj`; `scripts/prepare_vectors.py` converts a vector directory.
* `xvlog *.v` does not expand wildcards (loop over files); `xelab` needs `--timescale 1ns/1ps` because only the testbench carries a `timescale`.
* `sim/ffs/tb_ffsampling.v` of the main repository references `dut.sam.st` (no longer exists) — removed in `tests/ffs/tb_ffsampling.v` (only a statistic). Its data are in the old `LSH=62` format whereas the testbench default is 58.
* `xsim` needs `gmc.hex` (the twiddle ROM image) in the simulation directory; Vivado synthesis needs it too (see caveat 2).

## Reproduce (Windows, `cmd`)

```bat
cd vivado
rem unit tests (BASE_RTL = path of ../RTL)
scripts\run_unit_tests.bat C:\Ccpvf\RTL
rem (Linux/WSL, Verilator 5) restructured RTL end to end, from the repository root: vivado/scripts/run_verilator_restructured.sh 9 sim/vectors/v512 100
rem signer, n = 16
scripts\sim_xsim.bat C:\Ccpvf\RTL vectors\v16 4 32 949221 41
rem FFT core (reports go to reports\fft_<period>ns)
vivado -mode batch -source scripts/impl_fft.tcl -tclargs 3.6
vivado -mode batch -source scripts/impl_fft.tcl -tclargs 3.0
rem complete signer (after checking mem\gmc.hex is picked up)
vivado -mode batch -source scripts/impl_signature.tcl -tclargs C:\Ccpvf\RTL 5.0
```

The scripts `sim_xsim.bat` / `run_unit_tests.bat` were written from the commands that were run interactively; they themselves were not executed as files.
For n = 512: `python3 scripts/prepare_vectors.py ../sim/vectors/v512 C:\vec512`, then `scripts\sim_xsim.bat C:\Ccpvf\RTL C:\vec512 9 625 34034726 100` (values from `sim/vectors/v512/info.txt`; run time not measured).
Do not load `*.pkl` files from untrusted sources (none are included here).

## Merging into the main repository

Recommended: add this directory as `vivado/` in the existing repository (one anonymous link for the paper; the four modified files stay clearly separated from `RTL/`).
Add one line to the root `README.md`: "`vivado/`: Vivado 2025.2 simulation and implementation scripts, results and portability fixes (see `vivado/README.md`)".

## Contents not included

The post-route checkpoints (`reports/*/post_route.dcp`, 4 MB for the FFT core and 23 MB for the signer) are not in the repository; they are regenerated by the Tcl scripts. The journals (`*.jou`) and the `.Xil/` scratch folder were removed. The `RTL/` files that are not in `rtl/` (for example `ffsampling.v`, `samplerz.v`, `sha3_unit_m2.v`, `falcon_sign.v`) come from the main repository; the signer run read them from a local copy (`C:\ccp_all\rtl`).
