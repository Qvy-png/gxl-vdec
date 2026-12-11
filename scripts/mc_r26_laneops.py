#!/usr/bin/env python3
# R26 (RE tick 30 deepening) — full op10-0x16 byte-lane MMIO family census
# (closes R25 §6 residues: op15/16 variant semantics, op12/13 class, 0xc1cc
# unnamed cell, v0.4 (B,r)=(10,14) outlier, bit15@0x72 mode-vs-address).
#   A. ISA gate x3 (critical rule)
#   B. per-op census x3: n, cell histogram, B parity, bit15 sites
#   C. op x cell cross-table over the two functional banks (latch 0xc048-53,
#      MAC block 0xc180-0xc1cc)
#   D. direction test (define-before / feed-store-after) for ops 10..16
#      using ONLY proven classes as definer/consumer sets
#   E. 0xc1cc dossier: sites x3, word-class touches, feeder ops, corpus mpc hits
#   F. v0.4 (B,r)=(10,14) outlier context
#   G. v0.4 preamble 0x6a-0x76 disasm + bit15@0x72 adjudication + nop-field check
#   H. MAC-block host mirror naming (hevc_regs.h 0x3360-0x3373 -> 0xcd80-0xcdcc)
# Fatbird-only; no board access; no board state touched.
import struct, os, re, glob, subprocess, collections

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
def bit15(x): return (imm(x) >> 15) & 1

# name maps: amrisc words (mcu byte = 0xc000+(w-0x300)*4) + hevc_regs host words
# (host byte = w*4; shared band 0xc300+ same both views; AMRISC band mcu = host-0xc00)
def build_names():
    names = {}
    hdr = open(os.path.join(ROOT, 'external/vendor-regs/amrisc_regs.h')).read()
    for m in re.finditer(r'#define\s+(\w+)\s+0x0*([0-9a-fA-F]+)', hdr):
        w = int(m.group(2), 16)
        if 0x300 <= w < 0x380:
            names[0xc000 + (w - 0x300) * 4] = m.group(1)
    hdr2 = open(os.path.join(ROOT, 'external/vendor-regs/hevc_regs.h')).read()
    for m in re.finditer(r'#define\s+(HEVC_\w+)\s+0x(3[0-9a-fA-F]{3})\s*$', hdr2, re.M):
        w = int(m.group(2), 16)
        hb = w * 4  # host byte
        names.setdefault(hb, m.group(1))
        if 0xcc00 <= hb < 0xce15:  # AMRISC mirror band -> mcu view
            names.setdefault(hb - 0xc00, m.group(1) + '(host)')
    return names
NAMES = build_names()
def nm(b): return NAMES.get(b, '')

# --- A. ISA gate -------------------------------------------------------------
print('== A. ISA gate ==')
WS = {}
for k, p in IMGS.items():
    ft = subprocess.run(['file', '-b', p], capture_output=True, text=True).stdout.strip()
    ws = load(p); WS[k] = ws
    bad = sum(1 for w in ws[:EXT[k]] if (w >> 28) & 0xf)
    print(f'  {k}: file={ft!r} top4!=0 words={bad}')
    assert bad == 0, 'ISA gate FAIL — do not trust disassembly'

# --- B. per-op census --------------------------------------------------------
print('\n== B. ops 0x10-0x16 census (M1 byte = 0xc000+(imm&0x7fff)) ==')
CENS = {}
for k in IMGS:
    ws = WS[k]
    print(f'  -- {k} --')
    for o in range(0x10, 0x17):
        sites = [i for i in range(EXT[k]) if op(ws[i]) == o]
        if not sites:
            print(f'   op{o:02x}: 0')
            continue
        cells = collections.Counter(m1(ws[i]) for i in sites)
        bpar = collections.Counter(B(ws[i]) & 1 for i in sites)
        odd = [f'{i:#x}' for i in sites if B(ws[i]) & 1]
        hi = [f'{m1(ws[i]):#06x}@{i:#x}' for i in sites if bit15(ws[i])]
        CENS[(k, o)] = sites
        print(f'   op{o:02x}: n={len(sites):3d} distinct={len(cells):2d} '
              f'B-parity(even/odd)={bpar.get(0,0)}/{bpar.get(1,0)} '
              f'bit15={hi if hi else "-"} '
              f'top={[(hex(c), n) for c, n in cells.most_common(6)]}')

# --- C. op x cell cross-table over functional banks --------------------------
print('\n== C. op x cell cross-table (latch bank vs MAC block) ==')
LATCH = set(range(0xc048, 0xc054))
MACB  = {0xc180: 'MAC_CTRL1', 0xc184: 'ACC0REG1', 0xc188: 'ACC1REG1',
         0xc1c0: 'MAC_CTRL2', 0xc1c4: 'ACC0REG2', 0xc1c8: 'ACC1REG2',
         0xc1cc: 'UNNAMED-4th'}
