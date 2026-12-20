# Independent check of a signature with the PQClean Falcon-padded-512 verifier (pqcrypto 0.3.4 was used for the published results)
import sys, pickle   # needs: pip install pqcrypto (see ../requirements.txt)
from pqcrypto.sign import falcon_padded_512 as P
def pack_pk(h):
    bits = ''.join(format(x, '014b') for x in h)
    return bytes([0x09]) + int(bits, 2).to_bytes(len(bits)//8, 'big')
def check(h, msg, sig):
    try: return bool(P.verify(pack_pk(h), msg, sig))
    except Exception as e: return False
if __name__ == '__main__':
    d = pickle.load(open(sys.argv[1] + '/ref.pkl', 'rb'))
    sig = d['sig']
    if len(sys.argv) > 2:  # signature bytes from the RTL simulation log
        L = {}
        for ln in open(sys.argv[2]):
            t = ln.split()
            if len(t) == 3 and t[0] == 'SIG': L[int(t[1])] = int(t[2], 16)
        sig = bytes(L[i] for i in range(len(L)))
    print('pk bytes', len(pack_pk(d['h'])), 'sig bytes', len(sig), 'PQClean verify:', check(d['h'], d['msg'], sig))
    bad = bytearray(sig); bad[100] ^= 1
    print('tampered signature rejected:', not check(d['h'], d['msg'], bytes(bad)))
