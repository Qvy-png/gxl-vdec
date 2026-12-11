#!/usr/bin/env python3
# R22 (RE tick 26 deepening) — op24/25 staging encoding + DMEM cell map (R18 §7 residue).
# R9 §2 found the "data family" ops 0x24/0x25 (and 0x28 stash sites) write LOCAL cells
# (0x702/0xf02 WAIT_FLAG cache, 0xf849 VLD hot cell, 0xbf01/0x3e00/0x3e01 progress
# staging) but never decoded the encoding. This step:
#   A. ISA gate x3 (critical rule)
#   B. Full write-class census: per-op imm bit15 split x3 images
#   C. Model test: cell = imm & 0x7fff (bit15 = local-window flag) vs byte model
#   D. Cell producer/consumer map (LD->ST stash pairs, ST->LD readback pairs)
#   E. Hot-cell anatomy (0xf849 VLD cluster, 0x702/0xf02, 0x3e00/0x3e01, 0xbf01)
#   F. v0.4 delta census vs blob_12 (byte-parallel + new cells)
#   G. runtime mpc corpus hits in producer/consumer windows
# Fatbird-only; no board access. Harness reused from mc_r21_v04delta.py.
import struct, os, re, glob, subprocess, collections

ROOT = os.path.expanduser('~/Code/meson-vdec-hevc')
IMGS = {
 'golden':  os.path.expanduser('~/Code/amrisc-re/gxl_hevc.bin'),
 'blob_12': os.path.expanduser('~/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin'),
 'v0.4':    os.path.join(ROOT, 'fw/gxl_hevc_v0.4_2025.bin'),
}
EXTENT = {'golden': 4096, 'blob_12': 4096, 'v0.4': 0x10d7}
VREGS = os.path.join(ROOT, 'external/vendor-regs')
LOGDIRS = ["~/hevc-runs", "~/hevc-unattended", os.path.join(ROOT, "testdata"),
           "~/hevc-stage"]

def load_names():
    amr, hevc = {}, {}
    for line in open(os.path.join(VREGS, 'amrisc_regs.h')):
        m = re.match(r'#define\s+(\w+)\s+0x0*3([0-9a-fA-F]{2})\b', line.strip())
        if m: amr[int(m.group(2), 16) * 4] = m.group(1)
    for line in open(os.path.join(VREGS, 'hevc_regs.h')):
        m = re.match(r'#define\s+(HEVC_\w+)\s+0x3([0-9a-fA-F]{3})\b', line.strip())
        if m: hevc[int(m.group(2), 16) * 4] = m.group(1)
    def name_for(a):
        a &= 0x7fff
        if a in amr: return amr[a]
        if 0xc00 <= a <= 0xe14 and (a - 0xc00) in amr: return amr[a - 0xc00]
        return hevc.get(a)
    return {i: name_for(i) for i in range(0, 0x8000) if name_for(i)}
NAMES = load_names()

def load(p):
    raw = open(p, 'rb').read()
    return [struct.unpack_from('<I', raw, i)[0] & 0x0fffffff for i in range(0, len(raw), 4)]
W = {k: load(v) for k, v in IMGS.items()}
def op(x): return (x >> 22) & 0x3f
def A(x):  return (x >> 9) & 0x1fff
def B(x):  return (x >> 5) & 0xf
def r(x):  return x & 0x1f
def imm(x): return (x >> 6) & 0xffff
def byte_of(x): return 0xc000 + (imm(x) & 0x7fff)
def nm(x):
    a = imm(x) & 0x7fff
    return NAMES.get(a) or NAMES.get(a & ~3)
READS  = (0x18, 0x19, 0x1f, 0x20)
WRITES = tuple(range(0x24, 0x30))
def dis1(x, pc=None):
    o = op(x)
    if x == 0: return 'nop'
    if o == 0x01 and A(x) == B(x) == r(x) == 0: return 'RTI'
    if o == 0x33 and A(x) == B(x) == r(x) == 0: return 'WAIT'
    if o in (0x30, 0x31):
        d = (x >> 6) & 0x1fff
        d = d - 0x2000 if d & 0x1000 else d
        t = pc + d if pc is not None else None
        cc = (x >> 19) & 7
        return f"{'b' if o==0x31 else 'bif'} {t:#x} (d{d:+#x} cc{cc})" if t else f'br d{d:+#x}'
    if o == 0x1a: return f'LI r{r(x)}, {A(x):#x}'
    if o == 0x1e: return f'EXTR r{r(x)}, A{A(x):#x} B{B(x)}'
    if o == 0x34: return f'MSP r{r(x)}'
    cls = 'LD' if o in READS else ('ST' if o in WRITES else f'op{o:02x}')
    tag = nm(x)
    if imm(x) & 0x8000 and not tag:
        return f'{cls}{o:02x} r{r(x)} [cell {imm(x)&0x7fff:#05x}] B{B(x)}'
    return f'{cls}{o:02x} r{r(x)} [{(tag or hex(byte_of(x)))} {byte_of(x):#x}] B{B(x)}'
