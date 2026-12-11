#!/usr/bin/env python3
# R21 (RE tick 25 deepening) — v0.4 DELTA SURFACE exact analysis (H3 pre-roll).
# R19/R20 re-pointed the v0.4 first-suspects to (a) MAC/ACC usage (8 new reads,
# 3 branch gates) and (b) the parser-init preamble block (cc=2 branch @0x73).
# Neither region has been exactly disassembled. This step:
#   A. ISA gate (critical rule) x3 images
#   B. MAC/ACC read census + per-site block anatomy (gate branch, successors)
#   C. byte-parallel counterpart search in blob_12/golden (exact + masked)
#   D. preamble parallel dump v0.4 0x40-0x9f vs blob_12/golden 0x00-0x5f
#      + cc=2 @0x73 decode (flag-setter, target, fall-through)
#   E. runtime mpc corpus hits near the delta sites (re-mined, fresh logs)
#   F. reachability of delta sites under the R16 spin-exit model (v0.4)
# Fatbird-only; no board access. Harness reused from mc_r20_residues.py.
import struct, os, re, glob, subprocess, collections

ROOT = os.path.expanduser('~/Code/meson-vdec-hevc')
IMGS = {
 'golden':  os.path.expanduser('~/Code/amrisc-re/gxl_hevc.bin'),
 'blob_12': os.path.expanduser('~/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin'),
 'v0.4':    os.path.join(ROOT, 'fw/gxl_hevc_v0.4_2025.bin'),
}
EXTENT = {'golden': 4096, 'blob_12': 4096, 'v0.4': 0x10d7}
VREGS = os.path.join(ROOT, 'external/vendor-regs')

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
    if o == 0x34: return f'MSP r{r(x)} d{disp(x)}'
    cls = 'LD' if o in READS else ('ST' if o in WRITES else f'op{o:02x}')
    return f'{cls}{o:02x} r{r(x)} [{nm(x)} {byte_of(x):#x}] B{B(x)}'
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

def mac_sites(k):
    return [(i, x) for i, x in enumerate(W[k][:EXTENT[k]])
            if op(x) in READS and (nm(x) or '').startswith(('ACC', 'MAC'))]

def census():
    print('== B. MAC/ACC read census x3 ==')
    for k in W:
        sites = mac_sites(k)
        byname = collections.Counter(nm(x) for _, x in sites)
        print(f'  {k}: {len(sites)} read sites {dict(byname)}')
        for i, x in sites:
            print(f'    {i:#06x}: {dis1(x)}')
    return {k: mac_sites(k) for k in W}

def block_anatomy(sites_v04):
    print('== B2. v0.4 per-site block anatomy (gate branch + successors) ==')
    ws = W['v0.4']
    for i, x in sites_v04:
        # find the gated branch: first op30/op31 within +6
        g = None
        for j in range(i + 1, min(i + 7, EXTENT['v0.4'])):
            if op(ws[j]) in (0x30, 0x31):
                g = j; break
        gate_txt = f'gate@{g:#x}: {dis1(ws[g], g)}' if g is not None else 'NONE within +6'
        print(f'\n  site {i:#06x} [{nm(x)}] {gate_txt}')
        dump(ws, i - 6, i + 10, mark={i, g})
        if g is not None:
            t = g + disp(ws[g])
            print(f'    taken-target {t:#x}: ' + ' | '.join(dis1(ws[q], q) for q in range(t, min(t + 4, EXTENT['v0.4']))))
            print(f'    fall-thru  {g+1:#x}: ' + ' | '.join(dis1(ws[q], q) for q in range(g + 1, min(g + 5, EXTENT['v0.4']))))

def counterpart(sites_v04):
    print('== C. byte-parallel counterpart search (blob_12 / golden) ==')
    for k in ('blob_12', 'golden'):
        w2 = W[k]
        for i, x in sites_v04:
            win = W['v0.4'][max(0, i - 4): i + 5]
            # exact 9-word subsequence search
            hit = None
            for j in range(len(w2) - len(win) + 1):
                if w2[j:j + len(win)] == win:
                    hit = j; break
            # masked search: wildcard the ACC-read word itself (position i-max(0,i-4))
            mid = i - max(0, i - 4)
            mhit = None
            for j in range(len(w2) - len(win) + 1):
                seg = w2[j:j + len(win)]
                if all(seg[q] == win[q] for q in range(len(win)) if q != mid):
                    mhit = j; break
            print(f'  v0.4 {i:#06x} [{nm(x)}]: exact-in-{k}={hex(j0) if (j0:=hit) is not None else "none"}'
                  f'  masked-in-{k}={hex(mhit)+" word@"+hex(mhit+mid)+"="+dis1(w2[mhit+mid]) if mhit is not None else "none"}')

