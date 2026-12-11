#!/usr/bin/env python3
# R20 (RE tick 24 deepening) — RESIDUE SWEEP: four queued offline-open items:
#   (a) op20/op1f B-field = bit index vs byte lane (R19 §7, R18 guard reading)
#   (b) op1e<->MAC hypothesis verdict (R19 §3.1, H3 first-suspect)
#   (c) 0xc214 (mcu-view word 0x385) stash purpose (R19 §7)
#   (d) golden-only MPSR writes @0xd4e/0xd58 (R19 §7)
# Method: ISA gate first (critical rule), then per-item censuses with the
# R19 addressing model (imm16=(w>>6)&0xffff, byte=0xc000+(imm&0x7fff); names
# parsed live from external/vendor-regs/{amrisc,hevc}_regs.h). Fatbird-only.
import struct, os, re, subprocess, collections

ROOT = os.path.expanduser('~/Code/meson-vdec-hevc')
IMGS = {
 'golden':  os.path.expanduser('~/Code/amrisc-re/gxl_hevc.bin'),
 'blob_12': os.path.expanduser('~/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin'),
 'v0.4':    os.path.join(ROOT, 'fw/gxl_hevc_v0.4_2025.bin'),
}
EXTENT = {'golden': 4096, 'blob_12': 4096, 'v0.4': 0x10d7}
VREGS = os.path.join(ROOT, 'external/vendor-regs')

def load_names():
    """imm -> name with DUAL-VIEW PRIORITY (R19 §2): mcu imm 0x000-0x214 and
    the mirror band 0xc00-0xe14 are the AMRISC core block (amrisc_regs.h);
    everything else is the DOS assist block (hevc_regs.h word 0x3xyz -> imm 4*xyz).
    Without priority, hevc 0x3001/0x3004/0x3061 clobber MPSR/INTR_MSK/ACC names."""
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
def disp(x):
    d = (x >> 6) & 0x1fff
    return d - 0x2000 if d & 0x1000 else d
def byte_of(x): return 0xc000 + (imm(x) & 0x7fff)
def nm(x):
    a = imm(x) & 0x7fff
    return NAMES.get(a) or NAMES.get(a & ~3) or '?%x' % byte_of(x)

READS  = (0x18, 0x19, 0x1f, 0x20)
WRITES = tuple(range(0x24, 0x30))
def dis1(x, pc=None):
    o = op(x)
    if x == 0: return 'nop'
    if o == 0x01 and A(x) == B(x) == r(x) == 0: return 'RTI'
    if o == 0x33 and A(x) == B(x) == r(x) == 0: return 'WAIT'
    if o in (0x30, 0x31):
        t = pc + disp(x) if pc is not None else None
        cc = (x >> 19) & 7
        return f"{'b' if o==0x31 else 'bif'} {t:#x} (d{disp(x):+#x} cc{cc})" if t is not None else f"br d{disp(x):+#x}"
    if o == 0x1a: return f'LI r{r(x)}, {A(x):#x}'
    if o == 0x1e: return f'EXTR r{r(x)}, A{A(x):#x} B{B(x)}'
    if o == 0x34: return f'MSP r{r(x)} d{(disp(x))}'
    cls = 'LD' if o in READS else ('ST' if o in WRITES else f'op{o:02x}')
    return f'{cls}{o:02x} r{r(x)} [{nm(x)} {byte_of(x):#x}] B{B(x)}'
def dump(ws, lo, hi, tag=''):
    for j in range(max(0, lo), min(hi, len(ws))):
        print(f'    {j:#06x}: {dis1(ws[j], j)} {tag if j==lo else ""}')

def isa_gate():
    print('== 1. ISA gate (critical rule) ==')
    for k, p in IMGS.items():
        out = subprocess.run(['file', '-b', p], capture_output=True, text=True).stdout.strip()
        raw = open(p, 'rb').read()
        bad = sum(1 for i in range(0, len(raw), 4) if (struct.unpack_from('<I', raw, i)[0] >> 28) != 0)
        assert bad == 0, f'{k}: {bad} top4 violations'
        print(f'  {k}: file="{out}" {len(raw)//4} words top4==0 PASS (extent {EXTENT[k]:#x})')

