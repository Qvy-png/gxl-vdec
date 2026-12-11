#!/usr/bin/env python3
# R32 — parser-core window (0xc400-0xc4ff) full access census + TXHD naming.
# Sharpens H15 (the never-sampled tracer target set): per-register semantics =
# who reads/writes, does the read feed a branch (gate) or a store (shuttle),
# LI-composable ST values decoded against the TXHD field map, and runtime-hot
# vs cold classification via the board mpc corpus.
import struct, os, re, glob, collections, hashlib

ROOT = os.path.expanduser('~/Code/meson-vdec-hevc')
IMGS = {
 'golden':  os.path.expanduser('~/Code/amrisc-re/gxl_hevc.bin'),
 'blob_12': os.path.expanduser('~/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin'),
 'v0.4':    os.path.join(ROOT, 'fw/gxl_hevc_v0.4_2025.bin'),
}
EXT = {'golden': 4096, 'blob_12': 4096, 'v0.4': 0x10d7}
MD5_PINS = {'golden': '3a18630b', 'blob_12': '7add9348', 'v0.4': 'e6d0e1ae'}

def op(x):  return (x >> 22) & 0x3f
def B(x):   return (x >> 5) & 0xf
def rr(x):  return x & 0x1f
def imm(x): return (x >> 6) & 0xffff
def m1(x):  return 0xc000 + (imm(x) & 0x7fff)

print('== 0. ISA gate ==')
WS = {}
for k, p in IMGS.items():
    raw = open(p, 'rb').read()
    md5 = hashlib.md5(raw).hexdigest()
    ws = [struct.unpack_from('<I', raw, i)[0] for i in range(0, len(raw), 4)]
    bad = sum(1 for w in ws[:EXT[k]] if (w >> 28) != 0)
    ok = md5.startswith(MD5_PINS[k]) and bad == 0
    print(f'  {k}: md5={md5[:8]} top4!=0 words in extent: {bad} -> {"PASS" if ok else "FAIL"}')
    if not ok:
        raise SystemExit('ISA gate failed — abort (do not trust census)')
    WS[k] = [w & 0x0fffffff for w in ws]

# ---- naming: GXL hevc_regs.h word index -> name; TXHD word -> bitfields ----
gxl = {}
for line in open(os.path.join(ROOT, 'external/vendor-regs/hevc_regs.h')):
    m = re.match(r'#define\s+(HEVC_\w+)\s+0x([0-9a-fA-F]+)\s*$', line.strip())
    if m:
        gxl[int(m.group(2), 16)] = m.group(1)
txhd = collections.defaultdict(list)
pend = []
for line in open(os.path.join(ROOT, 'external/vendor-regs/secure_apb-hevc-txhd.h')):
    s = line.strip()
    m = re.match(r'//\s*\[(\d+)(?::(\d+))?\]\s*-\s*(.+)', s)
    if m:
        hi = int(m.group(1)); lo = int(m.group(2)) if m.group(2) else hi
        pend.append((hi, lo, m.group(3).strip()))
        continue
    m = re.match(r'#define\s+\w+\s+\(\(0x([0-9a-fA-F]+)\s*<<\s*2\)', s)
    if m:
        txhd[int(m.group(1), 16)] = pend
        pend = []
    elif s.startswith('#define'):
        pend = []

def regname(byte):
    w = byte >> 2
    n = gxl.get(w)
    if n: return n
    return f'UNNAMED_0x{w:04x}' + ('(TXHD)' if w in txhd else '')

# ---- runtime mpc corpus (same loader + dirs as R16) ----
print('\n== 1. runtime mpc corpus ==')
mpc = collections.Counter()
nfiles = 0
for d in ("~/hevc-runs", "~/hevc-unattended", os.path.join(ROOT, "testdata"),
          "~/.hermes/cache/scratch/hevc-re", "~/.hermes/cache/scratch/hevc-t69",
          "~/work-journals"):
    d = os.path.expanduser(d)
    if not os.path.isdir(d): continue
    for f in glob.glob(os.path.join(d, "**"), recursive=True):
        if not os.path.isfile(f) or os.path.getsize(f) > 40_000_000: continue
        try: txt = open(f, errors='ignore').read()
        except Exception: continue
        a = re.findall(r"mpc=([0-9a-f]{4,5})", txt)
        if a:
            nfiles += 1
            mpc.update(int(x, 16) for x in a)
