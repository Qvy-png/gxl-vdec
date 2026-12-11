#!/usr/bin/env python3
# R27 (RE tick 31 deepening) — C-core identity dossier (R26 §6 designated residue:
# "C-core identity open"). The AMRISC debug band hosts a FULL twin core context
# (CSP/CPSR/CINT_VEC_BASE/CCPU_INTR_GRP/MSK/REQ/CPC_P/D/E/W/CINDEX0-7/CMIN/CMAX/
# CBREAK0-3/CDB/CSFTINT = host bytes 0xcc80-0xccfc = mcu DM 0xc080-0xc0fc).
# Vendor host (deccom.dis amhevc_stop @0xaf94 + load path @0xb380 + vdec_release
# @0x561c) writes MPSR=0 AND CPSR=0 together, never CPSR!=0. Question: is the C
# core the parser engine (the thing that freezes at the wall), and does the mcu
# boot/inspect it?
#   A. ISA gate x3 (critical rule)
#   B. full C-block site census x3 (ALL MMIO op classes, both views:
#      mcu DM 0xc080-0xc0ff + host mirror 0xcc80-0xccff), named per register
#   C. dataflow: ST feeders (LI const / LD source), LD consumers (branch/ST dest)
#   D. CPSR/MPSR write census: does the fw write CPSR (start C core)?
#   E. M-block comparison census (same window, M registers) for symmetry check
#   F. mpc corpus hits at/near C-block sites
#   G. vh265.c P_HEVC_*_C* / WRITE_VREG usage for the C block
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

# C-block register names (host word 0x3320-0x333f -> host byte 0xcc80-0xccfc,
# mcu DM byte = host byte - 0xc00)
C_NAMES = {}
_hdr = open(os.path.join(ROOT, 'external/vendor-regs/hevc_regs.h')).read()
for m in re.finditer(r'#define\s+(HEVC_(C\w+|M\w+|MPC_\w+))\s+0x(33[0-3][0-9a-f])\s*$', _hdr, re.M):
    w = int(m.group(3), 16); hb = w * 4
    C_NAMES.setdefault(hb, m.group(1))
def nm(b):
    if 0xcc80 <= b <= 0xccff: return C_NAMES.get(b, f'?host{b:#06x}')
    if 0xc080 <= b <= 0xc0ff: return C_NAMES.get(b + 0xc00, f'?dm{b:#06x}')
    return C_NAMES.get(b, '')

RD_OPS  = {0x18, 0x19, 0x1a, 0x1c, 0x1d, 0x1e, 0x1f, 0x20}   # reads + bit-test
WR_OPS  = set(range(0x24, 0x30))                              # writes (R22)
LANE_OPS = {0x10, 0x11, 0x12, 0x13, 0x15, 0x16}              # lane LD/ST (R25/R26)
MMIO_OPS = RD_OPS | WR_OPS | LANE_OPS
LD_LIKE = RD_OPS | {0x10}
ST_LIKE = WR_OPS | {0x11, 0x12, 0x13, 0x15, 0x16}
DEF_OPS = set(range(0x01, 0x10)) | RD_OPS | {0x10}
STOP_OPS = {0x30, 0x31, 0x33}

def in_cblock(b):
    return 0xc080 <= b <= 0xc0ff or 0xcc80 <= b <= 0xccff

# --- A. ISA gate -------------------------------------------------------------
print('== A. ISA gate ==')
WS = {}
for k, p in IMGS.items():
    ft = subprocess.run(['file', '-b', p], capture_output=True, text=True).stdout.strip()
    ws = load(p); WS[k] = ws
    bad = sum(1 for w in ws[:EXT[k]] if (w >> 28) & 0xf)
    print(f'  {k}: file={ft!r} words={EXT[k]} top4!=0={bad}')
    assert bad == 0, 'ISA gate FAIL — do not trust disassembly'

# --- B/C. C-block census + dataflow ------------------------------------------
print('\n== B/C. C-block sites (all MMIO classes, both views) + dataflow ==')
def feeder(k, i):
    """last definer of rr(ws[i]) before site i, branch-tolerant (crosses cond
    branches, stops at WAIT), returns description."""
    ws = WS[k]; r = rr(ws[i])
    for j in range(i - 1, max(-1, i - 25), -1):
        w = ws[j]
        if op(w) == 0x33: break
        if rr(w) == r and op(w) in DEF_OPS:
            if op(w) in {0x10} | RD_OPS:
                return f'op{op(w):02x}LD[{m1(w):#06x}]{nm(m1(w))}@{j:#x}'
            if op(w) == 0x01 and A13(w) == 0:  # LI-ish? keep generic
                pass
            return f'op{op(w):02x}@{j:#x}'
        if op(w) in (0x30, 0x31):  # cross branches once, keep scanning
            continue
    return 'none'
