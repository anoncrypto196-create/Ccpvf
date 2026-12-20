# hw_model.py -- bit-exact model of the complete signer RTL (falcon_sign.v) built on ccp_sign_model.py.
# Differences with ccp_sign_model.Signer2 (all mirrored in the RTL):
#   * l10 stored in Q6.58 (LFRAC = 58), combination butterfly rounds with shift 58
#   * randomness: nonce = SHAKE256(seed||0x01||attempt_le32)[:40]; sampler words from counter-mode SHAKE256(seed||0x02||blk_le32),
#     7 words (18 bytes each, big-endian, low 137 bits) per block; after each ffSampling the stream restarts at block pctr+W//7+1
#   * compression rejects |s2| > 2047
import hashlib, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ccp_sign_model as M
M.LFRAC = 58

class HwRnd:
    def __init__(self, seed, pctr): self.seed = seed; self.p0 = pctr; self.words = 0; self.cache = {}
    def word(self):
        blk, w = divmod(self.words, 7); self.words += 1
        if blk not in self.cache:
            self.cache[blk] = hashlib.shake_256(self.seed + b'\x02' + (self.p0 + blk).to_bytes(4, 'little')).digest(126)
        return int.from_bytes(self.cache[blk][18*w:18*w+18], 'big') & ((1 << 137) - 1)

def compress(s, nbytes):
    if any(abs(v) > 2047 for v in s): return None
    return M.compress(s, nbytes)

def ncomp(n): return M.sig_nbytes(n) - 41

class HwSigner(M.Signer2):
    def sign(self, msg, seed, maxtry=8):
        n = self.n; ovf = M.Ovf(); st = dict(iters=0, samples=0, tries=0); pctr = 0; hist = []
        for a in range(maxtry):
            st['tries'] += 1
            nonce = hashlib.shake_256(seed + b'\x01' + a.to_bytes(4, 'little')).digest(40)
            rnd = HwRnd(seed, pctr); f0 = M.FAILS[0]
            c, s1, s2, z0, z1 = self.sign_once(msg, nonce, rnd, ovf, st)
            failed = M.FAILS[0] > f0      # constant-iteration sampler: a call without accepted candidate discards the attempt (RTL: ffs_fail)
            pctr += rnd.words // 7 + 1
            norm = sum(x*x for x in s1) + sum(x*x for x in s2)
            comp = compress(s2, ncomp(n))
            ok = norm <= M.beta2(n) and comp is not None and not failed
            hist.append(dict(attempt=a, norm=norm, ok=ok, words=rnd.words, z0=z0, z1=z1, s1=s1, s2=s2))
            if ok:
                self.last = dict(hist=hist, ovf=ovf.flag, attempts=a+1, c=c, s1=s1, s2=s2, nonce=nonce)
                return bytes([0x30 + n.bit_length() - 1]) + nonce + comp
        self.last = dict(hist=hist, ovf=ovf.flag, attempts=maxtry); return None

def W128(z): return format(((z[0] & M.M64) << 64) | (z[1] & M.M64), '032x')

def write_vectors(sk, S, msg, seed, outdir, tag='k'):
    """key image + expected signature for tb_sign.v"""
    n = sk['n']; lg = n.bit_length() - 1; h = n // 2
    os.makedirs(outdir, exist_ok=True)
    TN = (n//2)*lg + n; tm = [0]*TN
    def place(t, d, p):
        if isinstance(t, dict):
            base = d*(n//2) + (p << (lg-1-d))
            for u, (re, im) in enumerate(t['l10']): tm[base+u] = ((re & M.M64) << 64) | (im & M.M64)
            place(t['left'], d+1, 2*p); place(t['right'], d+1, 2*p+1)
        else: tm[(n//2)*lg + p] = t & M.M64
    place(S.tree_x, 0, 0)
    wr = lambda name, L: open(f'{outdir}/{name}.hex', 'w').write('\n'.join(L) + '\n')
    wr('tree', [format(x, '032x') for x in tm])
    for nm, arr in (('tau0', S.tau0), ('wt0', S.wt0), ('tau1', S.tau1), ('wt1', S.wt1), ('wf', S.wf), ('wF', S.wF), ('wg', S.wg), ('wG', S.wG)):
        wr(nm, [W128(z) for z in arr])
    GM = M.GMx(n); rom = []
    for s in range(lg-1):
        for g in range(1 << s):
            re, im = GM[(1 << (s+1)) + g]; rom.append(format(((re & M.M64) << 64) | (im & M.M64), '032x'))
    wr('gmc', rom)
    sig = S.sign(msg, seed)
    wr('msg', ['%02x' % b for b in msg]) if msg else open(f'{outdir}/msg.hex', 'w').write('')
    open(f'{outdir}/seed.hex', 'w').write(int.from_bytes(seed, 'little').to_bytes(32, 'big').hex() + '\n')
    if sig is not None: wr('sig', ['%02x' % b for b in sig])
    open(f'{outdir}/info.txt', 'w').write(f"n={n} msglen={len(msg)} siglen={M.sig_nbytes(n)} attempts={S.last['attempts']} ovf={int(S.last['ovf'])} ok={int(sig is not None)} beta2={M.beta2(n)} ncomp={ncomp(n)}\n")
    return sig
