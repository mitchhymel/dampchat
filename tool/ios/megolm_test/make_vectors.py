import base64, hmac, hashlib, json, sys
import vodozemac as v
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey

def b64d(s): return base64.b64decode(s + '=' * (-len(s) % 4))
def H(k, m): return hmac.new(k, m, hashlib.sha256).digest()

def advance_to(parts, counter, target):
    parts = list(parts)
    for j in range(4):
        shift = (3 - j) * 8
        mask = (0xffffffff << shift) & 0xffffffff
        steps = ((target >> shift) - (counter >> shift)) & 0xff
        if steps == 0: continue
        while steps > 1:
            parts[j] = H(parts[j], bytes([j])); steps -= 1
        src = parts[j]
        for k in range(3, j - 1, -1):
            parts[k] = H(src, bytes([k]))
        counter = target & mask
    return parts

def decrypt(export, ct):
    e = b64d(export); assert e[0] == 1
    idx0 = int.from_bytes(e[1:5], 'big'); r = e[5:133]; signing = e[133:165]
    m = b64d(ct); assert m[0] == 3
    body = m[:-72]; mac = m[-72:-64]; sig = m[-64:]
    Ed25519PublicKey.from_public_bytes(signing).verify(sig, m[:-64])
    # parse protobuf
    p = 1; index = None; ciph = None
    def varint(p):
        x = 0; s = 0
        while True:
            b = body[p]; p += 1; x |= (b & 0x7f) << s; s += 7
            if b < 0x80: return x, p
    while p < len(body):
        tag, p = varint(p)
        if tag == 0x08: index, p = varint(p)
        elif tag == 0x12:
            n, p = varint(p); ciph = body[p:p+n]; p += n
        else: raise Exception('tag %x' % tag)
    assert index >= idx0
    parts = advance_to([r[i*32:(i+1)*32] for i in range(4)], idx0, index)
    km = HKDF(hashes.SHA256(), 80, b'', b'MEGOLM_KEYS').derive(b''.join(parts))
    aes, mk, iv = km[:32], km[32:64], km[64:]
    assert H(mk, body)[:8] == mac, 'mac'
    d = Cipher(algorithms.AES(aes), modes.CBC(iv)).decryptor()
    pt = d.update(ciph) + d.finalize()
    return pt[:-pt[-1]].decode(), index

out = v.GroupSession(); sk = out.session_key
msgs = []
for i in range(70000):
    c = out.encrypt(json.dumps({'type':'m.room.message','content':{'body':'hi %d'%i}}).encode())
    if i in (0,1,2,255,256,257,65535,65536,65537,69999,5000): msgs.append((i, c.to_base64()))
inb = v.InboundGroupSession(sk)
for start in (0, 1, 300):
    exp = inb.export_at(start).to_base64()
    for i, c in msgs:
        if i < start: continue
        pt, idx = decrypt(exp, c)
        assert idx == i and ('hi %d' % i) in pt, (i, pt)
print('ok')
# vectors for swift
exp = inb.export_at(1).to_base64()
json.dump({'export': exp, 'messages': [{'index': i, 'ciphertext': c} for i, c in msgs if i >= 1]}, open(sys.argv[1], 'w'))