def dump(ws, lo, hi, mark=()):
    for j in range(max(0, lo), min(hi, len(ws))):
        star = ' <<<' if j in mark else ''
        print(f'    {j:#06x}: {dis1(ws[j], j)}{star}')

def isa_gate():
    print('== A. ISA gate (critical rule) ==')
    for k, p in IMGS.items():
        out = subprocess.run(['file', '-b', p], capture_output=True, text=True).stdout.strip()
        raw = open(p, 'rb').read()
        bad = sum(1 for i in range(0, len(raw), 4) if (struct.unpack_from('<I', raw, i)[0] >> 28) != 0)
        assert bad == 0, f'{k}: {bad} top4 violations'
        print(f'  {k}: file="{out}" {len(raw)//4} words top4==0 PASS (extent {EXTENT[k]:#x})')

def census():
    print('== B. write-class per-op bit15 split x3 ==')
    res = {}
    for k in W:
        ws = W[k][:EXTENT[k]]
        rows = collections.defaultdict(lambda: [0, 0])  # op -> [bit15set, bit15clear]
        for x in ws:
            if op(x) in WRITES:
                rows[op(x)][0 if imm(x) & 0x8000 else 1] += 1
        res[k] = dict(rows)
        print(f'  {k}: ' + '  '.join(f'0x{o:02x}:{v[0]}/{v[1]}' for o, v in sorted(rows.items())))
    print('  (format op:bit15set/bit15clear)')
    return res

def model_test():
    print('== C. model test: bit15-set write-class sites — how many name as MMIO? ==')
    for k in W:
        ws = W[k][:EXTENT[k]]
        named = unnamed = 0
        un = collections.Counter()
        for i, x in enumerate(ws):
            if op(x) in WRITES and (imm(x) & 0x8000):
                if nm(x): named += 1
                else:
                    unnamed += 1
                    un[imm(x) & 0x7fff] += 1
        print(f'  {k}: bit15-set write sites: {named} name as MMIO, {unnamed} unnamed (=> local cells)')
        print(f'    top unnamed cells: ' + ', '.join(f'{c:#05x}x{n}' for c, n in un.most_common(12)))
        # and bit15-CLEAR write sites: do they name? (R9 claimed 0x24/0x25 have bit15-clear sites)
        cnamed = cunnamed = 0
        cu = collections.Counter()
        for i, x in enumerate(ws):
            if op(x) in WRITES and not (imm(x) & 0x8000):
                if nm(x): cnamed += 1
                else:
                    cunnamed += 1
                    cu[imm(x)] += 1
        print(f'  {k}: bit15-clear write sites: {cnamed} name as MMIO, {cunnamed} unnamed')
        print(f'    top unnamed: ' + ', '.join(f'{c:#05x}x{n}' for c, n in cu.most_common(10)))

def cell_pairs(k):
    """Producer/consumer pairs: LD imm -> ST cell (stash), LD cell -> consumer."""
    ws = W[k][:EXTENT[k]]
    pairs = []
    for i, x in enumerate(ws):
        if op(x) in READS and not (imm(x) & 0x8000):
            # look ahead up to 3 words for a write-class to a cell
            for j in range(i + 1, min(i + 4, len(ws))):
                y = ws[j]
                if op(y) in WRITES and (imm(y) & 0x8000) and not nm(y) and r(y) == r(x):
                    pairs.append((i, x, j, y))
                    break
    reads_back = []
    for i, x in enumerate(ws):
        if op(x) in READS and (imm(x) & 0x8000) and not nm(x):
            reads_back.append((i, x))
    return pairs, reads_back

