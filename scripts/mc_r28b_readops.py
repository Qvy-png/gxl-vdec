#!/usr/bin/env python3
# R28b — follow-up probes: op1b/1c/1d context, imm-as-IRQ-id test,
# op32/38/3c census, op1a LI dataflow proof, op18-vs-19 split discriminator.
import struct, os, collections

ROOT = os.path.expanduser('~/Code/meson-vdec-hevc')
IMGS = {
 'golden':  os.path.expanduser('~/Code/amrisc-re/gxl_hevc.bin'),
 'blob_12': os.path.expanduser('~/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin'),
 'v0.4':    os.path.join(ROOT, 'fw/gxl_hevc_v0.4_2025.bin'),
}
EXT = {'golden': 4096, 'blob_12': 4096, 'v0.4': 0x10d7}
def load(p):
    raw = open(p, 'rb').read()
    return [struct.unpack_from('<I', raw, i)[0] & 0x0fffffff for i in range(0, len(raw), 4)]
def op(x):  return (x >> 22) & 0x3f
def A13(x): return (x >> 9) & 0x1fff
def B(x):   return (x >> 5) & 0xf
def rr(x):  return x & 0x1f
def imm(x): return (x >> 6) & 0xffff
def m1(x):  return 0xc000 + (imm(x) & 0x7fff)
WS = {k: load(p) for k, p in IMGS.items()}

print('== 1. op1c/op1d context (blob_12: boot 0x0-0x5, 0x270/0x277, 0x69d, 0x6f8/0x6fc) ==')
wsb = WS['blob_12']
def dump(k, lo, hi):
    ws = WS[k]
    for j in range(lo, hi):
        w = ws[j]
        print(f'  {k[:1]}{j:#06x} op{op(w):02x} imm={imm(w):#06x} m1={m1(w):#06x} B={B(w)} r={rr(w)}')
print(' -- boot 0x0-0x9 --');   dump('blob_12', 0x0, 0xa)
print(' -- 0x26e-0x27a --');    dump('blob_12', 0x26e, 0x27b)
print(' -- 0x69a-0x6a0 --');    dump('blob_12', 0x69a, 0x6a1)
print(' -- 0x6f5-0x702 --');    dump('blob_12', 0x6f5, 0x703)
print(' -- golden 0x14f-0x153 (ISA.md 0x151 ST claim) --'); dump('golden', 0x14f, 0x154)
print(' -- golden 0x165-0x169 --'); dump('golden', 0x165, 0x16a)

print('\n== 2. op1c/op1d imm16 value sets (IRQ-id hypothesis: small ints?) ==')
for k in IMGS:
    ws = WS[k]
    for o in (0x1c, 0x1d):
        vals = collections.Counter(imm(ws[i]) for i in range(EXT[k]) if op(ws[i]) == o)
        print(f'  {k:8s} op{o:02x}: imm={dict(sorted(vals.items()))}')

print('\n== 3. op1c/op1d r usage + adjacent-op profile ==')
for k in IMGS:
    ws = WS[k]
    for o in (0x1c, 0x1d):
        rs = collections.Counter(rr(ws[i]) for i in range(EXT[k]) if op(ws[i]) == o)
        prev = collections.Counter()
        for i in range(EXT[k]):
            if op(ws[i]) == o:
                j = i - 1
                while j >= 0 and op(ws[j]) == 0: j -= 1
                prev[f'op{op(ws[j]):02x}'] += 1
        print(f'  {k:8s} op{o:02x}: r={dict(rs.most_common(6))} prev={dict(prev.most_common(6))}')

print('\n== 4. op1b full site dump (all 3 images) ==')
for k in IMGS:
    ws = WS[k]
    for i in range(EXT[k]):
        if op(ws[i]) == 0x1b:
            print(f'  {k[:1]}{i:#06x}: imm={imm(ws[i]):#06x} B={B(ws[i])} r={rr(ws[i])} | ctx:', end=' ')
            for j in (i-1, i+1):
                if 0 <= j < EXT[k]:
                    w = ws[j]
                    print(f'[{j:#x} op{op(w):02x} imm={imm(w):#06x} r{rr(w)}]', end=' ')
            print()

