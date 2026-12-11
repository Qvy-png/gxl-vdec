#!/usr/bin/env python3
# R24 (RE tick 28 deepening) — DECODE_SIZE (0xc35c) full-access re-audit (R23 §7 residue).
# History: Dec-10 tick-46 claimed "DECODE_SIZE never read" (old A-convention scan);
# R23 found golden 0x3ee op19 [0x35c] under M1 masked-byte -> claim dead. T3 board
# experiment (host DECODE_SIZE=lvl per 5-kick) REGRESSED (1/3) and was filed DEAD on
# the "never reads" premise. This step re-audits ALL accesses under the final model:
#   A. ISA gate x3 (critical rule)
#   B. Access census: all sites imm&0x7fff in {0x35c..0x35f} (4 byte lanes), read vs
#      write class, x3 images + old-convention (A13==0x35c) control count
#   C. Per-read-site dataflow window: where the loaded value goes (ST target / ALU->branch)
#   D. Reachability under the R17 final model per image
#   E. mpc corpus hits near each site
#   F. Vendor-host + our-port write discipline (vh265.c / h265ko.dis / codec_hevc.c)
# Fatbird-only; no board access. Harness reused from mc_r22_staging.py / mc_r17_callreturn.py.
import struct, os, re, glob, subprocess, collections

ROOT = os.path.expanduser('~/Code/meson-vdec-hevc')
IMGS = {
 'golden':  os.path.expanduser('~/Code/amrisc-re/gxl_hevc.bin'),
 'blob_12': os.path.expanduser('~/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin'),
 'v0.4':    os.path.join(ROOT, 'fw/gxl_hevc_v0.4_2025.bin'),
}
EXTENT = {'golden': 4096, 'blob_12': 4096, 'v0.4': 0x10d7}
VREGS = os.path.join(ROOT, 'external/vendor-regs')
READS  = (0x18, 0x19, 0x1f, 0x20)
WRITES = tuple(range(0x24, 0x30))
LANES = (0x35c, 0x35d, 0x35e, 0x35f)
# R17 final model components
VEC_HEADS = {'golden': (0x0a, 0x6e, 0x11f), 'blob_12': (0x0a, 0x67, 0x111), 'v0.4': (0x4a, 0xe0, 0x150)}
SQUASH = {'golden': set(), 'blob_12': {0x3e6, 0x77f}, 'v0.4': set()}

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
def rr(x): return x & 0x1f
def imm(x): return (x >> 6) & 0xffff
def byte_of(x): return 0xc000 + (imm(x) & 0x7fff)
def nm(x):
    a = imm(x) & 0x7fff
    return NAMES.get(a) or NAMES.get(a & ~3)
def disp(x):
    d = (x >> 6) & 0x1fff
    return d - 0x2000 if d & 0x1000 else d
def dis1(x, pc=None):
    o = op(x)
    if x == 0: return 'nop'
    if o == 0x01 and A(x) == B(x) == rr(x) == 0: return 'RTI'
    if o == 0x33 and A(x) == B(x) == rr(x) == 0: return 'WAIT'
    if o in (0x30, 0x31):
        d = disp(x); t = (pc + d) if pc is not None else None
        cc = (x >> 19) & 7
        return f"{'b' if o==0x31 else 'bif'} {t:#x} (d{d:+d} cc{cc})" if t and 0 <= t < 0x1100 else f'br d{d:+d}'
    if o == 0x1a: return f'LI r{rr(x)}, {A(x):#x}'
    if o == 0x1e: return f'EXTR r{rr(x)}, A{A(x):#x} B{B(x)}'
    if o == 0x34: return f'MSP r{rr(x)} (imm {disp(x):+d})'
    cls = 'LD' if o in READS else ('ST' if o in WRITES else f'op{o:02x}')
    tag = nm(x)
    if imm(x) & 0x8000 and not tag:
        return f'{cls}{o:02x} r{rr(x)} [cell {imm(x)&0x7fff:#05x}] B{B(x)}'
    return f'{cls}{o:02x} r{rr(x)} [{tag or hex(byte_of(x))} {byte_of(x):#x}] B{B(x)}'

def succs(words, pc, n, squash):
    x = words[pc]
    if x == 0x00400000: return [pc + 1] if pc + 1 < n else []
    o = op(x)
    if o in (0x30, 0x31):
        d = disp(x); t = pc + d
        e = [t] if 0 <= t < n else []
        if o == 0x30 or d <= 0 or pc in squash:
            if pc + 1 < n: e.append(pc + 1)
        return e
    return [pc + 1] if pc + 1 < n else []

def reach(words, n, roots, squash):
    seen, st = list(roots), set(roots)
    while seen:
        pc = seen.pop()
        for s in succs(words, pc, n, squash):
            if s not in st: st.add(s); seen.append(s)
    return st

LOGDIRS = [os.path.expanduser(p) for p in
           ("~/hevc-runs", "~/hevc-unattended", os.path.join(ROOT, "testdata"),
            "~/.hermes/cache/scratch/hevc-re", "~/.hermes/cache/scratch/hevc-t69",
            "~/work-journals")]
def mine():
    mpc = collections.Counter()
    for d in LOGDIRS:
        for f in glob.glob(os.path.join(d, "**"), recursive=True):
            if not os.path.isfile(f): continue
            try: txt = open(f, errors="ignore").read()
            except Exception: continue
            mpc.update(int(x, 16) for x in re.findall(r"mpc=([0-9a-f]{4,5})", txt))
    return mpc

