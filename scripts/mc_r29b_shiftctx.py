#!/usr/bin/env python3
# R29b — context adjudication for the LD-fed SHIFT_COMMAND replay cluster:
# (1) handler disasm window, (2) 0xc048 guard-sample provenance, (3) op26
# direction test, (4) mpc corpus hits, (5) vendor-header naming of cells.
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
WS = {k: load(p) for k, p in IMGS.items()}

NAMES = {}  # host-view cell -> name, from vendor headers
for hdr, base in (('external/vendor-regs/amrisc_regs.h', 0),):
    p = os.path.join(ROOT, hdr)
    if os.path.exists(p):
        for mm in re.finditer(r'#define\s+(\w+)\s+\(?\s*(0x[0-9a-fA-F]+)', open(p).read()):
            v = int(mm.group(2), 16)
            NAMES.setdefault(v, mm.group(1))
HEVC = os.path.join(ROOT, 'external/vendor-regs')
for f in os.listdir(HEVC) if os.path.isdir(HEVC) else []:
    if 'hevc' in f:
        for mm in re.finditer(r'#define\s+(HEVC_\w+)\s+\(?\s*(0x[0-9a-fA-F]+)', open(os.path.join(HEVC, f)).read()):
            v = int(mm.group(2), 16)
            if 0x3000 <= v <= 0x3500:  # word index band
                NAMES.setdefault(0xc000 + (v - 0x3000) * 4, mm.group(1))

def nm(addr):
    return NAMES.get(addr, NAMES.get((addr & ~3) + 0xc000 - 0xc000, NAMES.get(addr & ~3, '?')))

def show(k, lo, hi, label=''):
    ws = WS[k]
    print(f'  --- {k} {lo:#06x}-{hi:#06x} {label}')
    for j in range(lo, hi):
        w = ws[j]
        o = op(w)
        extra = ''
        if o in (0x30, 0x31):
            disp = imm(w) & 0x1fff
            if disp >= 0x1000: disp -= 0x2000
            extra = f' -> {j + disp:#06x}'
        print(f'  {j:#06x} op{o:02x} imm={imm(w):#06x} m1={m1(w):#06x} B={B(w)} r={rr(w)}{extra}')

print('== 1. LD-fed replay cluster (blob_12) ==')
show('blob_12', 0x0db0, 0x0e00, 'cluster head')
show('blob_12', 0x0e00, 0x0e35, 'cluster tail')

print('\n== 2. guard-sample provenance: what feeds r8 at the 0xc048 store (blob_12 0xf2a) ==')
show('blob_12', 0x0f00, 0x0f35, 'done-guard block')

print('\n== 3. op26/27 direction test: is r live-in (ST) or overwritten after (LD)? ==')
DEF = {0x19, 0x1a, 0x1b, 0x1e, 0x10, 0x08, 0x09, 0x0b, 0x0d, 0x0e}
for k in IMGS:
    ws = WS[k]
    for o in (0x26, 0x27):
        n = livein = liveout = 0
        for i in range(EXT[k]):
            if op(ws[i]) != o: continue
            n += 1; r = rr(ws[i])
            # live-in: some def-op of r within 6 words BEFORE (no boundary)
            for j in range(max(0, i - 6), i):
                if op(ws[j]) in DEF and rr(ws[j]) == r: livein += 1; break
            # live-out: r overwritten within 3 words AFTER
            for j in range(i + 1, min(EXT[k], i + 4)):
                if op(ws[j]) in DEF and rr(ws[j]) == r: liveout += 1; break
        print(f'  {k:8s} op{o:02x}: n={n} r-def-before={livein} r-redef-after={liveout}')

print('\n== 4. mpc corpus hits in replay cluster + guard block (blob_12) ==')
LOGDIRS = [os.path.expanduser(p) for p in
           ("~/hevc-runs", "~/hevc-unattended", os.path.join(ROOT, "testdata"),
            "~/.hermes/cache/scratch/hevc-re", "~/.hermes/cache/scratch/hevc-t69",
            "~/work-journals")]
mpc = collections.Counter()
for d in LOGDIRS:
    for f in glob.glob(os.path.join(d, "**"), recursive=True):
        if not os.path.isfile(f): continue
        try: txt = open(f, errors="ignore").read()
        except Exception: continue
        mpc.update(int(x, 16) for x in re.findall(r"mpc=([0-9a-f]{4,5})", txt))
print(f'  corpus: {sum(mpc.values())} samples, {len(mpc)} distinct')
for label, lo, hi in (("replay cluster 0x0dbe-0x0e2e", 0xdbe, 0xe2e),
                      ("done-guard block 0x0f17-0x0f2b", 0xf17, 0xf2b),
                      ("0xc048 writer sites band 0x0380-0x06c0", 0x380, 0x6c0)):
    hits = {v: c for v, c in mpc.items() if lo <= v <= hi}
    print(f'  {label}: hits={hits or "ZERO"}')

print('\n== 5. source-cell naming (host mirror view) ==')
for cell in (0xc054, 0xc067, 0xc109, 0xc048, 0xc039, 0xc0bc, 0xc0c8, 0xc028, 0xc3c9, 0xc347):
    host = cell + 0xc00 if cell <= 0xc214 else cell
    print(f'  mcu {cell:#06x} -> host {host:#06x} (word {(host-0xc000)//4+0x3000:#x}) name={nm(host)}')

print('\n== 6. r13/r12 live-in windows: scan past WAIT (registers survive RTI) ==')
# blob_12 site 0x0229 r13: find last r13 def scanning backward past WAIT/nops to block head
for k, site, reg in (('blob_12', 0x0229, 13), ('blob_12', 0x0f1d, 12), ('golden', 0x0236, 13), ('golden', 0x0f54, 12)):
    ws = WS[k]
    print(f'  {k} site {site:#06x} r{reg}: backward defs:')
    for j in range(site - 1, max(-1, site - 60), -1):
        w = ws[j]
        if op(w) in DEF and rr(w) == reg:
            print(f'    def {j:#06x} op{op(w):02x} imm={imm(w):#06x} m1={m1(w):#06x} B={B(w)}')
            break
        if op(w) in (0x30, 0x31):
            disp = imm(w) & 0x1fff
            if disp >= 0x1000: disp -= 0x2000
            print(f'    boundary {j:#06x} op{op(w):02x} -> {j+disp:#06x}')

print('\n== 7. who else reads/writes 0xc054/0xc067 (any op class) ==')
for k in IMGS:
    ws = WS[k]
    for cell in (0xc054, 0xc067):
        sites = [(i, op(ws[i])) for i in range(EXT[k]) if m1(ws[i]) == cell and op(ws[i]) not in (0,)]
        print(f'  {k} {cell:#06x}: {[(hex(i), f"op{o:02x}") for i, o in sites]}')
