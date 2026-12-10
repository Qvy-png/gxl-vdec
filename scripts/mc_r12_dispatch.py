#!/usr/bin/env python3
# R12 — DEC_STATUS dispatch model: static branch-encoding audit + DEC_STATUS access
# inventory + EMPIRICAL (st, mpc) correlation mined from board logs.
#
# Models consumed (all previously validated):
#  - R2 address model: imm16 = (w>>6)&0xffff = byte operand; loads = ops 0x18/0x19/0x20
#    with bit15 clear (0x300..0xfff -> 0xc000+addr); MMIO stores = ops 0x24-0x2f with
#    bit15 set (byte addr 0xc000+(imm&0x7fff)); LI = op 0x1a value=A.
#  - R10 branch model: op30/op31 disp = bits 18:6, 13-bit signed, words, target = pc+disp.
#    NEW this step: condition-class field = bits 21:19 (op31 always 7, op30 always 0
#    across 1242 branch sites in 3 images; one v0.4 anomaly cc=2 at 0x73).
# ISA gate (top4==0) is re-verified before any decode, per loop doctrine.
import struct, re, glob, collections, sys, os

IMGS = {
    'golden':  os.path.expanduser('~/Code/amrisc-re/gxl_hevc.bin'),
    'blob_12': os.path.expanduser('~/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin'),
    'v0.4':    os.path.expanduser('~/Code/meson-vdec-hevc/fw/gxl_hevc_v0.4_2025.bin'),
}
LOGDIRS = [os.path.expanduser(p) for p in
           ('~/Code/meson-vdec-hevc/testdata', '~/hevc-runs', '~/hevc-unattended')]

def load(p):
    raw = open(p, 'rb').read()
    return [struct.unpack_from('<I', raw, i)[0] & 0x0fffffff for i in range(0, len(raw), 4)]

def imm16(w): return (w >> 6) & 0xffff

print('== 0. ISA gate (critical rule: verify before disassembling) ==')
imgs = {}
for k, p in IMGS.items():
    raw = open(p, 'rb').read()
    bad = sum(1 for i in range(0, len(raw), 4) if (struct.unpack_from('<I', raw, i)[0] >> 28) != 0)
    n = len(raw) // 4
    assert bad == 0, f'{k}: {bad} top4-violations — NOT AMRISC, abort'
    imgs[k] = load(p)
    print(f'  {k}: {n} words, top4==0 PASS ({n}/{n})')

print('\n== 1. Branch condition-class field audit (bits 21:19 of op30/op31) ==')
for k, ws in imgs.items():
    cc = collections.defaultdict(collections.Counter)
    for i, w in enumerate(ws):
        op = (w >> 22) & 0x3f
        if op in (0x30, 0x31):
            cc[op][(w >> 19) & 7] += 1
            # bit5 and r[4:0] must be 0 for the model to be clean
            assert (w >> 5) & 1 == 0 and (w & 0x1f) == 0, f'{k}@{i:#x} branch r/bit5 nonzero'
    for op in (0x30, 0x31):
        tot = sum(cc[op].values())
        print(f'  {k} op{op:02x}: {tot} sites, cc distribution {dict(cc[op])}')

print('\n== 2. DEC_STATUS access inventory (R2 imm16 model) ==')
for k, ws in imgs.items():
    ld, st0, st1 = [], [], []
    for i, w in enumerate(ws):
        op = (w >> 22) & 0x3f
        im = imm16(w)
        if op in (0x18, 0x19, 0x20) and im == 0x300: ld.append(i)
        if 0x24 <= op <= 0x2f and im == 0x8300: st0.append(i)
        if 0x24 <= op <= 0x2f and im == 0x8301: st1.append(i)
    print(f'  {k}: DEC_STATUS word-loads x{len(ld)} {ld}')
    print(f'  {k}: DEC_STATUS(0xc300) MMIO stores x{len(st0)}')
    print(f'  {k}: DEC_STATUS byte-1 (0xc301) stores x{len(st1)} {st1}')

print('\n== 3. Board-log (st, mpc) mining — empirical dispatch correlation ==')
pat = re.compile(r'(?<![a-z])st=([0-9a-f]{2})\b.*?mpc=([0-9a-f]{4,6})\b')
pat_intr = re.compile(r'intr=([0-9a-f]{3})\b.*?(?<![a-z])st=([0-9a-f]{2})\b')
pairs = collections.Counter()
intr_st = collections.Counter()
nsamples = 0
nfiles = 0
for d in LOGDIRS:
    for f in glob.glob(os.path.join(d, '*.txt')) + glob.glob(os.path.join(d, '*.log')):
        try: txt = open(f, errors='replace').read()
        except OSError: continue
        hit = False
        for m in pat.finditer(txt):
            pairs[(int(m.group(1), 16), int(m.group(2), 16))] += 1
            nsamples += 1; hit = True
        for m in pat_intr.finditer(txt):
            intr_st[(m.group(1), int(m.group(2), 16))] += 1; hit = True
        if hit: nfiles += 1
print(f'  mined {nsamples} (st,mpc) samples from {nfiles} log files')

# blob_12 static region map (from R2/R8/R10/R11 docs)
REGIONS = [
    (0x0027, 0x00f6, 'wake+dispatch chain (post-wait@0x26)'),
    (0x0140, 0x017f, 'service/RPM staging seg 0x12a-0x16e'),
    (0x0180, 0x01fb, 'geometry/IPP config segs'),
    (0x01dc, 0x01ea, 'idle-poll variant (0x1dd/0x1e0/0x1ea)'),
    (0x0206, 0x0272, 'wait@0x206/0x20b region'),
    (0x0273, 0x0275, 'idle-return head 0x273 -> wait@0x26'),
    (0x0276, 0x02ff, 'service handlers A'),
    (0x0300, 0x03ff, 'service handlers B (0x3ee-0x3fe idle-poll variant)'),
    (0x0400, 0x06e7, 'handlers C (0x409/0x413/0x53d/0x55b/0x5c1/0x5e2-0x6b0 dump)'),
    (0x06e8, 0x0701, 'VLD shift-refill loop (SHIFTED_DATA x120)'),
    (0x0702, 0x076f, 'handlers D'),
    (0x0770, 0x0771, 'DEC_STATUS self-spin (0x771 disp=0)'),
    (0x0772, 0x08f6, 'handlers E (0x882/0x8a1/0x8b0/0x8f4 gate targets)'),
    (0x08f7, 0x0f2e, 'handlers F (0xb13 parse-echo, 0xd17 done-bkpg...)'),
    (0x0f2f, 0x0f33, 'done region'),
    (0x0f34, 0x0fff, 'tail (SAO poll seg 0xf3a, 0xf96 DEC_STATUS read)'),
]
def region(mpc):
    for lo, hi, nm in REGIONS:
        if lo <= mpc <= hi: return nm
    return 'other'

print('\n  (st, mpc-region) joint table:')
joint = collections.defaultdict(collections.Counter)
for (st, mpc), n in pairs.items():
    joint[st][region(mpc)] += n
for st in sorted(joint):
    tot = sum(joint[st].values())
    tops = ', '.join(f'{r} x{c}' for r, c in joint[st].most_common(4))
    print(f'   st={st:#04x} x{tot:<5} -> {tops}')

print('\n  top raw (st, mpc) pairs:')
for (st, mpc), n in pairs.most_common(15):
    print(f'   st={st:#04x} mpc={mpc:#06x} x{n}  [{region(mpc)}]')

print('\n  (intr, st) joint (host-command context at park):')
for (intr, st), n in intr_st.most_common(12):
    print(f'   intr={intr} st={st:#04x} x{n}')
