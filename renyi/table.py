import sys; from renyi import *
import json
N512 = mpf(2)**74; N1024 = mpf(2)**75
def lossof(l2, N, lam):
    best=None
    for a in ORDERS:
        la = mpf(lam)/a + N*l2[a]/a
        if best is None or la<best[0]: best=(la,a)
    return best
def fmt(x):
    x=mpf(x)
    if x==0: return '0'
    from mpmath import nstr
    return nstr(x,3)
rows=[]
for sg in (1.2778,1.30,1.34,1.38,1.39,1.395,1.40,1.50,1.66,1.8205):
    out=[sg]
    for corr in (False,True):
        eps,l2,pa=sigma_analysis(sg,corr)
        lnR=lambda a: log(mpf(2)**l2[a])/(a-1)
        la,aopt=lossof(l2,N512,128)
        out.append(dict(eps=float(log(eps+1,2)) if eps>0 else None, epsraw=fmt(eps), lnR2=fmt(lnR(2)), lnR8=fmt(lnR(8)), lnR64=fmt(lnR(64)), loss=fmt(la), aopt=aopt, pacc=fmt(min(pa))+'..'+fmt(max(pa))))
    rows.append(out)
    print(f"sigma'={sg}")
    for name,o in zip(('publie ','corrige'),out[1:]):
        print(f"   {name}: eps_max={o['epsraw']} lnR2={o['lnR2']} lnR8={o['lnR8']} lnR64={o['lnR64']} perte={o['loss']} bits (a={o['aopt']}) p_acc={o['pacc']}", flush=True)
json.dump(rows,open('table512.json','w'),default=str)
