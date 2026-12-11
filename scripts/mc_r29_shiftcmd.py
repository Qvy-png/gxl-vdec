#!/usr/bin/env python3
# R29 — complete the SHIFT_COMMAND (0xc438) op18 ST value audit: resolve the
# LD-fed stores' provenance (bit-20 check closure for H16) + exhaustive
# DECODE_SIZE (0xc35c) op18 scan (R28 §7 census-only residue).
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

# register-def classes (per R25/R26/R28 family map):
#  op19 LD word r<-[M1] | op1a LI r,imm | op1b OR r,imm<<16 | op1e LD byte-lane
#  ALU defs: 08,09,0b,0d,0e (r=dst). ST-class reads r, does not define it.
DEF_OPS = {0x19, 0x1a, 0x1b, 0x1e, 0x08, 0x09, 0x0b, 0x0d, 0x0e}
# lane ST ops that also define r? op10=LD-lane defines r (R25/R26)
DEF_OPS.add(0x10)
BOUND = {0x30, 0x31, 0x33, 0x01, 0x34}  # branch, WAIT, RTI, MSP — backward-scan stops

def trace_def(ws, i, reg, window=48):
    """Backward scan for last writer of `reg` before site i. Returns (kind, detail)."""
    for j in range(i - 1, max(-1, i - window), -1):
        w = ws[j]
        o = op(w)
        if o in BOUND:
            return ('live-in past %s@%#x' % (f'op{o:02x}', j), None)
        if o in DEF_OPS and rr(w) == reg:
            if o == 0x1a:
                return ('LI', (j, imm(w)))
            if o == 0x1b:
                return ('LUI|', (j, imm(w)))
            if o in (0x19, 0x1e, 0x10):
                return ('LD', (j, m1(w), o))
            return (f'ALU op{o:02x}', (j,))
    return ('scan-window-exhausted', None)

def composed(ws, i, reg, depth=0):
    """Try to compute the concrete value written by r at site i (LI/LUI combos/LD-of-LI)."""
    if depth > 3:
        return None
    kind, det = trace_def(ws, i, reg)
    if kind == 'LI':
        return det[1] & 0xffff
    if kind == 'LUI|':
        lo = composed(ws, det[0], reg, depth + 1)
        if lo is None:
            return None
        return ((det[1] << 16) | lo) & 0xffffffff
    if kind == 'LD':
        # value = whatever last ST'ed that cell — search forward is unbounded;
        # instead report the cell so caller can census cell writers.
        return ('cell', det[1])
    return None

print('== 1. op18 ST sites on SHIFT_COMMAND 0xc438/0xc439/0xc43a/0xc43b (all lanes) ==')
for k in IMGS:
    ws = WS[k]
    sites = [i for i in range(EXT[k]) if op(ws[i]) == 0x18 and m1(ws[i]) in (0xc438, 0xc439, 0xc43a, 0xc43b)]
    print(f'\n  {k}: {len(sites)} sites')
    for i in sites:
        w = ws[i]
        reg = rr(w)
        kind, det = trace_def(ws, i, reg)
        val = composed(ws, i, reg)
        # LI-composable exact value incl. preceding LUI
        desc = ''
        if isinstance(val, int):
            desc = f'value={val:#010x} bit20={"SET" if val & 0x100000 else "clear"}'
        elif isinstance(val, tuple):
            desc = f'LD-fed cell={val[1]:#06x}'
        else:
            desc = f'{kind} {det if det else ""}'
        print(f'   {i:#06x}: B={B(w)} r={reg} m1={m1(w):#06x} | def={desc}')

print('\n== 2. LD-fed provenance: for each LD-fed 0xc438 site, who writes the source cell? ==')
for k in IMGS:
    ws = WS[k]
    for i in range(EXT[k]):
        w = ws[i]
        if op(w) != 0x18 or m1(w) not in (0xc438, 0xc439, 0xc43a, 0xc43b):
            continue
        reg = rr(w)
        kind, det = trace_def(ws, i, reg)
        if kind != 'LD':
            continue
        cell = det[1]
        # find all writers of `cell` (ST-class: op18 word, 0x24-0x2f, op11/15/16 lane ST)
        WRITERS = {0x18} | set(range(0x24, 0x30)) | {0x11, 0x15, 0x16}
        writers = [j for j in range(EXT[k]) if op(ws[j]) in WRITERS and m1(ws[j]) == cell]
        print(f'  {k}: site {i:#06x} r{reg} <- LD[{cell:#06x}]@{det[0]:#x}; cell writers: {[hex(j) for j in writers] or "NONE (HW/latch source)"}')
        for j in writers:
            kk, dd = trace_def(ws, j, rr(ws[j]))
            vv = composed(ws, j, rr(ws[j]))
            if isinstance(vv, int):
                note = f'val={vv:#010x} bit20={"SET" if vv & 0x100000 else "clear"}'
            elif isinstance(vv, tuple):
                note = f'LD-fed cell={vv[1]:#06x}'
            else:
                note = f'{kk} {dd if dd else ""}'
            print(f'      writer {j:#06x}: op{op(ws[j]):02x} m1={m1(ws[j]):#06x} r={rr(ws[j])} | {note}')

print('\n== 3. live-in past boundary sites: dump +-6 window for manual read ==')
for k in IMGS:
    ws = WS[k]
    for i in range(EXT[k]):
        w = ws[i]
        if op(w) != 0x18 or m1(w) not in (0xc438, 0xc439, 0xc43a, 0xc43b):
            continue
        kind, det = trace_def(ws, i, rr(w))
        if kind.startswith('live-in') or kind == 'scan-window-exhausted':
            print(f'  {k} site {i:#06x} ({kind}):')
            for j in range(max(0, i - 8), min(EXT[k], i + 2)):
                ww = ws[j]
                print(f'    {j:#06x} op{op(ww):02x} imm={imm(ww):#06x} m1={m1(ww):#06x} B={B(ww)} r={rr(ww)}'
                      + ('   <== ST' if j == i else ''))

print('\n== 4. exhaustive DECODE_SIZE 0xc35c op18 scan (R28 §7 residue) ==')
for k in IMGS:
    ws = WS[k]
    hits = [i for i in range(EXT[k]) if op(ws[i]) == 0x18 and m1(ws[i]) == 0xc35c]
    print(f'  {k}: op18 ST 0xc35c sites = {[hex(h) for h in hits] or "ZERO"}')

print('\n== 5. bit-20 sweep over ALL op18 ST sites to 0xc438 (any lane, any provenance) ==')
for k in IMGS:
    ws = WS[k]
    n_set = n_clear = n_unknown = 0
    for i in range(EXT[k]):
        w = ws[i]
        if op(w) != 0x18 or m1(w) not in (0xc438, 0xc439, 0xc43a, 0xc43b):
            continue
        val = composed(ws, i, rr(w))
        if isinstance(val, int):
            if val & 0x100000: n_set += 1; print(f'  {k}: BIT20-SET at {i:#06x} val={val:#x}')
            else: n_clear += 1
        else:
            n_unknown += 1
    print(f'  {k}: LI-composable bit20-clear={n_clear} bit20-SET={n_set} provenance-open={n_unknown}')
