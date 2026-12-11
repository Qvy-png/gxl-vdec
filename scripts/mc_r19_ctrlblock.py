#!/usr/bin/env python3
# R19 (RE tick 23 deepening) — FULL AMRISC CONTROL-BLOCK CENSUS + CLUSTER SEMANTICS.
# Designated by R14 §6 ("v0.4-ONLY cluster MPSR/MPC_*/CPC_*/CINT_VEC_BASE at
# 0xb50-0x10b4 = H3 first-suspect delta surface"). The quick census with the
# corrected R14 class-rule shows the claim is WRONG: the sites exist in ALL 3
# images, relocated. This script:
#   1. ISA gate (top4==0 x3) — critical rule, before any decode.
#   2. Full control-block census x3 (names from external/vendor-regs/amrisc_regs.h,
#      direction by OPCODE CLASS per R14 §2: 0x18/19/1f/20 read, 0x24-0x2f write;
#      imm16=(w>>6)&0xffff, byte = 0xc000 + (imm&0x7fff)).
#   3. blob_12<->v0.4<->golden byte-parallel alignment of every site (same
#      op/imm/r/B) -> relocation deltas -> proves shared skeleton.
#   4. Cluster grouping + enclosing-block disasm + dataflow: for each RD r=X,
#      forward-scan for the first op touching r=X: WR-class same r = direct sink;
#      LI/ALU same r = staged (opaque); branch = block end.
#   5. Reachability under the R17 minimal model (roots {0, vec-head} + spin-exit
#      + WAIT-resume + RTI-fall; blob_12 also squash {0x3e6,0x77f}).
#   6. mpc corpus cross-check (R16 mine): do cluster sites ever appear as observed
#      mcu PCs on boards?
#   7. CINT_VEC_BASE write census (mcu arms parser-core vectors — H15 surface).
import struct, os, re, glob, collections

IMGS = {
 'golden':  os.path.expanduser('~/Code/amrisc-re/gxl_hevc.bin'),
 'blob_12': os.path.expanduser('~/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin'),
 'v0.4':    os.path.expanduser('~/Code/meson-vdec-hevc/fw/gxl_hevc_v0.4_2025.bin'),
}
EXTENT = {'golden': 4096, 'blob_12': 4096, 'v0.4': 0x10d7}
AMR = {0x300:'MSP',0x301:'MPSR',0x302:'MINT_VEC_BASE',0x303:'MCPU_INTR_GRP',
 0x304:'MCPU_INTR_MSK',0x305:'MCPU_INTR_REQ',0x306:'MPC_P',0x307:'MPC_D',
 0x308:'MPC_E',0x309:'MPC_W',0x321:'CPSR',0x322:'CINT_VEC_BASE',
 0x326:'CPC_P',0x327:'CPC_D',0x328:'CPC_E',0x329:'CPC_W',
 0x340:'IMEM_DMA_CTRL',0x341:'IMEM_DMA_ADR',0x342:'IMEM_DMA_COUNT',0x343:'WRRSP_IMEM',
 0x350:'LMEM_DMA_CTRL',0x351:'LMEM_DMA_ADR',0x352:'LMEM_DMA_COUNT',0x353:'WRRSP_LMEM',
 0x360:'MAC_CTRL1',0x361:'ACC0REG1',0x362:'ACC1REG1',0x370:'MAC_CTRL2',0x380:'CPU_TRACE'}
BY_IMM = {4*(w-0x300): n for w, n in AMR.items()}
READS = (0x18, 0x19, 0x1f, 0x20)
WRITES = tuple(range(0x24, 0x30))
WAIT, RTI = 0x0cc00000, 0x00400000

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

def isa_gate():
    print('== 1. ISA gate (critical rule) ==')
    for k, p in IMGS.items():
        raw = open(p, 'rb').read()
        bad = sum(1 for i in range(0, len(raw), 4) if (struct.unpack_from('<I', raw, i)[0] >> 28) != 0)
        assert bad == 0, f'{k}: {bad} top4 violations'
        print(f'  {k}: {len(raw)//4} words, top4==0 PASS (extent {EXTENT[k]:#x})')

def census():
    print('== 2. control-block census (RD/WR by opcode class) ==')
    C = {}
    for k, ws in W.items():
        sites = []
        for i, x in enumerate(ws[:EXTENT[k]]):
            o = op(x)
            if o in READS or o in WRITES:
                a = imm(x) & 0x7fff
                nm = BY_IMM.get(a)
                if nm:
                    sites.append({'pc': i, 'w': x, 'op': o, 'dir': 'WR' if o in WRITES else 'RD',
                                  'name': nm, 'imm': a, 'r': r(x), 'B': B(x), 'A': A(x)})
        C[k] = sites
        cnt = collections.Counter((s['name'], s['dir']) for s in sites)
        print(f'  {k}: {len(sites)} sites — ' + ', '.join(f'{n}.{d[0]}x{c}' for (n, d), c in sorted(cnt.items())))
    return C

