#!/usr/bin/env python3
# R30 (RE entry 34 deepening) — ISA micro-residue sweep #2
# Closes carried residues: R28 §7 (op1c-vs-op1d polarity, op32 singleton,
# op1f@MSP boot), R18 §7 (op29 operand class @ blob_12 arm 0x64),
# R22 §6 (op24/25 bit15 mode semantics), R26 §6 (op12@0x71 r21 direction),
# R29 §6 (op1e/op10 B-lane encoding).
#   A. ISA gate x3 (file(1) + top4==0 + md5)
#   B. op1c/op1d polarity adjudication: imm vocab, bracket pairing, WAIT-relative
#      position, boot order, enclosed-region content
#   C. op32 singleton: locate + context
#   D. op1f boot-region sites: locate + context
#   E. op29 operand class @ blob_12 arm 0x64: feeder trace
#   F. op24/25 bit15 mode: band/cell split + readback-adjacency (strobe) test
#   G. op12@0x71 (v0.4) r21 direction: context
#   H. op1e/op10 B-lane encoding: B vs cell-lane correlation
# workstation-only; no board access; no board state touched.
import struct, os, subprocess, collections, hashlib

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
def is_wait(w): return op(w) == 0x33 and (w & 0x03ffffff) == 0
def is_rti(w):  return op(w) == 0x01 and (w & 0x03ffffff) == 0
def band(b):
    if 0xc000 <= b <= 0xc214: return 'mcu-dbg'
    if 0xc300 <= b <= 0xc4ff: return 'shared'
    if 0xd000 <= b <= 0xdfff: return 'engine'
    if 0xe000 <= b <= 0x13fff: return 'DMEM'
    return 'other'

def wname(o, x):
    """compact word render"""
    return f'{o:02x} i={imm(x):#06x} B={B(x)} r={rr(x)}'

# --- A. ISA gate ---------------------------------------------------------------
print('== A. ISA gate ==')
WS = {}
for k, p in IMGS.items():
    ft = subprocess.run(['file', '-b', p], capture_output=True, text=True).stdout.strip()
    md5 = hashlib.md5(open(p, 'rb').read()).hexdigest()
    ws = load(p); WS[k] = ws
    bad = sum(1 for w in ws[:EXT[k]] if (w >> 28) & 0xf)
    print(f'  {k}: file={ft!r} md5={md5} top4!=0={bad}')
    assert bad == 0, 'ISA gate FAIL — do not trust disassembly'

