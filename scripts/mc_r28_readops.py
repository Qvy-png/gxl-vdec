#!/usr/bin/env python3
# R28 (RE tick 32 deepening) — read-class opcode family 0x18-0x20 full census
# (closes R26 §6 residue "op1a/1c/1d/1e read variants" + completes the opcode
# usage map: writes 0x24-0x2f done R22, lane ops 0x10-0x16 done R25/R26).
#   A. ISA gate x3 (critical rule: file(1) + top4==0 before any disassembly)
#   B. full opcode histogram x3 (which of 0x00-0x3f are used at all)
#   C. per-op census 0x18-0x20 x3: n, distinct M1 cells, top cells (named),
#      B distribution, bit15 count, r usage
#   D. band usage per op: mcu-debug 0xc000-0xc214 | shared 0xc300-0xc4ff |
#      engine 0xd000-0xdfff | DMEM 0xe000-0x13fff | other
#   E. direction test per op: r live-OUT (read: feeds later ST/branch/ALU use)
#      vs r live-IN (store/test: defined before) — proven classes only
#   F. anchor checks: DEC_STATUS read op (blob_12 0x2f/0x62), mpc read site,
#      op19@0xcd40 host-view (R26), op1e feeders of op15 samples (R20/R26)
#   G. B-field semantics: bit-index class (B spans >3) vs lane class (B<=3)
#   H. cross-image per-op counts + v0.4 relocation sanity
#   I. corpus mpc hits at cold-op sites (0x1a/1b/1c/1d) — live or cold?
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
        hb = w * 4
        names.setdefault(hb, m.group(1))
        if 0xcc00 <= hb < 0xce15:
            names.setdefault(hb - 0xc00, m.group(1) + '(host)')
    return names
NAMES = build_names()
def nm(b): return NAMES.get(b, '')

# --- A. ISA gate --------------------------------------------------------------
print('== A. ISA gate ==')
WS = {}
for k, p in IMGS.items():
    ft = subprocess.run(['file', '-b', p], capture_output=True, text=True).stdout.strip()
    ws = load(p); WS[k] = ws
    bad = sum(1 for w in ws[:EXT[k]] if (w >> 28) & 0xf)
    print(f'  {k}: file={ft!r} top4!=0 words={bad}')
    assert bad == 0, 'ISA gate FAIL — do not trust disassembly'

# --- B. full opcode histogram -------------------------------------------------
print('\n== B. full opcode histogram (used ops x3) ==')
for k in IMGS:
    c = collections.Counter(op(WS[k][i]) for i in range(EXT[k]))
    print(f'  {k}: ' + ' '.join(f'{o:02x}:{c[o]}' for o in sorted(c)))

# --- C. per-op census 0x18-0x20 -----------------------------------------------
print('\n== C. ops 0x18-0x20 census (M1 byte = 0xc000+(imm&0x7fff)) ==')
CENS = {}
for k in IMGS:
    ws = WS[k]
    print(f'  -- {k} --')
    for o in range(0x18, 0x21):
        sites = [i for i in range(EXT[k]) if op(ws[i]) == o]
        CENS[(k, o)] = sites
        if not sites:
            print(f'   op{o:02x}: 0')
            continue
        cells = collections.Counter(m1(ws[i]) for i in sites)
        bs = collections.Counter(B(ws[i]) for i in sites)
        hi = [f'{i:#x}' for i in sites if bit15(ws[i])]
        top = []
        for c, n in cells.most_common(5):
            top.append(f'{c:#06x}{("/"+nm(c)) if nm(c) else ""}x{n}')
        print(f'   op{o:02x}: n={len(sites):3d} distinct={len(cells):2d} '
              f'Bmax={max(bs)} bit15={len(hi)} top={top}')

# --- D. band usage ------------------------------------------------------------
print('\n== D. band usage per op (n sites in band) ==')
def band(b):
    if 0xc000 <= b <= 0xc214: return 'mcu-dbg'
    if 0xc300 <= b <= 0xc4ff: return 'shared'
    if 0xd000 <= b <= 0xdfff: return 'engine'
    if 0xe000 <= b <= 0x13fff: return 'DMEM'
    return 'other'
for k in IMGS:
    ws = WS[k]
    for o in range(0x18, 0x21):
        sites = CENS[(k, o)]
        if not sites: continue
        bb = collections.Counter(band(m1(ws[i])) for i in sites)
        print(f'  {k:8s} op{o:02x}: ' + ' '.join(f'{a}:{n}' for a, n in sorted(bb.items())))