print('\n== 5. op32/38/3c sites (unknown small ops) ==')
for k in IMGS:
    ws = WS[k]
    for o in (0x32, 0x38, 0x3c):
        sites = [i for i in range(EXT[k]) if op(ws[i]) == o]
        rows = [f'{i:#x}(imm={imm(ws[i]):#06x},B={B(ws[i])},r={rr(ws[i])})' for i in sites]
        print(f'  {k:8s} op{o:02x}: {rows}')

print('\n== 6. op1a LI dataflow proof: op1a r=X then ST-class with r within 6 words ==')
ST = set(range(0x24, 0x30)) | {0x11, 0x15, 0x16}
for k in IMGS:
    ws = WS[k]
    n = pair = 0
    for i in range(EXT[k]):
        if op(ws[i]) == 0x1a:
            n += 1; r = rr(ws[i])
            for j in range(i+1, min(EXT[k], i+7)):
                w = ws[j]
                if op(w) in ST and rr(w) == r: pair += 1; break
                if op(w) in (0x30, 0x31, 0x33): break
    print(f'  {k:8s}: op1a n={n}, LI value stored by ST-class within 6 words: {pair}')

print('\n== 7. op18 vs op19 split on SAME cell (what distinguishes them?) ==')
for k in IMGS:
    ws = WS[k]
    c18 = collections.Counter((m1(ws[i]), B(ws[i])) for i in range(EXT[k]) if op(ws[i]) == 0x18)
    c19 = collections.Counter((m1(ws[i]), B(ws[i])) for i in range(EXT[k]) if op(ws[i]) == 0x19)
    both = sorted(set(c18) & set(c19))
    only18 = sorted(set(c18) - set(c19)); only19 = sorted(set(c19) - set(c18))
    print(f'  {k:8s}: same(cell,B) both={len(both)} only18={len(only18)} only19={len(only19)}')
    print(f'           both sample: {[hex(c)+f"/B{b}" for c,b in both[:8]]}')
    print(f'           only18 sample: {[hex(c)+f"/B{b}" for c,b in only18[:8]]}')
    print(f'           only19 sample: {[hex(c)+f"/B{b}" for c,b in only19[:8]]}')

print('\n== 8. op1e vs op1f same-cell overlap ==')
for k in IMGS:
    ws = WS[k]
    ce = collections.Counter(m1(ws[i]) for i in range(EXT[k]) if op(ws[i]) == 0x1e)
    cf = collections.Counter(m1(ws[i]) for i in range(EXT[k]) if op(ws[i]) == 0x1f)
    print(f'  {k:8s}: op1e cells={len(ce)} op1f cells={len(cf)} shared={len(set(ce)&set(cf))} '
          f'1e-only={len(set(ce)-set(cf))} 1f-only={len(set(cf)-set(ce))}')
    sh = sorted(set(ce) & set(cf))
    print(f'           shared sample: {[hex(c) for c in sh[:10]]}')

print('\n== 9. op1f at MSP (0xc000): sites + context (stack ops?) ==')
for k in IMGS:
    ws = WS[k]
    sites = [i for i in range(EXT[k]) if op(ws[i]) == 0x1f and m1(ws[i]) == 0xc000]
    print(f'  {k:8s}: op1f@0xc000 sites={[hex(i) for i in sites]}')
    for i in sites[:4]:
        print(f'    ctx {i:#x}:', end=' ')
        for j in range(max(0,i-2), min(EXT[k], i+3)):
            w = ws[j]
            print(f'[{j:#x} op{op(w):02x} imm={imm(w):#05x} r{rr(w)}]', end=' ')
        print()

print('\n== 10. op1a imm16 bit15 sites (masked-address question) ==')
for k in IMGS:
    ws = WS[k]
    hi = [(hex(i), hex(imm(ws[i])), B(ws[i]), rr(ws[i])) for i in range(EXT[k])
          if op(ws[i]) == 0x1a and (imm(ws[i]) >> 15) & 1]
    print(f'  {k:8s}: {hi[:12]}{" ..." if len(hi)>12 else ""} (n={len(hi)})')