# --- B. op1c/op1d polarity -------------------------------------------------------
print('\n== B. op1c/op1d IRQ-control polarity adjudication ==')
for k in IMGS:
    ws = WS[k]
    sites = {o: [(i, imm(ws[i])) for i in range(EXT[k]) if op(ws[i]) == o]
             for o in (0x1c, 0x1d, 0x38, 0x3c)}
    print(f'  -- {k} --')
    for o in (0x1c, 0x1d, 0x38, 0x3c):
        ids = collections.Counter(i2 for _, i2 in sites[o])
        print(f'   op{o:02x}: n={len(sites[o]):2d} ids=' +
              ' '.join(f'{i:#x}:{n}' for i, n in sorted(ids.items())))
    # boot order: first WAIT position, IRQ ops before it
    first_wait = next((i for i in range(EXT[k]) if is_wait(ws[i])), None)
    pre = [(i, op(ws[i]), imm(ws[i])) for i in range(0, (first_wait or 0x40))
           if op(ws[i]) in (0x1c, 0x1d, 0x38, 0x3c)]
    print(f'   first WAIT @ {first_wait:#x}' if first_wait else '   no WAIT')
    print(f'   IRQ-ops before first WAIT: ' +
          ' '.join(f'{i:#x}:op{o:02x}(id={v:#x})' for i, o, v in pre))
    # bracket pairing: for each op1c, next op1d with same id within 80 words
    pairs, unpaired = [], []
    for pc, idc in sites[0x1c]:
        nxt = [(pd, idd) for pd, idd in sites[0x1d] if idd == idc and 0 < pd - pc <= 80]
        if nxt:
            pd = min(nxt)[0]
            mid = ws[pc + 1:pd]
            nwait = sum(1 for w in mid if is_wait(w))
            # DEC_STATUS (0xc300 word) writes inside?
            dst = sum(1 for w in mid if op(w) in range(0x24, 0x30) and m1(w) in (0xc300, 0x8300))
            pairs.append((pc, pd, idc, pd - pc, nwait, dst))
        else:
            unpaired.append((pc, idc))
    print(f'   op1c->op1d same-id pairs<=80w: {len(pairs)}  unpaired 1c: {len(unpaired)}')
    for pc, pd, idc, d, nwait, dst in pairs[:12]:
        print(f'    pair id={idc:#x} {pc:#x}->{pd:#x} dist={d} WAITs_inside={nwait} DECST_WR_inside={dst}')
    if unpaired:
        print('    unpaired op1c: ' + ' '.join(f'{pc:#x}(id={i:#x})' for pc, i in unpaired[:10]))
    # reverse brackets: op1d followed by op1c same id
    rpairs = []
    for pd, idd in sites[0x1d]:
        nxt = [(pc2, _) for pc2, _ in sites[0x1c] if _ == idd and 0 < pc2 - pd <= 80]
        if nxt: rpairs.append((pd, min(nxt)[0], idd))
    print(f'   op1d->op1c same-id pairs<=80w: {len(rpairs)}' +
          (' e.g. ' + ', '.join(f'{a:#x}->{b:#x}(id={i:#x})' for a, b, i in rpairs[:6]) if rpairs else ''))
    # op38/op3c pairing + relation to 1c/1d
    p38 = [(i, v) for i, v in sites[0x38]]
    p3c = [(i, v) for i, v in sites[0x3c]]
    adj = sum(1 for i, v in p38 if any(j - i in (1, 2, 3) for j, _ in p3c))
    print(f'   op38 n={len(p38)} op3c n={len(p3c)} op38->op3c within 3w: {adj}')
    # what sits between each op38 and its op3c (the awaited service)
    for i, v in p38[:6]:
        nxtc = [j for j, vv in p3c if vv == v and j > i]
        if nxtc:
            j = nxtc[0]
            ops_mid = collections.Counter(op(w) for w in ws[i + 1:j])
            print(f'    op38 id={v:#x} @{i:#x} -> op3c @{j:#x} ({j-i-1}w) ops=' +
                  ' '.join(f'{o:02x}:{n}' for o, n in sorted(ops_mid.items())))

# --- C. op32 singleton -----------------------------------------------------------
print('\n== C. op32 sites ==')
for k in IMGS:
    ws = WS[k]
    sites = [i for i in range(EXT[k]) if op(ws[i]) == 0x32]
    for s in sites:
        ctx = ' | '.join(f'{i:#x}:{wname(op(ws[i]), ws[i])}' for i in range(max(0, s - 4), min(EXT[k], s + 5)))
        print(f'  {k}: @{s:#x} word={ws[s]:#09x} imm={imm(ws[s]):#x} B={B(ws[s])} r={rr(ws[s])}')
        print(f'    ctx: {ctx}')

# --- D. op1f boot-region anomaly -------------------------------------------------
print('\n== D. op1f sites in boot region (first 0x40) ==')
for k in IMGS:
    ws = WS[k]
    sites = [i for i in range(min(0x40, EXT[k])) if op(ws[i]) == 0x1f]
    for s in sites:
        ctx = ' | '.join(f'{i:#x}:{wname(op(ws[i]), ws[i])}' for i in range(max(0, s - 3), min(EXT[k], s + 4)))
        print(f'  {k}: @{s:#x} m1={m1(ws[s]):#06x} B={B(ws[s])} ctx: {ctx}')

