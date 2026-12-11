#!/usr/bin/env python3
# R30 follow-ups: WAIT definition fix + bracket re-test + r21 provenance +
# op24/25 bit15 B/r split + op32 corpus liveness + host-view word0 name.
import struct, os, re, glob, collections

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
def bit15(x): return (imm(x) >> 15) & 1
WS = {k: load(p) for k, p in IMGS.items()}

print('== 1. op33 census (WAIT definition) ==')
for k in IMGS:
    ws = WS[k]
    sites = [i for i in range(EXT[k]) if op(ws[i]) == 0x33]
    pat = collections.Counter((imm(ws[i]), B(ws[i]), rr(ws[i])) for i in sites)
    print(f'  {k}: n={len(sites)} first={sites[:6]} patterns(top5)={pat.most_common(5)}')
print('  golden 0x26 word =', hex(WS['golden'][0x26]))

def is_wait(w): return op(w) == 0x33  # any op33 (patterns shown above)
def is_rti(w):  return op(w) == 0x01 and (w & 0x03ffffff) == 0

print('\n== 2. bracket re-test with op33=WAIT ==')
for k in IMGS:
    ws = WS[k]
    s1c = [(i, imm(ws[i])) for i in range(EXT[k]) if op(ws[i]) == 0x1c]
    s1d = [(i, imm(ws[i])) for i in range(EXT[k]) if op(ws[i]) == 0x1d]
    waits = [i for i in range(EXT[k]) if is_wait(ws[i])]
    fw = next((i for i in waits), None)
    pre1d = [x for x in s1d if x[0] < (fw or 0x40)]
    print(f'  {k}: first WAIT @{fw:#x}' if fw is not None else f'  {k}: NO op33 at all')
    pairs = []
    for pc, idc in s1c:
        nxt = [pd for pd, idd in s1d if idd == idc and 0 < pd - pc <= 80]
        if nxt:
            pd = min(nxt)
            mid = ws[pc + 1:pd]
            pairs.append((pc, pd, idc, sum(1 for w in mid if is_wait(w))))
    nw = sum(1 for p in pairs if p[3])
    print(f'   1c->1d pairs={len(pairs)} with WAIT inside={nw}')
    # distance from each op1c to nearest preceding WAIT/RTI, and op1d to following
    # spin membership: backward op31 self/loop spans
    spins = []
    for i in range(EXT[k]):
        if op(ws[i]) == 0x31:
            d = (imm(ws[i]) & 0x1fff)
            if d >= 0x1000: d -= 0x2000
            if d <= 0: spins.append((i + d, i))  # backward/self spin body [lo, branch]
    def in_spin(pc): return any(lo <= pc <= hi for lo, hi in spins)
    c_in_spin = sum(1 for pc, _ in s1c if in_spin(pc))
    d_in_spin = sum(1 for pd, _ in s1d if in_spin(pd))
    print(f'   op1c inside spin bodies: {c_in_spin}/{len(s1c)}  op1d inside: {d_in_spin}/{len(s1d)}')

print('\n== 3. host-view word 0 name (hevc_regs.h 0x3300/0x3301) ==')
hdr = open(os.path.join(ROOT, 'external/vendor-regs/hevc_regs.h')).read()
for m in re.finditer(r'#define\s+(HEVC_\w+)\s+0x(330[01])\b', hdr):
    print('  ', m.group(1), '=0x' + m.group(2))

print('\n== 4. v0.4 r21 provenance before 0x71 ==')
ws = WS['v0.4']
defs = [i for i in range(0x71) if rr(ws[i]) == 21 and op(ws[i]) not in (0x11, 0x15, 0x16) and not (0x24 <= op(ws[i]) <= 0x2f) and op(ws[i]) != 0x00]
print('  r21 def-class sites <0x71:', [f'{i:#x}:op{op(ws[i]):02x}' for i in defs])
allr21 = [i for i in range(EXT['v0.4']) if rr(ws[i]) == 21]
print('  all r21 sites:', [f'{i:#x}:op{op(ws[i]):02x}' for i in allr21])

print('\n== 5. op24/25 bit15 split: B dist + r live-in ==')
for k in IMGS:
    ws = WS[k]
    for o in (0x24, 0x25):
        for mode in (0, 1):
            sites = [i for i in range(EXT[k]) if op(ws[i]) == o and bit15(ws[i]) == mode]
            if not sites: continue
            bs = collections.Counter(B(ws[i]) for i in sites)
            # r live-in: defined by read-class/LIU/ALU within 10w before?
            DEF = set(range(0x01, 0x10)) | {0x10} | set(range(0x18, 0x20))
            live = sum(1 for i in sites if any(rr(ws[j]) == rr(ws[i]) and op(ws[j]) in DEF for j in range(max(0, i - 10), i)))
            print(f'  {k} op{o:02x} bit15={mode}: n={len(sites):3d} live-in-r={live:3d} B={dict(sorted(bs.items()))}')

print('\n== 6. corpus mpc hits: op32 window + controls ==')
mpc = collections.Counter()
for f in glob.glob(os.path.join(ROOT, 'testdata/*.txt')):
    txt = open(f, errors='replace').read()
    for x in re.findall(r'mpc=([0-9a-f]{4,5})', txt):
        mpc[int(x, 16)] += 1
tot = sum(mpc.values())
print(f'  corpus samples={tot} distinct={len(mpc)}')
for name, lo, hi in [('op32 site window', 0x320, 0x340), ('dump window (control)', 0x5e2, 0x6b0),
                     ('IRQ bracket cluster golden 0x341-0x3d5', 0x341, 0x3d5),
                     ('op38/3c service band 0x1a0-0x200', 0x1a0, 0x200)]:
    n = sum(v for kk, v in mpc.items() if lo <= kk <= hi)
    print(f'  {name}: {n} hits')
print('\nDONE')
