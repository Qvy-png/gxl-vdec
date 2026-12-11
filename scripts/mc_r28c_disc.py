#!/usr/bin/env python3
# R28c — final discriminators:
#  (1) op18/19/1e/1f next-op profile: CMP (next = branch on flags) vs LD vs ST
#  (2) LI 0xa41f context (blob_12 0x299/0x2a9) — wall parser-cmd immediate
#  (3) op38/op3c pair context (interrupt-wait hypothesis)
#  (4) op18 [0xc438] SHIFT_COMMAND sites context (R23 zero-write claim re-audit)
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
def B(x):   return (x >> 5) & 0xf
def rr(x):  return x & 0x1f
def imm(x): return (x >> 6) & 0xffff
def m1(x):  return 0xc000 + (imm(x) & 0x7fff)
WS = {k: load(p) for k, p in IMGS.items()}

print('== 1. next non-nop op profile per read-class op (CMP signature = branch next) ==')
for k in IMGS:
    ws = WS[k]
    for o in (0x18, 0x19, 0x1e, 0x1f, 0x20):
        nxt = collections.Counter()
        for i in range(EXT[k]):
            if op(ws[i]) == o:
                j = i + 1
                while j < EXT[k] and op(ws[j]) == 0: j += 1
                nxt[f'op{op(ws[j]):02x}' if j < EXT[k] else 'end'] += 1
        top = nxt.most_common(5)
        br = sum(n for a, n in nxt.items() if a in ('op30', 'op31'))
        print(f'  {k:8s} op{o:02x}: branch-next={br}/{sum(nxt.values())} top={top}')

print('\n== 2. LI 0xa41f context (all 3 images) ==')
for k in IMGS:
    ws = WS[k]
    for i in range(EXT[k]):
        if op(ws[i]) == 0x1a and imm(ws[i]) == 0xa41f:
            print(f'  {k} site {i:#06x}:')
            for j in range(max(0, i - 4), min(EXT[k], i + 7)):
                w = ws[j]
                mark = '>>' if j == i else '  '
                print(f'    {mark} {j:#06x} op{op(w):02x} imm={imm(w):#06x} m1={m1(w):#06x} B={B(w)} r={rr(w)}')

print('\n== 3. op38/op3c pair context (blob_12 0x1ad-0x1c2) ==')
wsb = WS['blob_12']
for j in range(0x1a9, 0x1c5):
    w = wsb[j]
    print(f'  {j:#06x} op{op(w):02x} imm={imm(w):#06x} m1={m1(w):#06x} B={B(w)} r={rr(w)}')

print('\n== 4. op18 [0xc438] sites: prev-op profile (ST needs LI-fed r?) ==')
for k in IMGS:
    ws = WS[k]
    sites = [i for i in range(EXT[k]) if op(ws[i]) == 0x18 and m1(ws[i]) == 0xc438]
    prev = collections.Counter()
    for i in sites:
        j = i - 1
        while j >= 0 and op(ws[j]) == 0: j -= 1
        prev[f'op{op(ws[j]):02x}'] += 1
    print(f'  {k:8s}: n={len(sites)} prev={dict(prev.most_common(6))}')
    # same for op19 [0xc438]
    sites19 = [i for i in range(EXT[k]) if op(ws[i]) == 0x19 and m1(ws[i]) == 0xc438]
    if sites19:
        prev = collections.Counter()
        for i in sites19:
            j = i - 1
            while j >= 0 and op(ws[j]) == 0: j -= 1
            prev[f'op{op(ws[j]):02x}'] += 1
        print(f'           op19@0xc438 n={len(sites19)} prev={dict(prev.most_common(6))}')

print('\n== 5. op18 r live-OUT consumers: does any op18 r get used by ST within 3? ==')
ST = set(range(0x24, 0x30)) | {0x11, 0x15, 0x16}
for k in IMGS:
    ws = WS[k]
    for o in (0x18, 0x19):
        n = used = 0
        for i in range(EXT[k]):
            if op(ws[i]) == o:
                n += 1; r = rr(ws[i])
                for j in range(i + 1, min(EXT[k], i + 4)):
                    w = ws[j]
                    if op(w) in ST and rr(w) == r: used += 1; break
                    if op(w) in (0x18, 0x19, 0x1e, 0x1f, 0x20) and rr(w) == r: break
        print(f'  {k:8s} op{o:02x}: n={n} r-consumed-by-ST-within-3={used}')
