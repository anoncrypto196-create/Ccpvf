import sys, random, pickle, os, time
HERE = os.path.dirname(os.path.abspath(__file__)); MODEL = os.path.join(HERE, '..', 'model')
sys.path.insert(0, MODEL)
import hw_model as H, ccp_sign_model as M
from pqcrypto.sign import falcon_padded_512 as P5, falcon_padded_1024 as P10
def pack(h):
    bits=''.join(format(x,'014b') for x in h); return int(bits,2).to_bytes(len(bits)//8,'big')
for n,keys,nsig,P,hdr in ((512,[1,2,3,4,5],20,P5,9),(1024,[1,2],10,P10,10)):
    ok=tot=att=0; t=time.time(); neg=0
    for k in keys:
        pk=os.path.join(MODEL,'keys',f'key{n}_{k}.pkl')
        sk=pickle.load(open(pk,'rb')) if os.path.exists(pk) else M.keygen(n,random.Random(k))
        pickle.dump(sk,open(pk,'wb'))
        S=H.HwSigner(sk); pub=bytes([hdr])+pack(sk['h'])
        for i in range(nsig):
            r=random.Random(1000*k+i); msg=bytes(r.getrandbits(8) for _ in range(r.randrange(0,200))); seed=bytes(r.getrandbits(8) for _ in range(32))
            sig=S.sign(msg,seed); tot+=1; att+=S.last['attempts']
            if sig is not None and len(sig)==P.SIGNATURE_SIZE:
                try: v=P.verify(pub,msg,sig)
                except Exception: v=False
                ok+=bool(v)
                b=bytearray(sig); b[len(b)//2]^=1
                try: neg+= (not P.verify(pub,msg,bytes(b)))
                except Exception: neg+=1
    print(f'n={n} keys={len(keys)} signatures={tot} accepted_by_PQClean={ok} tampered_rejected={neg} attempts/sig={att/tot:.2f} sig_len={len(sig)} time={time.time()-t:.0f}s',flush=True)