print('== A. ISA gate (critical rule) ==')
for k, p in IMGS.items():
    ft = subprocess.run(['file', '-b', p], capture_output=True, text=True).stdout.strip()
    raw = open(p, 'rb').read()
    bad = sum(1 for i in range(0, len(raw), 4) if (struct.unpack_from('<I', raw, i)[0] >> 28) != 0)
    assert bad == 0, f'{k}: {bad} top4 violations'
    print(f'  {k}: file="{ft}" {len(raw)//4} words top4==0 PASS (extent {EXTENT[k]:#x})')

print('\n== B. DECODE_SIZE 0xc35c-0x35f access census (M1 masked-byte) ==')
sites = {}
for k in W:
    ws, n = W[k], EXTENT[k]
    rd = [(i, op(ws[i]), imm(ws[i]) & 0x7fff) for i in range(n) if op(ws[i]) in READS and (imm(ws[i]) & 0x7fff) in LANES]
    wr = [(i, op(ws[i]), imm(ws[i]) & 0x7fff) for i in range(n) if op(ws[i]) in WRITES and (imm(ws[i]) & 0x7fff) in LANES]
    old = [i for i in range(n) if A(ws[i]) == 0x35c]  # old-convention control
    sites[k] = (rd, wr)
    print(f'  {k}: READS {len(rd)} {[hex(i) for i,_,_ in rd]}  WRITES {len(wr)} {[hex(i) for i,_,_ in wr]}'
          f'  | old-A-convention hits: {len(old)} {old[:6]}')

print('\n== C. per-read-site dataflow windows ==')
for k in W:
    ws, n = W[k], EXTENT[k]
    for (pc, o, lane) in sites[k][0]:
        rD = rr(ws[pc])
        print(f'  --- {k} @{pc:#06x} (LD r{rD}) ---')
        for j in range(max(0, pc - 6), min(n, pc + 9)):
            mark = ' <<<' if j == pc else ''
            print(f'    {j:#06x}: {dis1(ws[j], j)}{mark}')
        # consumers of rD downstream
        cons = []
        for j in range(pc + 1, min(n, pc + 24)):
            x = ws[j]
            oo = op(x)
            if oo in WRITES and rr(x) == rD:
                cons.append(f'ST@{j:#x} -> {nm(x) or hex(byte_of(x))}')
            elif oo == 0x1e and rr(x) == rD:
                cons.append(f'EXTR@{j:#x}')
            elif oo in (0x11, 0x12, 0x13) and rr(x) == rD:
                cons.append(f'ALU@{j:#x}')
            elif oo in (0x30, 0x31) and j > pc and ws[j-1] and op(ws[j-1]) in (0x11, 0x12, 0x13):
                cons.append(f'branch@{j:#x} after ALU@{j-1:#x}')
        print(f'    consumers(24w): {cons if cons else "NONE (value discarded or consumed >24w away)"}')

print('\n== D. reachability under R17 final model ==')
for k in W:
    ws, n = W[k], EXTENT[k]
    roots = {0, VEC_HEADS[k][1], VEC_HEADS[k][2]}
    R = reach(ws, n, roots, SQUASH[k])
    for (pc, o, lane) in sites[k][0] + sites[k][1]:
        print(f'  {k} site {pc:#06x}: {"REACHABLE" if pc in R else "dead"}')

print('\n== E. mpc corpus hits near sites (blob_12-era corpus) ==')
mpc = mine()
print(f'  corpus: {sum(mpc.values())} samples, {len(mpc)} distinct')
for (pc, o, lane) in sites['blob_12'][0] + sites['blob_12'][1]:
    hits = {p: c for p, c in mpc.items() if abs(p - pc) <= 12}
    print(f'  blob_12 site {pc:#06x}: corpus hits within +/-12: {hits if hits else "none"}')

print('\n== F. host-side DECODE_SIZE discipline ==')
vh = os.path.expanduser('~/.hermes/cache/scratch/hevc-re/vh265.c')
if os.path.exists(vh):
    txt = open(vh, errors='ignore').read().splitlines()
    hits = [(i+1, l.strip()) for i, l in enumerate(txt) if re.search(r'DECODE_SIZE|SCRATCH_N', l)]
    print(f'  vh265.c DECODE_SIZE/SCRATCH_N lines ({len(hits)}):')
    for i, l in hits[:24]: print(f'    :{i}: {l}')
else:
    print('  vh265.c NOT in scratch (pruned)')
ko = os.path.expanduser('~/Code/tvbox-extract/h265ko.dis')
if os.path.exists(ko):
    txt = open(ko, errors='ignore').read().splitlines()
    hits = [(i+1, l.strip()) for i, l in enumerate(txt) if re.search(r'0x30d7|SCRATCH_N|DECODE_SIZE', l)]
    print(f'  h265ko.dis SCRATCH_N(0x30d7) refs ({len(hits)}):')
    for i, l in hits[:16]: print(f'    :{i}: {l}')
cc = os.path.join(ROOT, 'src/drivers/media/platform/amlogic/meson-vdec/codec_hevc.c')
if not os.path.exists(cc):
    cc = glob.glob(os.path.join(ROOT, '**/codec_hevc.c'), recursive=True)
    cc = cc[0] if cc else None
if cc:
    txt = open(cc, errors='ignore').read().splitlines()
    hits = [(i+1, l.strip()) for i, l in enumerate(txt) if re.search(r'DECODE_SIZE|add_decode_size', l)]
    print(f'  our codec_hevc.c ({os.path.relpath(cc, ROOT)}) DECODE_SIZE lines ({len(hits)}):')
    for i, l in hits[:20]: print(f'    :{i}: {l}')