for k in IMGS:
    ws = WS[k]
    tab = collections.defaultdict(collections.Counter)
    for i in range(EXT[k]):
        o = op(ws[i])
        if 0x10 <= o <= 0x16:
            b = m1(ws[i])
            if b in LATCH: tab['latch'][f'{o:02x}'] += 1
            elif b in MACB: tab[MACB[b]][f'{o:02x}'] += 1
    print(f'  {k}: ' + ' | '.join(f'{bank}:{{{" ".join(f"op{a}:{c}" for a,c in sorted(cnt.items()))}}}'
                                  for bank, cnt in sorted(tab.items())))

# --- D. direction test -------------------------------------------------------
print('\n== D. direction test (definers = ALU 0x01-0x0f + LD 0x10/18/19/1f/20;')
print('       consumers = ST 0x11/0x24-0x2f; window 12 words, stop at branch/WAIT) ==')
DEF_OPS = set(range(0x01, 0x10)) | {0x10, 0x18, 0x19, 0x1f, 0x20}
STP_OPS = {0x11, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2a, 0x2b, 0x2c, 0x2d, 0x2e, 0x2f}
STOP_OPS = {0x30, 0x31, 0x33}
def direction(k, o):
    ws = WS[k]; sites = CENS.get((k, o), [])
    before = collections.Counter(); after = collections.Counter()
    for i in sites:
        r = rr(ws[i])
        # backward: last toucher within 12 words
        bb = None
        for j in range(i - 1, max(-1, i - 13), -1):
            w = ws[j]
            if rr(w) == r and (op(w) in DEF_OPS or op(w) in STP_OPS):
                bb = 'def' if op(w) in DEF_OPS else 'use'; break
            if op(w) in (0x30, 0x31, 0x33): break
        aa = None
        for j in range(i + 1, min(EXT[k], i + 13)):
            w = ws[j]
            if rr(w) == r and (op(w) in DEF_OPS or op(w) in STP_OPS):
                aa = 'def' if op(w) in DEF_OPS else 'use'; break
            if op(w) in (0x30, 0x31, 0x33): break
        before[bb or 'none'] += 1; after[aa or 'none'] += 1
    return len(sites), dict(before), dict(after)
for k in IMGS:
    for o in range(0x10, 0x17):
        n, b4, af = direction(k, o)
        if n:
            print(f'  {k:8s} op{o:02x}: n={n:3d} before={b4} after={af}')

# --- E. 0xc1cc dossier -------------------------------------------------------
print('\n== E. 0xc1cc dossier (word 0x373; host mirror 0xcdcc) ==')
for k in IMGS:
    ws = WS[k]
    sites = [i for i in range(EXT[k]) if 0x10 <= op(ws[i]) <= 0x16 and m1(ws[i]) == 0xc1cc]
    word_sites = [i for i in range(EXT[k]) if (0x18 <= op(ws[i]) <= 0x1f or 0x24 <= op(ws[i]) <= 0x2f)
                  and m1(ws[i]) in (0xc1cc, 0xc1cd, 0xc1ce, 0xc1cf)]
    print(f'  {k}: lane-op sites={[(hex(i), f"op{op(ws[i]):02x}", f"B{B(ws[i])}", f"r{rr(ws[i])}") for i in sites]}')
    print(f'        word-class touches 0xc1cc-0xc1cf: {[(hex(i), f"op{op(ws[i]):02x}") for i in word_sites] or "none"}')
    # feeder op for each site (last definer of r)
    feed = collections.Counter()
    for i in sites:
        r = rr(ws[i])
        for j in range(i - 1, max(-1, i - 13), -1):
            w = ws[j]
            if rr(w) == r and op(w) in DEF_OPS:
                feed[f'op{op(w):02x}' + (f'[{m1(w):#06x}]' if op(w) in (0x10,0x18,0x19,0x1f,0x20) else '')] += 1
                break
            if op(w) in (0x30, 0x31, 0x33): break
    print(f'        feeders: {dict(feed)}')
# corpus mpc hits near blob_12 writer sites
mpc = collections.Counter()
LOGDIRS = [os.path.expanduser(p) for p in
           ("~/hevc-runs", "~/hevc-unattended", "~/Code/meson-vdec-hevc/testdata",
            "~/.hermes/cache/scratch/hevc-re", "~/.hermes/cache/scratch/hevc-t69",
            "~/work-journals")]
for d in LOGDIRS:
    for f in glob.glob(os.path.join(d, "**"), recursive=True):
        if not os.path.isfile(f): continue
        try: txt = open(f, errors='ignore').read()
        except Exception: continue
        mpc.update(int(x, 16) for x in re.findall(r"mpc=([0-9a-f]{4,5})", txt))
b12 = CENS.get(('blob_12', 0x15), []) + CENS.get(('blob_12', 0x16), [])
hits = {hex(i): mpc.get(i, 0) + mpc.get(i + 1, 0) + mpc.get(i - 1, 0)
        for i in b12 if m1(WS['blob_12'][i]) == 0xc1cc}
print(f'  corpus: total mpc samples={sum(mpc.values())}; hits at/near blob_12 0xc1cc writer sites: {hits}')