OBS = set(mpc)
print(f'  {sum(mpc.values())} samples, {len(OBS)} distinct pcs, {nfiles} files')
def hot(pc, win=2):
    return any((pc + d) in OBS for d in range(-win, win + 1))

# opcode classes (per R25/R26/R28/R30 pinned semantics)
LD_WORD, ST_WORD = 0x19, 0x18
LD_LANE, ST_LANE = 0x1e, 0x11
LD_BANK, ST_BANK = 0x10, 0x0b if False else 0x11
TEST_OPS  = {0x20, 0x1f}
READ_OPS  = {0x19, 0x1e, 0x10}          # value reads
WRITE_OPS = {0x18, 0x11, 0x12, 0x13, 0x15, 0x16} | set(range(0x24, 0x30))
DEF_OPS   = {0x19, 0x1a, 0x1b, 0x1e, 0x08, 0x09, 0x0b, 0x0d, 0x0e, 0x10}
ALU_OPS   = {0x08, 0x09, 0x0b, 0x0d, 0x0e}
BOUND     = {0x30, 0x31, 0x33, 0x01, 0x34}

def is_wait(w): return op(w) == 0x33 and imm(w) == 0 and B(w) == 0
def is_rti(w):  return op(w) == 0x01 and imm(w) == 0 and B(w) == 0

def trace_def(ws, i, reg, window=48):
    for j in range(i - 1, max(-1, i - window), -1):
        w = ws[j]; o = op(w)
        if o in BOUND and not (o == 0x33 and not is_wait(w)): return ('live-in', None)
        if o in DEF_OPS and rr(w) == reg:
            if o == 0x1a: return ('LI', imm(w))
            if o == 0x1b: return ('LUI|', imm(w))
            if o in (0x19, 0x1e, 0x10): return ('LD', m1(w))
            return ('ALU', o)
    return ('exhausted', None)

def classify_read(ws, i):
    """Forward-scan from an LD site: gate (feeds branch), shuttle (stored), snapshot, discard."""
    r = rr(ws[i])
    alu_since = False
    for j in range(i + 1, min(len(ws), i + 24)):
        w = ws[j]; o = op(w)
        if o == 0x30 and alu_since: return 'GATE->branch'
        if o == 0x30: return 'branch-near'
        if o in WRITE_OPS and rr(w) == r: return f'SHUTTLE->ST[{m1(w):#x}]'
        if o in ALU_OPS and rr(w) == r: alu_since = True
        if o in DEF_OPS and rr(w) == r and o not in (0x19, 0x1e, 0x10): pass
        if is_wait(w): return 'pre-WAIT snapshot'
        if o in (0x19, 0x1e, 0x10) and rr(w) == r: return 'overwritten (discard?)'
        if o in (0x31, 0x34) or is_rti(w): return 'exhausted'
    return 'exhausted'

# ---- full census of the 0xc400-0xc4ff window ----
print('\n== 2. per-register census, window 0xc400-0xc4ff (word 0x3100-0x313f) ==')
LO, HI = 0xc400, 0xc500
# MMIO-address-carrying ops ONLY (branch/ALU/LI/IRQ/MSP imms are not addresses)
MMIO_OPS = TEST_OPS | {0x19, 0x1e, 0x10, 0x18, 0x11, 0x12, 0x13, 0x15, 0x16} | set(range(0x24, 0x30))
per = {k: collections.defaultdict(lambda: collections.Counter()) for k in IMGS}
sites = {k: [] for k in IMGS}
for k in IMGS:
    for i in range(EXT[k]):
        w = WS[k][i]; o = op(w)
        if o not in MMIO_OPS: continue
        a = m1(w)
        if not (LO <= a < HI): continue
        if o in TEST_OPS: cls = 'TEST'
        elif o == 0x19: cls = 'LDw'
        elif o == 0x1e: cls = 'LDb'
        elif o == 0x10: cls = 'LDr'
        elif o == 0x18: cls = 'STw'
        elif o in (0x11, 0x12, 0x13, 0x15, 0x16): cls = f'STl{o:02x}'
        else: cls = f'ST{o:02x}'
        per[k][(a >> 2, a & 3)][cls] += 1
        sites[k].append((i, cls, a, w))

