import itertools
def chi(x): return [x[i] ^ ((1 ^ x[(i+1)%5]) & x[(i+2)%5]) for i in range(5)]
bits=lambda n:[(n>>i)&1 for i in range(5)]
val=lambda l:sum(b<<i for i,b in enumerate(l))
# shares indexed 0,1,2; output share m must not use input share m (non-completeness).
# cross term (j,k) j!=k -> forced output m = third index. same-index term (j,j) -> either of the 2 others. linear terms x_i^j, x_{i+2}^j -> either of 2 others.
def others(j): return [m for m in range(3) if m!=j]
cands=[]
# choices: for j in 0..2: product (j,j) -> out ; lin_i (x_i^j) -> out ; lin_k (x_{i+2}^j) -> out
for pj in itertools.product(*[others(j) for j in range(3)]):
  for li in itertools.product(*[others(j) for j in range(3)]):
    for lk in itertools.product(*[others(j) for j in range(3)]):
      cands.append((pj,li,lk))
def make(c):
    pj,li,lk=c
    def f(sh):  # sh[j] = list of 5 bits
        out=[[0]*5 for _ in range(3)]
        for i in range(5):
            a,b=(i+1)%5,(i+2)%5
            for j in range(3):
                out[li[j]][i]^=sh[j][i]
                out[lk[j]][i]^=sh[j][b]
                out[pj[j]][i]^=sh[j][a]&sh[j][b]
                for k in range(3):
                    if k!=j:
                        m=3-j-k
                        out[m][i]^=sh[j][a]&sh[k][b]
        return out
    return f
good=[]
for c in cands:
    f=make(c); ok=True
    for x in range(32):
        y=val(chi(bits(x))); outs=set()
        for s0 in range(32):
            for s1 in range(32):
                s2=s0^s1^x
                o=f([bits(s0),bits(s1),bits(s2)])
                v=[val(o[0]),val(o[1]),val(o[2])]
                if v[0]^v[1]^v[2]!=y: ok=False;break
                outs.add((v[0],v[1]))
            if not ok: break
        if not ok or len(outs)!=1024: ok=False;break
    if ok: good.append(c); print('UNIFORM+CORRECT',c,flush=True)
print('candidates',len(cands),'good',len(good))