# --- F. v0.4 (B,r)=(10,14) outlier -------------------------------------------
print('\n== F. v0.4 A13=9 (B,r)=(10,14) outlier context ==')
ws4 = WS['v0.4']
for i in range(EXT['v0.4']):
    w = ws4[i]
    if op(w) == 0x11 and A13(w) == 9 and B(w) == 10 and rr(w) == 14:
        for j in range(max(0, i - 4), min(EXT['v0.4'], i + 5)):
            mark = '>>' if j == i else '  '
            print(f'  {mark} {j:#06x} op{op(ws4[j]):02x} A13={A13(ws4[j]):#x} B={B(ws4[j])} r={rr(ws4[j])} m1={m1(ws4[j]):#06x} {nm(m1(ws4[j]))}')

# --- G. v0.4 preamble + bit15@0x72 -------------------------------------------
print('\n== G. v0.4 preamble 0x6a-0x76 + bit15@0x72 adjudication ==')
for j in range(0x6a, 0x77):
    w = ws4[j]
    print(f'  {j:#06x} op{op(w):02x} A13={A13(w):#x} B={B(w)} r={rr(w)} imm={imm(w):#06x} '
          f'm1(masked)={m1(w):#06x} {nm(m1(w))} unmasked={0xc000+imm(w):#06x}')
nop = sum(1 for j in range(0x00, 0x40) if op(ws4[j]) == 0)
print(f'  v0.4 0x00-0x3f op0-nop count: {nop}/64')
wsg, wsb = WS['golden'], WS['blob_12']
print(f'  golden 0x00-0x0a op0: {sum(1 for j in range(0, 11) if op(wsg[j]) == 0)}/11, '
      f'blob_12: {sum(1 for j in range(0, 11) if op(wsb[j]) == 0)}/11')

# --- H. MAC mirror band naming ------------------------------------------------
print('\n== H. MAC block host-view naming (hevc_regs.h) ==')
for w, n in ((0x3360, 'MAC_CTRL1'), (0x3361, 'ACC0REG1'), (0x3362, 'ACC1REG1'),
             (0x3370, 'MAC_CTRL2'), (0x3371, 'ACC0REG2'), (0x3372, 'ACC1REG2'), (0x3373, '??')):
    print(f'  host word {w:#x} = byte {w*4:#06x} (mcu {w*4-0xc00:#06x}) {n}')

# --- P. idiom split: preceding-op census + branch-aware feeders ---------------
print('\n== P. idiom split (prev non-nop op; feeder = last LD before site, branch-tolerant) ==')
LD_OPS = {0x10, 0x18, 0x19, 0x1a, 0x1c, 0x1d, 0x1e, 0x1f}
for k in IMGS:
    ws = WS[k]
    for target, cellset, label in ((0x15, {0xc1cc}, 'op15@0xc1cc'),
                                   (0x16, {0xc3c8}, 'op16@0xc3c8')):
        prev = collections.Counter(); feed = collections.Counter(); n = 0
        for i in range(EXT[k]):
            if op(ws[i]) == target and m1(ws[i]) in cellset:
                n += 1; j = i - 1
                while j >= 0 and op(ws[j]) == 0x00: j -= 1
                prev[f'op{op(ws[j]):02x}'] += 1
                for j2 in range(i - 1, max(-1, i - 9), -1):  # crosses ONE branch
                    if op(ws[j2]) in LD_OPS and rr(ws[j2]) == rr(ws[i]):
                        feed[f'op{op(ws[j2]):02x}[{m1(ws[j2]):#06x}]'] += 1; break
                    if op(ws[j2]) in (0x33,): break
        print(f'  {k:8s} {label:13s} n={n:2d} prev={dict(prev)} feeder={dict(feed)}')

# --- Q. gray-zone op census (0x17, 0x21-0x23) ---------------------------------
print('\n== Q. unused-op holes (identical ISA usage x3) ==')
for k in IMGS:
    ws = WS[k]
    c = collections.Counter(op(ws[i]) for i in range(EXT[k]))
    print(f'  {k}: op17={c.get(0x17,0)} op21={c.get(0x21,0)} op22={c.get(0x22,0)} op23={c.get(0x23,0)} op14={c.get(0x14,0)}')

# --- R. MAC-band + C-block lane-op sites --------------------------------------
print('\n== R. MAC band 0xc180-0xc1cf + C-block 0xc080-0xc0fc lane-op sites ==')
for k in IMGS:
    ws = WS[k]
    for lo, hi, tag in ((0xc180, 0xc1cf, 'MAC'), (0xc080, 0xc0fc, 'C-block')):
        rows = collections.Counter()
        for i in range(EXT[k]):
            o = op(ws[i])
            if 0x10 <= o <= 0x16 and lo <= m1(ws[i]) <= hi:
                rows[f'op{o:02x}@{m1(ws[i]):#06x}'] += 1
        print(f'  {k:8s} {tag:8s}: ' + ' '.join(f'{a}x{n}' for a, n in sorted(rows.items())))

