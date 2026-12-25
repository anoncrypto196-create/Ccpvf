import random
random.seed(1)
def h(v): return format(v&(2**64-1),'016x')
def rnd(b): return random.randrange(-2**b,2**b)
with open('bf_vec.hex','w') as f:
    for mode in range(3):          # 0 forward, 1 inverse, 2 combination (Q6.58)
        for _ in range(200):
            ar,ai,br,bi=(rnd(59) for _ in range(4))
            wr,wi=(rnd(61 if mode<2 else 60) for _ in range(2))
            if mode==1:
                dr,di=ar-br,ai-bi
                xr,xi=(ar+br+1)>>1,(ai+bi+1)>>1
                yr=(dr*wr+di*wi+(1<<62))>>63
                yi=(di*wr-dr*wi+(1<<62))>>63
            else:
                t=62 if mode==0 else 58
                mr=(wr*br-wi*bi+(1<<(t-1)))>>t
                mi=(wr*bi+wi*br+(1<<(t-1)))>>t
                xr,xi,yr,yi=ar+mr,ai+mi,ar-mr,ai-mi
            v=(ar,ai,br,bi,wr,wi,xr,xi,yr,yi)
            assert all(-2**63<=x<2**63 for x in v)
            f.write(''.join(map(h,v))+'\n')