def pairs_report():
    print('== D. stash pairs (LD MMIO -> ST cell) + cell readbacks x3 ==')
    allp = {}
    for k in W:
        pairs, reads_back = cell_pairs(k)
        allp[k] = (pairs, reads_back)
        cells = collections.Counter(imm(y) & 0x7fff for _, _, _, y in pairs)
        print(f'  {k}: {len(pairs)} stash pairs, cells: ' +
              ', '.join(f'{c:#05x}x{n}' for c, n in cells.most_common(14)))
        rb = collections.Counter(imm(x) & 0x7fff for _, x in reads_back)
        print(f'       {len(reads_back)} cell READBACK sites (bit15-set unnamed LD): ' +
              ', '.join(f'{c:#05x}x{n}' for c, n in rb.most_common(14)))
    return allp

def anatomy(k, cells, window=8, max_sites=4):
    print(f'== E. anatomy of hot cells in {k} ==')
    ws = W[k]
    for c in cells:
        sites = [i for i, x in enumerate(ws[:EXTENT[k]])
                 if op(x) in WRITES + READS and (imm(x) & 0x7fff) == c]
        print(f'\n  cell {c:#05x}: {len(sites)} sites at ' + ', '.join(f'{s:#x}' for s in sites))
        for s in sites[:max_sites]:
            print(f'    --- around {s:#x} ---')
            dump(ws, s - window, s + window + 1, mark={s})

def v04_delta():
    print('== F. v0.4 vs blob_12 staging delta ==')
    def cellset(k):
        ws = W[k][:EXTENT[k]]
        return collections.Counter((imm(x) & 0x7fff) for x in ws
                                   if op(x) in WRITES and not nm(x))
    b, v = cellset('blob_12'), cellset('v0.4')
    new = {c: n for c, n in v.items() if c not in b}
    gone = {c: n for c, n in b.items() if c not in v}
    print(f'  new cells in v0.4: ' + ', '.join(f'{c:#05x}x{n}' for c, n in sorted(new.items())))
    print(f'  cells gone:        ' + ', '.join(f'{c:#05x}x{n}' for c, n in sorted(gone.items())))
    ws = W['v0.4']
    for c in sorted(new):
        sites = [i for i, x in enumerate(ws[:EXTENT['v0.4']])
                 if op(x) in WRITES + READS and (imm(x) & 0x8000) and (imm(x) & 0x7fff) == c]
        print(f'  new cell {c:#05x} sites: ' + ', '.join(f'{s:#x}' for s in sites))

def corpus():
    print('== G. runtime mpc corpus vs staging windows ==')
    mpc = collections.Counter()
    nfiles = 0
    pat = re.compile(r"mpc=([0-9a-f]{4,5})")
    dirs = [os.path.expanduser(p) for p in
            ("~/hevc-runs", "~/hevc-unattended", os.path.join(ROOT, "testdata"),
             "~/.hermes/cache/scratch/hevc-re", "~/.hermes/cache/scratch/hevc-t69",
             "~/work-journals")]
    for d in dirs:
        if not os.path.isdir(d): continue
        for f in glob.glob(os.path.join(d, "**"), recursive=True):
            if not os.path.isfile(f): continue
            try:
                txt = open(f, errors='ignore').read()
            except Exception:
                continue
            a = pat.findall(txt)
            if a:
                nfiles += 1
                mpc.update(int(x, 16) for x in a)
    print(f'  {sum(mpc.values())} mpc samples, {len(mpc)} distinct, {nfiles} files')
    # windows around blob_12 hot staging sites
    windows = {'VLD-refill 0x6e8-0x701': (0x6e8, 0x701),
               'stash@0x7c6-0x7cc': (0x7c2, 0x7d0),
               'done-stash@0xf2d-0xf36': (0xf29, 0xf37),
               'dump-handler 0x5e2-0x6b0': (0x5e2, 0x6b0),
               'DMA-poll 0x969-0x979': (0x969, 0x979)}
    for name, (lo, hi) in windows.items():
        tot = sum(c for m, c in mpc.items() if lo <= m <= hi)
        print(f'  {name}: {tot} hits')

if __name__ == '__main__':
    isa_gate()
    census()
    model_test()
    pairs_report()
    anatomy('blob_12', [0x7849, 0x702, 0xf02, 0x3e00, 0x3f01])
    v04_delta()
    corpus()
