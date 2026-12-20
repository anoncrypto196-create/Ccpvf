# Exhaustive check of the 3-share (threshold-implementation style) sharing of Keccak chi on one 5-bit row.
# chi: y_i = x_i ^ (~x_{i+1} & x_{i+2}) = x_i ^ x_{i+2} ^ x_{i+1}x_{i+2}
import itertools
def chi(x):  # x: list of 5 bits
    return [x[i] ^ (1 ^ x[(i+1)%5]) & x[(i+2)%5] for i in range(5)]
def chi_sh(a, b, c):   # a,b,c: lists of 5 bits (shares 1,2,3)
    y1=[];y2=[];y3=[]
    for i in range(5):
        j,k=(i+1)%5,(i+2)%5
        y1.append(a[i]^a[k]^(a[j]&a[k])^(a[j]&b[k])^(b[j]&a[k]))
        y2.append(b[i]^b[k]^(b[j]&b[k])^(b[j]&c[k])^(c[j]&b[k]))
        y3.append(c[i]^c[k]^(c[j]&c[k])^(c[j]&a[k])^(a[j]&c[k]))
    return y1,y2,y3
bits=lambda n:[ (n>>i)&1 for i in range(5)]
val=lambda l:sum(b<<i for i,b in enumerate(l))
ok_correct=True; ok_uniform=True
for x in range(32):
    y=val(chi(bits(x)))
    outs=set(); cnt=0
    for a in range(32):
        for b in range(32):
            c=a^b^x; cnt+=1
            y1,y2,y3=chi_sh(bits(a),bits(b),bits(c))
            if val(y1)^val(y2)^val(y3)!=y: ok_correct=False
            outs.add((val(y1),val(y2)))
    # uniform iff the 1024 input sharings map to 1024 distinct output sharings (then onto all sharings of y)
    if len(outs)!=1024: ok_uniform=False
print('correct:',ok_correct,' uniform (bijective on sharings of every x):',ok_uniform)
# non-completeness is structural: y1 uses shares {1,2}, y2 {2,3}, y3 {3,1}
