# Analyse de Renyi exacte du samplerZ en virgule fixe (modele entier), variantes "publiee" (decalage ssature a 63) et "corrigee" (rejet si decalage>=64)
import sys, random, math
import os
sys.path.insert(0, os.environ.get('CCP_MODEL', os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'model')))
import ccp_sign_model as M
from mpmath import mp, mpf, exp, log
mp.prec = 300
T = M.T_CDT; M64 = M.M64
def sx(v, b):
    v &= (1 << b)-1; return v-(1 << b) if v >> (b-1) else v
def thr(z0, zz, r_frac, isig, corrected):
    isig2 = (isig*isig) >> 64
    ccs = min((isig*M.SIGMIN62) >> 62, M64)
    d = sx((zz << 42) - r_frac, 64)
    d2 = ((d*d) >> 42) & M64
    x1 = ((d2*isig2) >> 51) & M64
    x2 = ((z0*z0*M.C0) >> 8) & M64
    x = x1-x2 if x1 > x2 else 0
    sq = ((x*M.INVLN2) >> 118) & 0xFF
    rr0 = x - (((sq*M.LN2)) & ((1 << 65)-1))
    rr = (rr0+M.LN2) & M64 if rr0 < 0 else ((rr0-M.LN2) & M64 if rr0 >= M.LN2 else rr0 & M64)
    adj = sq-1 if rr0 < 0 else (sq+1 if rr0 >= M.LN2 else sq)
    if adj > 63:
        if corrected: return 0
        se = 63
    else: se = adj & 63
    r62 = (rr & ((1 << 56)-1)) << 6
    y = M.COEF[0]
    for k in range(1, 13): y = sx(M.COEF[k] + ((r62*y) >> 62), 64)
    yc = 0 if y < 0 else min(y, 1 << 62)
    acc = min((ccs*yc) >> 62, M64)
    return acc >> se
def law(r_frac, isig, corrected):
    """loi exacte P(zz) de la sortie (decalage entier s_int=0), rationnels via mpf 300 bits"""
    Tx = [1 << 72] + list(T) + [0]          # T_{-1}=2^72, T_18=0 : poids de z0 = T_{z0-1}-T_{z0}
    w = [Tx[i]-Tx[i+1] for i in range(19)]
    assert sum(w) == 1 << 72
    A = {}
    for z0 in range(19):
        for b in (0, 1):
            zz = z0+1 if b else -z0
            t = thr(z0, zz, r_frac, isig, corrected)
            A[zz] = A.get(zz, 0) + mpf(w[z0]*t)      # poids relatif (facteurs 1/2, 2^-72, 2^-64 communs)
    S = sum(A.values())
    return {z: A[z]/S for z in A}, S/mpf(2)**(72+64+1)   # P, proba d'acceptation par iteration
def ideal(r_frac, isig):
    r = mpf(r_frac)/mpf(2)**42
    sg = mpf(2)**64/mpf(isig)
    zs = range(-60, 62)
    q = {z: exp(-(z-r)**2/(2*sg*sg)) for z in zs}
    s = sum(q.values()); return {z: v/s for z, v in q.items()}
def renyi(P, Q, orders):
    eps = max(P[z]/Q[z]-1 for z in P)
    sa = {}
    for a in orders:
        sa[a] = sum(P[z]**a/Q[z]**(a-1) for z in P)     # S_a = sum P^a/Q^(a-1) ; R_a = S_a^(1/(a-1))
    return eps, sa
ORDERS = [2,3,4,5,6,8,12,16,24,32,48,64,96,128,192,256,512]
def centres(seed=7):
    rg = random.Random(seed)
    return [0, 1 << 41, (1 << 42)-1, 1 << 40, 3 << 40] + [rg.randrange(1 << 42) for _ in range(11)]
def isig_of(sg): return int(round(2**64/sg))
def loss(logsum_per_call, N, lam):
    """logsum_per_call[a] = log2 S_a (somme sur les appels par signature, deja multiplie par q_s -> N) ; retourne min_a l_a, a"""
    best = None
    for a, l2 in logsum_per_call.items():
        la = lam/a + (mpf(N)*l2)/a if not isinstance(N, mpf) else lam/a + N*l2/a
        if best is None or la < best[0]: best = (la, a)
    return best
def sigma_analysis(sg, corrected, cs=None):
    isig = isig_of(sg); Q = None
    worst_eps = None; worst_l2 = {a: mpf(-1e9) for a in ORDERS}; pacc = []
    for rf in (cs or centres()):
        P, pa = law(rf, isig, corrected); Q = ideal(rf, isig)
        pacc.append(pa)
        eps, sa = renyi(P, Q, ORDERS)
        worst_eps = eps if worst_eps is None or eps > worst_eps else worst_eps
        for a in ORDERS:
            l2 = log(sa[a], 2)
            if l2 > worst_l2[a]: worst_l2[a] = l2
    return worst_eps, worst_l2, pacc
if __name__ == '__main__':
    # controle: la fonction thr doit reproduire la decision d'acceptation du modele (ancien et corrige)
    import importlib.util
    def load(p, n):
        sys.path.insert(0, p); s = importlib.util.spec_from_file_location(n, p+'/ccp_sign_model.py'); m = importlib.util.module_from_spec(s); s.loader.exec_module(m); sys.path.pop(0); return m
    # modele avec test a saturation (ancienne version) : repertoire contenant ccp_sign_model.py, a fournir via CCP_MODEL_OLD
    if 'CCP_MODEL_OLD' not in os.environ:
        sys.exit('controle: definir CCP_MODEL_OLD (repertoire du modele a test saturant)')
    OLD = load(os.environ['CCP_MODEL_OLD'], 'old')
    class Sc:
        def __init__(s, w): s.w = [w]; s.n = 0
        def word(s):
            if s.n >= len(s.w): raise StopIteration
            s.n += 1; return s.w[0]
    rg = random.Random(1); bad = 0; tot = 0
    for _ in range(20000):
        sg = rg.uniform(1.2778, 1.8205); isig = isig_of(sg); rf = rg.choice([0, (1 << 42)-1, 1 << 41, rg.randrange(1 << 42)])
        # biais vers les queues: u72 petit
        u72 = rg.choice([0, 1, rg.randrange(300), rg.getrandbits(72)]); b = rg.getrandbits(1); u64 = rg.choice([0, rg.getrandbits(64)])
        w = (u72 << 65) | (b << 64) | u64
        z0 = sum(1 for t in T if u72 < t); zz = z0+1 if b else -z0
        for mod, corr in ((M, True), (OLD, False)):
            try: out = mod.samplerz(rf, isig, Sc(w)); acc = True
            except StopIteration: acc = False
            exp_acc = u64 < thr(z0, zz, rf, isig, corr)
            tot += 1; bad += (acc != exp_acc)
    print('controle thr() vs modele (ancien et corrige):', bad, 'desaccords /', tot)
