import numpy as np
names=['hw0','hw1','hd0','hd1','hx']
print('Welch t-test fixed-vs-random seed, per cycle after load; threshold |t|>4.5.  max|t| over cycles (cycle of the max):')
for v in ['UNMASKED','OLD','NEW']:
    a=np.loadtxt(f'trace_{v}.txt',dtype=np.int64)
    out=[]
    for f,n in enumerate(names):
        col=3+f
        mt=0;mc=-1
        for c in np.unique(a[:,2]):
            m=a[:,2]==c
            x0=a[m&(a[:,1]==0),col].astype(float); x1=a[m&(a[:,1]==1),col].astype(float)
            if len(x0)<3 or len(x1)<3: continue
            v0,v1=x0.var(ddof=1),x1.var(ddof=1)
            if v0+v1==0:
                t=0.0 if x0.mean()==x1.mean() else 99.0
            else: t=(x0.mean()-x1.mean())/np.sqrt(v0/len(x0)+v1/len(x1))
            if abs(t)>abs(mt): mt=t;mc=int(c)
        out.append(f'{n}={abs(mt):6.1f}@{mc}')
    print(f'{v:9s}',' '.join(out),' runs',len(np.unique(a[:,0])),' cycles/run',int(a[:,2].max())+1)