def consumer(k, i):
    ws = WS[k]; r = rr(ws[i])
    outs = []
    for j in range(i + 1, min(EXT[k], i + 25)):
        w = ws[j]
        if op(w) == 0x33: break
        if rr(w) == r:
            if op(w) in ST_LIKE: outs.append(f'op{op(w):02x}ST[{m1(w):#06x}]{nm(m1(w))}@{j:#x}')
            elif op(w) in (0x30, 0x31): outs.append(f'branch@{j:#x}')
            elif op(w) in WR_OPS: outs.append(f'op{op(w):02x}ST[{m1(w):#06x}]{nm(m1(w))}@{j:#x}')
            elif op(w) not in DEF_OPS: outs.append(f'op{op(w):02x}@{j:#x}')
        if op(w) in (0x20,) and rr(w) == r: outs.append(f'bittest@{j:#x}')
    return outs[:4]
CSITES = {}
KEY = {'HEVC_CPSR', 'HEVC_CINT_VEC_BASE', 'HEVC_CCPU_INTR_GRP', 'HEVC_CCPU_INTR_MSK',
       'HEVC_CCPU_INTR_REQ', 'HEVC_CPC_P', 'HEVC_CPC_D', 'HEVC_CPC_E', 'HEVC_CPC_W',
       'HEVC_CSP'}
for k in IMGS:
    ws = WS[k]; rows = []
    for i in range(EXT[k]):
        o = op(ws[i]); b = m1(ws[i])
        if o in MMIO_OPS and in_cblock(b):
            d = 'ST' if o in ST_LIKE else 'LD'
            rows.append((i, o, d, b, nm(b)))
    CSITES[k] = rows
    print(f'  -- {k}: {len(rows)} sites --')
    agg = collections.defaultdict(lambda: {'LD': [], 'ST': []})
    for (i, o, d, b, n) in rows:
        agg[n][d].append(i)
    for n in sorted(agg):
        a = agg[n]
        print(f'   {n:24s} LD={len(a["LD"]):3d} ST={len(a["ST"]):3d} '
              f'LDpcs={[hex(x) for x in a["LD"][:8]]} STpcs={[hex(x) for x in a["ST"][:8]]}')
    for (i, o, d, b, n) in rows:
        if n not in KEY: continue
        extra = f' feeder={feeder(k, i)}' if d == 'ST' else f' consumers={consumer(k, i)}'
        print(f'   * {i:#06x} op{o:02x} {d} {b:#06x} {n:22s} B={B(ws[i])} r={rr(ws[i]):#02x}{extra}')

# --- D. CPSR/MPSR write census ------------------------------------------------
print('\n== D. who writes CPSR/MPSR in fw (mcu DM 0xc084/0xc004 + host views) ==')
for k in IMGS:
    ws = WS[k]
    for tag, cells in (('CPSR', {0xc084, 0xcc84}), ('MPSR', {0xc004, 0xcc04}),
                       ('CINT_VEC_BASE', {0xc088, 0xcc88}), ('MINT_VEC_BASE', {0xc008, 0xcc08})):
        wr = [i for i in range(EXT[k]) if op(ws[i]) in ST_LIKE and m1(ws[i]) in cells]
        rd = [i for i in range(EXT[k]) if op(ws[i]) in LD_LIKE and m1(ws[i]) in cells]
        if wr or rd:
            print(f'  {k:8s} {tag:15s} WR={[(hex(i), f"op{op(ws[i]):02x}", feeder(k, i)) for i in wr] or "-"} RD={[(hex(i), f"op{op(ws[i]):02x}") for i in rd] or "-"}')

# --- E. M-block symmetry census -----------------------------------------------
print('\n== E. M-block (0xc000-0xc07c/0xcc00-0xcc7c) site counts per image ==')
for k in IMGS:
    ws = WS[k]
    cnt = collections.Counter()
    for i in range(EXT[k]):
        o = op(ws[i]); b = m1(ws[i])
        if o in MMIO_OPS and ((0xc000 <= b <= 0xc07c) or (0xcc00 <= b <= 0xcc7c)):
            cnt[nm(b) or f'{b:#06x}'] += 1
    print(f'  {k:8s}: ' + ' '.join(f'{a}x{n}' for a, n in sorted(cnt.items(), key=lambda x: -x[1])))

# --- F. mpc corpus hits --------------------------------------------------------
print('\n== F. mpc corpus near C-block sites ==')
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
print(f'  corpus total samples={sum(mpc.values())}')
for k in IMGS:
    hits = {hex(i): mpc.get(i, 0) for (i, o, d, b, n) in CSITES[k]}
    nz = {a: c for a, c in hits.items() if c}
    print(f'  {k:8s}: parks at C-block sites: {nz or "none"}')

# --- G. vh265.c C-block usage ---------------------------------------------------
print('\n== G. vh265.c / vendor host C-block references ==')
vh = open(os.path.expanduser('~/Code/amrisc-re/vh265.c'), errors='ignore').read()
for pat in ('CPSR', 'MPSR', 'CINT', 'CCPU', 'CPC_', 'CMIN', 'CMAX', 'CBREAK', 'CDB_', 'CSFTINT', '0xcc84', '0xcc88'):
    lines = [f'{n}:{l.strip()}' for n, l in enumerate(vh.splitlines(), 1) if pat in l]
    if lines: print(f'  {pat}: ' + ' | '.join(lines[:6]))
