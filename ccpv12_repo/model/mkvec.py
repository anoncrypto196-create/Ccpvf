import sys, random, pickle, os, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import hw_model as H, ccp_sign_model as M
if os.environ.get('CCP_NIT'): M.NIT = int(os.environ['CCP_NIT'])   # constant-iteration sampler (samplerz_ct.v) with this many iterations per sample
n = int(sys.argv[1]); kseed = int(sys.argv[2]); mlen = int(sys.argv[3]); sseed = int(sys.argv[4]); out = sys.argv[5]
pk = os.path.join(HERE, 'keys', f'key{n}_{kseed}.pkl')
if os.path.exists(pk): sk = pickle.load(open(pk, 'rb'))
else: sk = M.keygen(n, random.Random(kseed)); pickle.dump(sk, open(pk, 'wb'))
t = time.time(); S = H.HwSigner(sk)
r = random.Random(sseed); msg = bytes(r.getrandbits(8) for _ in range(mlen)); seed = bytes(r.getrandbits(8) for _ in range(32))
sig = H.write_vectors(sk, S, msg, seed, out)
ok = sig is not None and M.verify(sk['h'], msg, sig, n)
pickle.dump(dict(h=sk['h'], msg=msg, sig=sig, n=n), open(out + '/ref.pkl', 'wb'))
print(f'n={n} attempts={S.last["attempts"]} model_verify={ok} ovf={S.last["ovf"]} maxl={S.stats["maxl"]:.2f} time={time.time()-t:.1f}s')
