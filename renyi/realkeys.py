import json, random
from renyi import *
from mpmath import nstr
rg=random.Random(11)
C8=[0,1<<41,(1<<42)-1,1<<40,3<<40]+[rg.randrange(1<<42) for _ in range(3)]
def worst(sg,corr):
    eps,l2,_=sigma_analysis(sg,corr,C8); return l2
cache={}
def l2_for(sg,corr):
    if sg>=1.42: key=('hi',corr); sg=1.8205
    else: key=(round(sg,5),corr)
    if key not in cache: cache[key]=worst(sg,corr)
    return cache[key]
qs=mpf(2)**64
for n,seed,lam in ((512,0,128),(512,1,128),(512,2,128),(1024,0,256)):
    leaves=json.load(open(f'leaves_{n}_{seed}.json'))
    low=[s for s in leaves if s<1.391]
    res=[]
    for corr in (False,True):
        tot={a:mpf(0) for a in ORDERS}
        for s in leaves:
            l2=l2_for(s,corr)
            for a in ORDERS: tot[a]+=2*l2[a]
        best=None
        for a in ORDERS:
            la=mpf(lam)/a+qs*tot[a]/a
            if best is None or la<best[0]: best=(la,a)
        res.append((nstr(best[0],4),best[1]))
    print(f"n={n} cle={seed} feuilles={len(leaves)} min sigma'={min(leaves):.4f} feuilles<1.391: {len(low)} ({100*len(low)/len(leaves):.0f}%)  perte publie={res[0][0]} bits (a={res[0][1]})  perte corrige={res[1][0]} bits (a={res[1][1]})",flush=True)
