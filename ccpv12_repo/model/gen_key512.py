import time, random, sys, pickle, os
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import ccp_sign_model as M
n=int(sys.argv[1]); seed=int(sys.argv[2])
t=time.time(); sk=M.keygen(n, random.Random(seed)); print(n,'keygen',round(time.time()-t,1),'s', flush=True)
pickle.dump(sk, open(os.path.join(HERE, 'keys', f'key{n}_{seed}.pkl'),'wb'))
