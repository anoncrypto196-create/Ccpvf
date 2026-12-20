import sys, random, time, json, pickle
import os
sys.path.insert(0, os.environ.get('CCP_MODEL', os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'model')))
import ccp_sign_model as M
n=int(sys.argv[1]); seed=int(sys.argv[2])
t=time.time(); sk=M.keygen(n, random.Random(seed)); print('keygen',time.time()-t,flush=True)
tree=M.build_tree(sk)
leaves=[]
def walk(t):
    if isinstance(t,dict): walk(t['left']); walk(t['right'])
    else: leaves.append(t)
walk(tree)
json.dump(leaves,open(f'leaves_{n}_{seed}.json','w'))
print(n,seed,len(leaves),min(leaves),max(leaves),flush=True)