# --- E. direction test --------------------------------------------------------
print('\n== E. direction test (proven classes only; window 12, stop at branch/WAIT) ==')
# proven DEFINERS of r (read the value INTO r): lane LD 0x10, read-class 0x18-0x1f,
# ALU 0x01-0x0f (excl 0x00 nop); proven CONSUMERS (take value FROM r): lane ST
# 0x11/0x15/0x16, write-class 0x24-0x2f, branches 0x30 (flag only — excluded).
PROV_DEF = set(range(0x01, 0x10)) | {0x10} | set(range(0x18, 0x20))
PROV_USE = {0x11, 0x15, 0x16} | set(range(0x24, 0x30))
STOP = {0x30, 0x31, 0x33}
for k in IMGS:
    ws = WS[k]
    for o in range(0x18, 0x21):
        sites = CENS[(k, o)]
        if not sites: continue
        before = collections.Counter(); after = collections.Counter()
        for i in sites:
            r = rr(ws[i])
            hit = 'none'
            for j in range(i - 1, max(-1, i - 13), -1):
                w = ws[j]
                if op(w) in STOP: hit = 'stop'; break
                if rr(w) == r and op(w) in PROV_DEF: hit = 'def-before'; break
                if rr(w) == r and op(w) in PROV_USE: hit = 'use-before'; break
            before[hit] += 1
            hit = 'none'
            for j in range(i + 1, min(EXT[k], i + 13)):
                w = ws[j]
                if op(w) in STOP: hit = 'stop'; break
                if rr(w) == r and op(w) in PROV_USE: hit = 'use-after'; break
                if rr(w) == r and op(w) in PROV_DEF: hit = 'def-after'; break
            after[hit] += 1
        print(f'  {k:8s} op{o:02x}: n={len(sites):3d} before={dict(before)} after={dict(after)}')

# --- F. anchors ----------------------------------------------------------------
print('\n== F. anchor checks ==')
wsb = WS['blob_12']
for tag, k, i in (('blob_12 phase-1 DEC_STATUS LD', 'blob_12', 0x2f),
                  ('blob_12 phase-2 head LD', 'blob_12', 0x62),
                  ('golden dispatch head LD', 'golden', 0x3c)):
    w = WS[k][i]
    print(f'  {tag}: {i:#06x} op{op(w):02x} imm={imm(w):#06x} m1={m1(w):#06x} {nm(m1(w))} B={B(w)} r={rr(w)}')
# who reads mpc (MPC_P mcu view 0xc018) and INTR_REQ (0xc014)?
for k in IMGS:
    ws = WS[k]
    rd = [(hex(i), f'op{op(ws[i]):02x}') for i in range(EXT[k])
          if op(ws[i]) in set(range(0x18, 0x21)) and m1(ws[i]) in (0xc014, 0xc018, 0xc010)]
    print(f'  {k}: reads of 0xc010/14/18 (INTR_MSK/REQ/MPC_P): {rd}')
# op19@0xcd40 host-view anchor (R26 §4)
for k in IMGS:
    ws = WS[k]
    s = [(hex(i), f'op{op(ws[i]):02x}') for i in range(EXT[k])
         if op(ws[i]) in set(range(0x18, 0x21)) and m1(ws[i]) == 0xcd40]
    print(f'  {k}: word-class touches 0xcd40 (LMEM_DMA_CTRL host-view): {s}')
# op1e feeders of op15 samples (R20 §4 / R26 §3)
for k in IMGS:
    ws = WS[k]
    feed = collections.Counter()
    for i in range(EXT[k]):
        if op(ws[i]) == 0x15 and m1(ws[i]) == 0xc1cc:
            r = rr(ws[i])
            for j in range(i - 1, max(-1, i - 9), -1):
                if op(ws[j]) in set(range(0x18, 0x20)) and rr(ws[j]) == r:
                    feed[f'op{op(ws[j]):02x}[{m1(ws[j]):#06x}]'] += 1; break
                if op(ws[j]) == 0x33: break
    print(f'  {k}: op15@0xc1cc feeders: {dict(feed)}')

# --- G. B-field semantics -------------------------------------------------------
print('\n== G. B distribution per op (bit-index vs lane) ==')
for k in IMGS:
    ws = WS[k]
    for o in range(0x18, 0x21):
        sites = CENS[(k, o)]
        if not sites: continue
        bs = collections.Counter(B(ws[i]) for i in sites)
        print(f'  {k:8s} op{o:02x}: B={dict(sorted(bs.items()))}')

# --- H. cross-image per-op counts -----------------------------------------------
print('\n== H. per-op counts golden/blob_12/v0.4 ==')
for o in range(0x18, 0x21):
    print(f'  op{o:02x}: ' + ' / '.join(str(len(CENS[(k, o)])) for k in IMGS))

# --- I. cold-op corpus check ------------------------------------------------------
print('\n== I. corpus mpc hits at 0x1a/1b/1c/1d sites (blob_12) ==')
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
print(f'  corpus mpc samples: {sum(mpc.values())}')
for o in (0x1a, 0x1b, 0x1c, 0x1d):
    sites = CENS[('blob_12', o)]
    hits = {hex(i): mpc.get(i, 0) + mpc.get(i + 1, 0) + mpc.get(i - 1, 0) for i in sites}
    print(f'  op{o:02x}: sites={[hex(i) for i in sites]} hits={hits if sites else "-"}')

# --- J. unknown-op site contexts (0x1a/1c/1d if any) ------------------------------
print('\n== J. context dump for 0x1a/0x1c/0x1d sites (blob_12, +-3 words) ==')
for o in (0x1a, 0x1c, 0x1d):
    for i in CENS[('blob_12', o)]:
        print(f'  -- op1a/1c/1d site {i:#06x} --')
        for j in range(max(0, i - 3), min(EXT['blob_12'], i + 4)):
            w = wsb[j]
            mark = '>>' if j == i else '  '
            print(f'   {mark} {j:#06x} op{op(w):02x} imm={imm(w):#06x} m1={m1(w):#06x} '
                  f'{nm(m1(w))} B={B(w)} r={rr(w)}')