def align(C):
    print('== 3. cross-image alignment (same op/imm/r/B) ==')
    for s in C['blob_12']:
        for k2 in ('golden', 'v0.4'):
            m = [t for t in C[k2] if (t['op'], t['imm'], t['r'], t['B']) == (s['op'], s['imm'], s['r'], s['B'])
                 and abs(t['pc'] - s['pc']) < 0x200]
            if len(m) == 1:
                d = m[0]['pc'] - s['pc']
                print(f"  blob_12 {s['pc']:#06x} {s['dir']} {s['name']:<14} -> {k2} {m[0]['pc']:#06x} (delta {d:+#x})")
            elif len(m) > 1:
                print(f"  blob_12 {s['pc']:#06x} {s['dir']} {s['name']:<14} -> {k2} AMBIG {[hex(t['pc']) for t in m]}")
    # v0.4-only sites (no blob_12 partner)
    only = [t for t in C['v0.4'] if not any((t['op'], t['imm'], t['r'], t['B']) == (s['op'], s['imm'], s['r'], s['B']) for s in C['blob_12'])]
    print('  v0.4 sites with NO blob_12 partner (op/imm/r/B):', ', '.join(f"{t['pc']:#06x} {t['dir']} {t['name']}" for t in only) or 'none')

def clusters(C):
    print('== 4. clusters + dataflow sinks ==')
    for k, sites in C.items():
        groups, cur = [], []
        for s in sites:
            if cur and s['pc'] - cur[-1]['pc'] > 0x40:
                groups.append(cur); cur = []
            cur.append(s)
        if cur: groups.append(cur)
        ws = W[k]
        print(f'  --- {k}: {len(groups)} clusters ---')
        for g in groups:
            lo, hi = g[0]['pc'], g[-1]['pc']
            names = collections.Counter(s['name'] for s in g)
            print(f'  [{lo:#06x}..{hi:#06x}] ' + ' '.join(f'{n}x{c}' for n, c in names.items()))
            for s in g:
                if s['dir'] != 'RD': continue
                sink = 'block-end/no-use'
                for j in range(s['pc'] + 1, min(s['pc'] + 0x30, EXTENT[k])):
                    x = ws[j]; o = op(x)
                    if o in (0x30, 0x31) and r(x) == s['r']: sink = f'branch-cond@{j:#x}'; break
                    if o == 0x1a and r(x) == s['r']: sink = f'LI-clobber@{j:#x}'; break
                    if o in WRITES and r(x) == s['r']:
                        a = imm(x) & 0x7fff
                        sink = f'ST->{BY_IMM.get(a, hex(a+0xc000))}@{j:#x}'; break
                    if o in READS and r(x) == s['r']:
                        sink = f'reload@{j:#x}'; break
                    if o not in (0x30, 0x31) and r(x) == s['r'] and o not in (0x33, 0x01):
                        sink = f'ALU r{j:#x}'; break
                print(f"    RD {s['name']:<14} @{s['pc']:#06x} r={s['r']} B={s['B']} => {sink}")

def succs(ws, pc, n, squash):
    x = ws[pc]
    if x == RTI: return [pc + 1] if pc + 1 < n else []
    o = op(x)
    if o in (0x30, 0x31):
        d = disp(x); t = pc + d
        e = [t] if 0 <= t < n else []
        if o == 0x30 or d <= 0 or pc in squash:
            if pc + 1 < n: e.append(pc + 1)
        return e
    return [pc + 1] if pc + 1 < n else []

def reach(k, C):
    print(f'== 5. reachability (R17 model) {k} ==')
    heads = {'golden': {0, 0x11f}, 'blob_12': {0, 0x111}, 'v0.4': {0, 0x150}}[k]
    squash = {0x3e6, 0x77f} if k == 'blob_12' else set()
    seen, st = list(heads), set(heads)
    n = EXTENT[k]
    while seen:
        pc = seen.pop()
        for s2 in succs(W[k], pc, n, squash):
            if s2 not in st: st.add(s2); seen.append(s2)
    print(f'  reach {len(st)}/{n}')
    for s in C[k]:
        mark = 'REACH' if s['pc'] in st else 'dead '
        print(f"    {mark} {s['pc']:#06x} {s['dir']} {s['name']}")
    return st

def corpus(C):
    print('== 6. mpc corpus cross-check ==')
    LOGDIRS = [os.path.expanduser(p) for p in
               ('~/hevc-runs', '~/hevc-unattended', '~/Code/meson-vdec-hevc/testdata',
                '~/.hermes/cache/scratch/hevc-re', '~/.hermes/cache/scratch/hevc-t69',
                '~/work-journals')]
    mpc = collections.Counter()
    for d in LOGDIRS:
        for f in glob.glob(os.path.join(d, '**'), recursive=True):
            if not os.path.isfile(f): continue
            try: txt = open(f, errors='ignore').read()
            except Exception: continue
            mpc.update(int(x, 16) for x in re.findall(r'mpc=([0-9a-f]{4,5})', txt))
    print(f'  corpus: {sum(mpc.values())} samples, {len(mpc)} distinct')
    for k in C:
        hits = [(s, mpc.get(s['pc'], 0)) for s in C[k] if mpc.get(s['pc'], 0)]
        print(f'  {k}: cluster-site mpc hits: ' + (', '.join(f"{s['pc']:#06x} {s['dir']} {s['name']} x{c}" for s, c in hits) or 'NONE'))

def cint(C):
    print('== 7. CINT_VEC_BASE write sites (parser-core vector arming) ==')
    for k, sites in C.items():
        wr = [s for s in sites if s['name'] == 'CINT_VEC_BASE' and s['dir'] == 'WR']
        rd = [s for s in sites if s['name'] == 'CINT_VEC_BASE' and s['dir'] == 'RD']
        print(f'  {k}: WR @{", ".join(f"{s['pc']:#06x}(r{s['r']})" for s in wr)}  RD @{", ".join(f"{s['pc']:#06x}" for s in rd)}')

if __name__ == '__main__':
    isa_gate()
    C = census()
    align(C)
    clusters(C)
    for k in ('blob_12', 'v0.4'):
        reach(k, C)
    corpus(C)
    cint(C)