# --- E. op29 operand class @ blob_12 arm 0x64 ------------------------------------
print('\n== E. blob_12 arm 0x64 op29 feeder trace ==')
ws = WS['blob_12']
for i in range(0x60, 0x72):
    print(f'  {i:#04x}: {ws[i]:#09x}  {wname(op(ws[i]), ws[i])}')
# find op29 in the arm, trace feeder of its r operand backward
arm29 = [i for i in range(0x60, 0x72) if op(ws[i]) == 0x29]
for s in arm29:
    r = rr(ws[s])
    # backward: last def of r (ops 0x10, 0x18-0x1f read-class, ALU 0x01-0x0f) within 40w
    for j in range(s - 1, max(0, s - 40), -1):
        o = op(ws[j])
        if rr(ws[j]) == r and (o in range(0x01, 0x10) or o in range(0x18, 0x20) or o == 0x10):
            print(f'  op29@{s:#x} r{r} fed by op{o:02x}@{j:#x} ({wname(o, ws[j])})')
            break
    else:
        print(f'  op29@{s:#x} r{r}: no local def within 40w (live-in from boot/reset)')

# --- F. op24/25 bit15 mode semantics ----------------------------------------------
print('\n== F. op24/25 bit15 split (window-select vs strobe) ==')
for k in IMGS:
    ws = WS[k]
    for o in (0x24, 0x25):
        sites = [i for i in range(EXT[k]) if op(ws[i]) == o]
        hi = [i for i in sites if bit15(ws[i])]
        lo = [i for i in sites if not bit15(ws[i])]
        bh = collections.Counter(band(m1(ws[i])) for i in hi)
        bl = collections.Counter(band(m1(ws[i])) for i in lo)
        ch = collections.Counter(m1(ws[i]) for i in hi)
        cl = collections.Counter(m1(ws[i]) for i in lo)
        overlap = set(ch) & set(cl)
        # strobe test: bit15-set site followed within 6w by a read-class LD of same cell
        ld_ops = set(range(0x18, 0x20)) | {0x10}
        strobe = sum(1 for i in hi if any(op(ws[j]) in ld_ops and m1(ws[j]) == m1(ws[i])
                                          for j in range(i + 1, min(EXT[k], i + 7))))
        print(f'  {k} op{o:02x}: n={len(sites)} bit15={len(hi)} bit15=0={len(lo)}')
        print(f'    bands bit15-set: {dict(bh)} | bit15-clear: {dict(bl)}')
        print(f'    cell overlap set/clear: {len(overlap)}' +
              (' top=' + str([f'{c:#x}x{n}' for c, n in ch.most_common(3)]) if hi else ''))
        print(f'    readback-within-6w of bit15-set sites: {strobe}/{len(hi)}')

# --- G. op12@0x71 (v0.4) r21 direction --------------------------------------------
print('\n== G. v0.4 op12@0x71 context ==')
ws = WS['v0.4']
for i in range(0x6b, 0x7a):
    print(f'  {i:#04x}: {ws[i]:#09x}  {wname(op(ws[i]), ws[i])}')

# --- H. op1e/op10 B-lane encoding ---------------------------------------------------
print('\n== H. op1e/op10 B vs cell-lane correlation ==')
for k in IMGS:
    ws = WS[k]
    for o in (0x1e, 0x10):
        sites = [i for i in range(EXT[k]) if op(ws[i]) == o]
        if not sites: continue
        tab = collections.Counter((B(ws[i]), m1(ws[i]) & 3) for i in sites)
        bs = collections.Counter(B(ws[i]) for i in sites)
        print(f'  {k} op{o:02x}: n={len(sites)} B-dist={dict(sorted(bs.items()))}')
        print(f'    (B, cell&3) top: ' + ', '.join(f'({b:#x},{l})x{n}' for (b, l), n in tab.most_common(6)))
print('\nDONE')
