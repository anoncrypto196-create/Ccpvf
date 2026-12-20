# gen_ffs.py -- synthetic tree + target + random words + expected output for tb_ffsampling.v
# usage: python3 gen_ffs.py LOGN seed eps outprefix [tail_period]   (tail_period>0: every tail_period-th random word is a tail candidate u72=0, u64=0)
import sys, os, math, random, importlib.util
import numpy as np
spec = importlib.util.spec_from_file_location("m", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "model", "ccp_sign_model.py")); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
LOGN = int(sys.argv[1]); seed = int(sys.argv[2]); eps = float(sys.argv[3]); pre = sys.argv[4]
n = 1 << LOGN; h = n // 2
rng = np.random.default_rng(seed)
# synthetic Gram: one random 2x2 complex matrix I+eps*N_j per FFT point
def cg(): return (rng.standard_normal() + 1j*rng.standard_normal())/math.sqrt(2)
a=[];b=[];c=[];d=[]
for j in range(h):
    N = [[cg(), cg()], [cg(), cg()]]
    a.append(1+eps*N[0][0]); b.append(eps*N[0][1]); c.append(eps*N[1][0]); d.append(1+eps*N[1][1])
g00 = [x*x.conjugate()+y*y.conjugate() for x, y in zip(a, b)]
g01 = [x*z.conjugate()+y*w.conjugate() for x, z, y, w in zip(a, c, b, d)]
g11 = [z*z.conjugate()+w*w.conjugate() for z, w in zip(c, d)]
T = m.ffldl(g00, g01, g11, n)
leaves = []
def collect(t):
    if isinstance(t, dict): collect(t['left']); collect(t['right'])
    else: leaves.append(t)
collect(T)
cst = 1.78*math.sqrt(min(leaves))          # largest sigma' = c/sqrt(min t) = 1.78
def norm(t):
    if isinstance(t, dict): return dict(l10=t['l10'], left=norm(t['left']), right=norm(t['right']))
    return cst/math.sqrt(t)
Tn = norm(T)
st = dict(maxl=0.0, ovf=0, smin=9, smax=0)
Tq = m.quantise_tree(Tn, st)
# target: random Q22.42, magnitude ~ a few units
rr = random.Random(seed*7+1)
def rnd_t(): return (int(round(rr.uniform(-20, 20)*2**42)), int(round(rr.uniform(-20, 20)*2**42)))
t0 = [rnd_t() for _ in range(h)]; t1 = [rnd_t() for _ in range(h)]
# tree memory image (tree layout of ffs_cursor): node (d,p) at d*N/2 + (p << (LOGN-1-d)), leaf p at (N/2)*LOGN + p
TN = (n//2)*LOGN + n
tm = [0]*TN
def place(t, d, p):
    if isinstance(t, dict):
        base = d*(n//2) + (p << (LOGN-1-d))
        for u, (re, im) in enumerate(t['l10']): tm[base+u] = ((re & m.M64) << 64) | (im & m.M64)
        place(t['left'], d+1, 2*p); place(t['right'], d+1, 2*p+1)
    else:
        tm[(n//2)*LOGN + p] = t & m.M64
place(Tq, 0, 0)
# random words (137 bits) from SHAKE-256
TP = int(sys.argv[5]) if len(sys.argv) > 5 else 0
class RndT(m.Rnd):
    def word(self):
        w = super().word()
        if TP and (self.words % TP) == 1:                 # directed tail candidate: CDT word 0 (z0 = 18), Bernoulli word 0, random sign
            w = (w & (1 << 64)) | 0
        return w
R = RndT(b"ffs-%d-%d" % (LOGN, seed))
class Cnt: pass
# model run: record the words consumed
ovf = m.Ovf(); stt = dict(iters=0, samples=0)
z0, z1 = m.ffs_fx(t0, t1, Tq, n, R, ovf, stt)
nw = R.words
# z0,z1 at top level are lists of h complex points (Q22.42), as written by merge
words = [m.Rnd(b"ffs-%d-%d" % (LOGN, seed)).word() for _ in range(1)]  # placeholder
R2 = RndT(b"ffs-%d-%d" % (LOGN, seed)); ws = [R2.word() for _ in range(nw + 8)]
def hx(v, w): return format(v & ((1 << (4*w)) - 1) if False else v, '0%dx' % w)
open(pre+"_tree.hex", "w").write("\n".join(format(x, '032x') for x in tm)+"\n")
open(pre+"_t0.hex", "w").write("\n".join(format(((a & m.M64) << 64) | (b_ & m.M64), '032x') for a, b_ in t0)+"\n")
open(pre+"_t1.hex", "w").write("\n".join(format(((a & m.M64) << 64) | (b_ & m.M64), '032x') for a, b_ in t1)+"\n")
open(pre+"_rnd.hex", "w").write("\n".join(format(w, '035x') for w in ws)+"\n")
exp = [((a & m.M64) << 64) | (b_ & m.M64) for a, b_ in z0] + [((a & m.M64) << 64) | (b_ & m.M64) for a, b_ in z1]
open(pre+"_exp.hex", "w").write("\n".join(format(x, '032x') for x in exp)+"\n")
# twiddle ROM gmc.hex for this LOGN: entry 2^s-1+g = GM[2^(s+1)+g], s=0..LOGN-2
GM = m.GMx(n); rom = []
for s in range(LOGN-1):
    for g in range(1 << s):
        re, im = GM[(1 << (s+1)) + g]; rom.append(((re & m.M64) << 64) | (im & m.M64))
open("gmc_%d.hex" % LOGN, "w").write("\n".join(format(x, '032x') for x in rom)+"\n")
open(pre+"_info.txt", "w").write("LOGN=%d seed=%d eps=%g words=%d samples=%d iters=%d ovf=%d smin=%.4f smax=%.4f maxl=%.4f\n" % (LOGN, seed, eps, nw, stt['samples'], stt['iters'], int(ovf.flag), st['smin'], st['smax'], st['maxl']))
print(open(pre+"_info.txt").read().strip())