def b_census():
    print('== 2. B-field census (bit index vs byte lane) ==')
    for k, ws in W.items():
        for o in (0x1f, 0x20):
            sites = [(i, x) for i, x in enumerate(ws[:EXTENT[k]]) if op(x) == o]
            odd  = collections.Counter(B(x) for i, x in sites if A(x) & 1)
            even = collections.Counter(B(x) for i, x in sites if not (A(x) & 1))
            print(f'  {k} op{o:#04x}: n={len(sites)}  oddA B-dist={dict(sorted(odd.items()))}  evenA B-dist={dict(sorted(even.items()))}')
        # write-class B too (ST byte ops: B may be byte-lane there)
        sites = [(i, x) for i, x in enumerate(ws[:EXTENT[k]]) if op(x) in WRITES]
        bd = collections.Counter(B(x) for i, x in sites)
        print(f'  {k} WR-class(0x24-2f): n={len(sites)} B-dist={dict(sorted(bd.items()))}')
    # named-register sanity: guard site + SEI bit7 anchors
    print('  anchors: blob_12 guard op20 A0x87 sites:')
    for k, ws in W.items():
        gs = [(i, x) for i, x in enumerate(ws[:EXTENT[k]]) if op(x) == 0x20 and A(x) == 0x87]
        bs = collections.Counter(B(x) for i, x in gs)
        print(f'    {k}: {len(gs)} sites B-dist={dict(sorted(bs.items()))} @ {", ".join(hex(i) for i,_ in gs[:8])}{" ..." if len(gs)>8 else ""}')

def op1e_mac():
    print('== 3. op1e <-> MAC verdict ==')
    cnt = {k: sum(1 for x in ws[:EXTENT[k]] if op(x) == 0x1e) for k, ws in W.items()}
    print(f'  op1e counts: golden {cnt["golden"]} / blob_12 {cnt["blob_12"]} / v0.4 {cnt["v0.4"]}')
    acc = {k: [(i, x) for i, x in enumerate(ws[:EXTENT[k]])
               if op(x) in READS + WRITES and (nm(x) or '').startswith(('ACC', 'MAC'))]
           for k, ws in W.items()}
    for k in acc: print(f'  {k} MAC/ACC sites: ' + ', '.join(f"{i:#06x} {dis1(x)}" for i, x in acc[k]))
    # v0.4 ACC-read neighborhoods + op1e adjacency
    print('  v0.4 ACC/MAC read contexts (op1e adjacency marked):')
    for i, x in acc['v0.4']:
        if op(x) not in READS: continue
        win = W['v0.4'][max(0, i-3):i+6]
        has1e = any(op(y) == 0x1e for y in win)
        print(f'    @{i:#06x} {dis1(x)} -> op1e within [-3,+5]: {"YES" if has1e else "no"}')
    # blob_12 counterpart hunt: for each v0.4 ACC read, match the FOLLOWING 4-word
    # op-signature (op,imm,r,B) in blob_12; report what occupies the ACC slot there.
    print('  blob_12 parallel-slot probe (match 4 successors, inspect predecessor slot):')
    sig = lambda ws, j: tuple((op(y), imm(y) & 0x7fff, r(y), B(y)) for y in ws[j:j+4])
    for i, x in acc['v0.4']:
        if op(x) not in READS: continue
        tgt = sig(W['v0.4'], i + 1)
        hits = [j for j in range(EXTENT['blob_12'] - 4) if sig(W['blob_12'], j) == tgt]
        if hits:
            for j in hits:
                print(f'    v0.4 ACC@{i:#06x} -> blob_12 slot @{j-1:#06x}: {dis1(W["blob_12"][j-1], j-1)}')
        else:
            print(f'    v0.4 ACC@{i:#06x} -> no blob_12 successor-signature match')
    # where do golden/blob_12 read MAC_CTRL2 (R19: both x1)? op1e nearby?
    for k in ('golden', 'blob_12'):
        mc = [i for i, x in enumerate(W[k][:EXTENT[k]]) if nm(x) == 'MAC_CTRL2']
        for i in mc:
            win = W[k][max(0, i-4):i+8]
            print(f'  {k} MAC_CTRL2 @{i:#06x}: op1e in [-4,+7]: {"YES" if any(op(y)==0x1e for y in win) else "no"}')
            dump(W[k], i-4, i+8)