def preamble():
    print('== D. preamble parallel: v0.4 0x40-0x9f vs blob_12 0x00-0x5f vs golden 0x00-0x5f ==')
    print('  --- v0.4 (preamble shifted +0x40 per R14) ---')
    dump(W['v0.4'], 0x40, 0xa0, mark={0x73})
    print('  --- blob_12 ---')
    dump(W['blob_12'], 0x00, 0x60)
    print('  --- golden ---')
    dump(W['golden'], 0x00, 0x60)
    print('  --- cc=2 @0x73 decode ---')
    ws = W['v0.4']
    x = ws[0x73]
    t = 0x73 + disp(x)
    print(f'    branch word {x:#08x} op{op(x):#02x} cc{(x>>19)&7} disp{disp(x):+#x} -> target {t:#x}')
    print(f'    flag-setter search [-4..0]:')
    for j in range(0x6f, 0x74):
        print(f'      {j:#06x}: {dis1(ws[j], j)}')
    print(f'    target head: ' + ' | '.join(dis1(ws[q], q) for q in range(t, t + 5)))
    print(f'    fall-thru head: ' + ' | '.join(dis1(ws[q], q) for q in range(0x74, 0x79)))

def corpus():
    print('== E. runtime mpc corpus (re-mined) ==')
    dirs = [os.path.expanduser(p) for p in
            ('~/hevc-runs', '~/hevc-unattended', '~/Code/meson-vdec-hevc/testdata',
             '~/.hermes/cache/scratch/hevc-re', '~/.hermes/cache/scratch/hevc-t69',
             '~/work-journals')]
    mpc = collections.Counter(); nfiles = 0
    for d in dirs:
        if not os.path.isdir(d): continue
        for f in glob.glob(os.path.join(d, '**'), recursive=True):
            if not os.path.isfile(f) or os.path.getsize(f) > 8_000_000: continue
            try: txt = open(f, errors='ignore').read()
            except Exception: continue
            a = re.findall(r'mpc=([0-9a-f]{4,5})', txt)
            if a:
                nfiles += 1; mpc.update(int(x, 16) for x in a)
    print(f'  {sum(mpc.values())} samples, {len(mpc)} distinct, {nfiles} files')
    return mpc

def reach_v04(mpc):
    print('== F. reachability of delta sites (R16 spin-exit model, roots {{0}}) ==')
    ws, n = W['v0.4'], EXTENT['v0.4']
    RTI, WAIT = 0x00400000, 0x0cc00000
    def succs(pc):
        w = ws[pc]
        if w == RTI: return [pc + 1] if pc + 1 < n else []
        o = op(w)
        if o in (0x30, 0x31):
            d = disp(w); t = pc + d
            e = [t] if 0 <= t < n else []
            if o == 0x30 or d <= 0:
                if pc + 1 < n: e.append(pc + 1)
            return e
        return [pc + 1] if pc + 1 < n else []
    seen, stack = set(), [0]
    while stack:
        pc = stack.pop()
        if pc in seen or not (0 <= pc < n): continue
        seen.add(pc); stack.extend(succs(pc))
    print(f'  reach {len(seen)}/{n}')
    sites = mac_sites('v0.4') + [(0x73, W['v0.4'][0x73])]
    for i, x in sites:
        near = [p for p in range(i - 4, i + 5) if p in seen]
        hits = sum(c for p, c in mpc.items() if abs(p - i) <= 4)
        tag = 'LD' if i != 0x73 else 'cc2-branch'
        print(f'  {i:#06x} {tag}: reachable-window {len(near)}/9  corpus-hits±4 {hits}')

def parallel_contexts():
    print('== G. byte-parallel contexts for the relocated handlers ==')
    print('  --- blob_12 0x27d-0x2a3 (vector +0x17 target = STREAM_RD-ack) ---')
    dump(W['blob_12'], 0x27d, 0x2a3)
    print('  --- v0.4 0x2bd-0x2e3 (vector +0x17 target block) ---')
    dump(W['v0.4'], 0x2bd, 0x2e3)
    print('  --- blob_12 0x3dd-0x403 (vector +0x15 target = DECODE_SIZE stamp) ---')
    dump(W['blob_12'], 0x3dd, 0x403)
    print('  --- v0.4 0x42d-0x453 (vector +0x15 target block) ---')
    dump(W['v0.4'], 0x42d, 0x453)
    print('  --- blob_12 0x855-0x885 (MAC_CTRL2 site context) ---')
    dump(W['blob_12'], 0x855, 0x885)
    print('  --- golden 0x878-0x8a8 (MAC_CTRL2 site context) ---')
    dump(W['golden'], 0x878, 0x8a8)

if __name__ == '__main__':
    isa_gate()
    s = census()
    block_anatomy(s['v0.4'])
    counterpart(s['v0.4'])
    preamble()
    parallel_contexts()
    m = corpus()
    reach_v04(m)