regs = sorted({w for k in IMGS for (w, _) in per[k]})
print(f'  words touched: {len(regs)}')
hdr = f"  {'word':6} {'name':26} " + ' '.join(f'{k:>22}' for k in IMGS)
print(hdr)
for w in regs:
    row = f'  0x{w:04x} {regname(w*4):26} '
    for k in IMGS:
        c = collections.Counter()
        for (ww, lane), v in per[k].items():
            if ww == w: c.update(v)
        s = ','.join(f'{a}{b}' for a, b in sorted(c.items()))
        row += f' {s[:22]:>22}'
    print(row)

# ---- H15 target set detail ----
print('\n== 3. H15 target-set site detail (blob_12 = board fw; hot = mpc corpus ±2) ==')
H15 = {0xc434: 'SHIFT_BYTE_COUNT', 0xc438: 'SHIFT_COMMAND', 0xc43c: 'ELEMENT_RESULT',
       0xc444: 'SLICE_INFO', 0xc450: 'CMD_FETCH', 0xc454: 'CMD_STATUS',
       0xc458: 'LCU_INFO', 0xc45c: 'HEADER_INFO', 0xc460: 'RESULT_0', 0xc464: 'RESULT_1',
       0xc468: 'RESULT_2', 0xc46c: 'RESULT_3', 0xc478: 'CABAC_LEFT_INFO',
       0xc484: 'PARSER_INT_STATUS', 0xc498: 'QUANT_READ', 0xc4ac: 'MANUAL_CMD',
       0xc4b0: 'MEM_RD_ADDR', 0xc4b4: 'MEM_WR_ADDR', 0xc4b8: 'MEM_RW_DATA'}
for k in IMGS:
    print(f'  --- {k} ---')
    for (i, cls, a, w) in sites[k]:
        if (a >> 2) not in {h >> 2 for h in H15}: continue
        extra = ''
        if cls == 'STw':
            kind, det = trace_def(WS[k], i, rr(w))
            if kind == 'LI' and det is not None:
                val = det & 0xffff
                fs = []
                for hi, lo, name in txhd.get(a >> 2, []):
                    v = (val >> lo) & ((1 << (hi - lo + 1)) - 1)
                    if v: fs.append(f'{name}={v:#x}')
                extra = f' val={val:#06x} [{"; ".join(fs) if fs else "zero/undef"}]'
            else:
                extra = f' src={kind} {det if det else ""}'
        elif cls in ('LDw', 'LDb', 'LDr'):
            extra = ' -> ' + classify_read(WS[k], i)
        elif cls == 'TEST':
            extra = f' bit={8*(a&3)+ (B(w)&7)}' + (' INV' if B(w) & 8 else '')
        print(f'    pc=0x{i:04x} {cls:5} {a:#x} {H15.get(a>>2, regname(a))}{extra}  {"HOT" if hot(i) else "cold"}')

# ---- whole-window: which reads feed branches anywhere ----
print('\n== 4. GATE reads in window (read whose value conditions a branch), per image ==')
for k in IMGS:
    for (i, cls, a, w) in sites[k]:
        if cls in ('LDw', 'LDb', 'LDr'):
            c = classify_read(WS[k], i)
            if c.startswith('GATE') or c == 'branch-near':
                print(f'  {k} pc=0x{i:04x} {cls} {a:#x} {regname(a)} -> {c}  {"HOT" if hot(i) else "cold"}')

# ---- STw values across whole window (LI-composable), per image ----
print('\n== 5. STw LI-composable values across window ==')
for k in IMGS:
    vals = collections.Counter()
    for (i, cls, a, w) in sites[k]:
        if cls == 'STw':
            kind, det = trace_def(WS[k], i, rr(w))
            if kind == 'LI' and det is not None: vals[(a, det & 0xffff)] += 1
    for (a, v), n in sorted(vals.items()):
        print(f'  {k} {a:#x} {regname(a)} = {v:#06x} x{n}')