def stash_c214():
    print('== 4. 0xc214 (word 0x385) stash census ==')
    for k, ws in W.items():
        sites = [(i, x) for i, x in enumerate(ws[:EXTENT[k]]) if (imm(x) & 0x7fff) == 0x214]
        print(f'  {k}: {len(sites)} sites')
        for i, x in sites:
            d = 'WR' if op(x) in WRITES else ('RD' if op(x) in READS else 'other')
            print(f'    {i:#06x} {d} {dis1(x, i)}')
            dump(ws, i-3, i+4)
        # any reader at all?
        rd = [i for i, x in sites if op(x) in READS]
        wr = [i for i, x in sites if op(x) in WRITES]
        print(f'  {k}: writers {len(wr)} readers {len(rd)} -> ' +
              ('WRITE-ONLY breadcrumb' if wr and not rd else 'READ BACK (save/restore slot)' if rd else 'no access'))

def golden_mpsr():
    print('== 5. golden-only MPSR writes @0xd4e/0xd58 ==')
    ws = W['golden']
    for pc in (0xd4e, 0xd58):
        print(f'  context @{pc:#x}:'); dump(ws, pc-0x12, pc+0x10)
        # value source: backward scan for LI into same r
        rr = r(ws[pc])
        for j in range(pc-1, max(0, pc-0x40), -1):
            if op(ws[j]) == 0x1a and r(ws[j]) == rr:
                print(f'    value source: LI r{rr},{A(ws[j]):#x} @{j:#x}')
                break
    # confirm blob_12/v0.4 truly lack MPSR writes and check their parallel region
    for k in ('blob_12', 'v0.4'):
        mp = [(i, x) for i, x in enumerate(W[k][:EXTENT[k]])
              if nm(x) == 'MPSR' and op(x) in WRITES]
        print(f'  {k}: MPSR WR sites: ' + (', '.join(f'{i:#x}' for i, _ in mp) or 'NONE'))
    mp_g = [(i, x) for i, x in enumerate(ws[:EXTENT['golden']])
            if nm(x) == 'MPSR' and op(x) in WRITES]
    print('  golden MPSR WR full list: ' + ', '.join(f'{i:#x}' for i, _ in mp_g))
    # liveness: R17-model reachability in golden + mpc corpus hits in the region
    def succs(wsl, pc, n, squash):
        x = wsl[pc]
        if x == 0x00400000: return [pc + 1] if pc + 1 < n else []
        o = op(x)
        if o in (0x30, 0x31):
            d = disp(x); t = pc + d
            e = [t] if 0 <= t < n else []
            if o == 0x30 or d <= 0 or pc in squash:
                if pc + 1 < n: e.append(pc + 1)
            return e
        return [pc + 1] if pc + 1 < n else []
    heads, squash = {0, 0x11f}, {0x3e6, 0x77f}
    seen, st = list(heads), set(heads)
    while seen:
        pc = seen.pop()
        for s2 in succs(ws, pc, EXTENT['golden'], squash):
            if s2 not in st: st.add(s2); seen.append(s2)
    print(f'  golden reach {len(st)}/4096; MPSR WR sites reachable: '
          + ', '.join(f"{i:#x}:{'REACH' if i in st else 'dead'}" for i, _ in mp_g))
    import glob, re as _re
    mpc = collections.Counter()
    for d in ('~/hevc-runs', '~/hevc-unattended', '~/Code/meson-vdec-hevc/testdata',
              '~/.hermes/cache/scratch/hevc-re', '~/work-journals'):
        for f in glob.glob(os.path.expanduser(os.path.join(d, '**')), recursive=True):
            if not os.path.isfile(f): continue
            try: txt = open(f, errors='ignore').read()
            except Exception: continue
            mpc.update(int(x, 16) for x in _re.findall(r'mpc=([0-9a-f]{4,5})', txt))
    hits = {i: mpc.get(i, 0) for i, _ in mp_g}
    near = {j: c for j, c in mpc.items() if 0xd30 <= j <= 0xd80}
    print(f'  mpc corpus: {sum(mpc.values())} samples; hits AT MPSR sites {hits}; hits in 0xd30-0xd80 {near or "none"}')

if __name__ == '__main__':
    isa_gate()
    b_census()
    op1e_mac()
    stash_c214()
    golden_mpsr()
