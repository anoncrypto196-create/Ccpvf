# Same check as check_sha3_m2.py (hashlib comparison of sha3_unit_m2), but with Verilator 5 (--binary --timing) instead of Icarus Verilog.
import hashlib, subprocess, sys, os, random
q=12289
def h2p(m,n):
    buf=hashlib.shake_256(m).digest(16*n+64); c=[]; p=0
    while len(c)<n:
        t=(buf[p]<<8)|buf[p+1]; p+=2
        if t<5*q: c.append(t%q)
    return c
rng=random.Random(5); bad=0
subprocess.run(['verilator','--binary','--timing','-Wno-fatal','-Wno-lint','-Wno-style','--top-module','tb_sha3','-Mdir','/tmp/vl_sha3m2','-o','tb_sha3_m2','tb_sha3_m2.v','../../RTL/sha3_unit_m2.v','../../RTL/keccak_round_m.v','../../RTL/keccak_lin.v','../../RTL/mask_src.v'],check=True,capture_output=True)
import os
CASES=eval(os.environ.get('CASES','((0,16),(41,16),(135,16),(136,16),(137,512),(271,512),(272,512),(300,64),(1,3))'))
for (L,nc) in CASES:
    m=bytes(rng.getrandbits(8) for _ in range(L)); seed=bytes(rng.getrandbits(8) for _ in range(32))
    open('msg.hex','w').write('\n'.join('%02x'%b for b in m)+'\n')
    try: out=subprocess.run(['/tmp/vl_sha3m2/tb_sha3_m2','+MSG=msg.hex','+LEN=%d'%L,'+NC=%d'%nc,'+SEED=%s'%seed[::-1].hex(),'+SEED0=%s'%bytes(rng.getrandbits(8) for _ in range(32))[::-1].hex()],capture_output=True,text=True,timeout=600).stdout
    except subprocess.TimeoutExpired: print('TIMEOUT len',L,'nc',nc); bad+=1; continue
    coefs={}; nonce=None; rnds={}
    for ln in out.splitlines():
        t=ln.split()
        if t and t[0]=='COEF': coefs[int(t[1])]=int(t[2])
        elif t and t[0]=='NONCE': nonce=int(t[1],16)
        elif t and t[0]=='RND': rnds[int(t[1])]=int(t[2],16)
        elif t and t[0]=='STALL': stall=ln
        elif t and t[0]=='HCYC': hc=int(t[1])
    exp=h2p(m,nc)
    ok1=[coefs.get(i) for i in range(nc)]==exp
    nb=hashlib.shake_256(seed+bytes([1])+(5).to_bytes(4,'little')).digest(40)
    ok2=nonce is not None and (nonce & ((1<<320)-1)).to_bytes(40,'little')==nb
    ok3=True
    for k in range(20):
        blk,w=divmod(k,7)
        d=hashlib.shake_256(seed+bytes([2])+(7+blk).to_bytes(4,'little')).digest(126)
        e=int.from_bytes(d[18*w:18*w+18],'big')&((1<<137)-1)
        ok3&= rnds.get(k)==e
    print(f'len={L:4d} n={nc:4d} hash2point={"OK" if ok1 else "BAD"} nonce={"OK" if ok2 else "BAD"} prng20={"OK" if ok3 else "BAD"} hash_cycles={hc} {stall}')
    bad+= (not (ok1 and ok2 and ok3))
print('FAILURES',bad); sys.exit(bad)
