#!/usr/bin/env python3
# R31 — TXHD->GXL field-transfer audit + op20 bit-order pinning.
# Closes R19/R23 carried residues: (a) does the TXHD secure_apb field map for
# HEVC_SHIFT_COMMAND (word 0x310e) transfer to GXL, and (b) is the op20/op1f
# B field LSB-first-within-byte (lane*8+B) or MSB-first (lane*8+(7-B))?
# Anchors: vendor vh265.c PARSER_INT_STATUS bit-6 watchdog (externally pinned),
# mcu ST values vs TXHD element-read fields, defined-field coverage census.
import struct, os, re, collections, hashlib

ROOT = os.path.expanduser('~/Code/meson-vdec-hevc')
IMGS = {
 'golden':  os.path.expanduser('~/Code/amrisc-re/gxl_hevc.bin'),
 'blob_12': os.path.expanduser('~/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin'),
 'v0.4':    os.path.join(ROOT, 'fw/gxl_hevc_v0.4_2025.bin'),
}
EXT = {'golden': 4096, 'blob_12': 4096, 'v0.4': 0x10d7}
MD5_PINS = {'golden': '3a18630b', 'blob_12': '7add9348', 'v0.4': 'e6d0e1ae'}

def load(p):
    raw = open(p, 'rb').read()
    return [struct.unpack_from('<I', raw, i)[0] & 0x0fffffff for i in range(0, len(raw), 4)]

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

# ---- parse GXL vendor hevc_regs.h: word index -> name ----
gxl = {}
for line in open(os.path.join(ROOT, 'external/vendor-regs/hevc_regs.h')):
    m = re.match(r'#define\s+(HEVC_\w+)\s+0x([0-9a-fA-F]+)\s*$', line.strip())
    if m:
        gxl[int(m.group(2), 16)] = m.group(1)
print(f'  GXL hevc_regs.h: {len(gxl)} named words')

# ---- parse TXHD field map: word -> list of (hi, lo, name) ----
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
        w = int(m.group(1), 16)
        txhd[w] = pend
        pend = []
    elif s.startswith('#define'):
        pend = []
print(f'  TXHD field map: {len(txhd)} registers with bitfields')

def fields_at(word, bit):
    """TXHD field name covering `bit` of word-index `word`, or None."""
    for hi, lo, name in txhd.get(word, []):
        if lo <= bit <= hi:
            return name
    return None

# ---- bit-test census: op20 (0x20) + op1f (0x1f) ----
print('\n== 1. (lane, B) joint distribution of bit-test sites, per image ==')
for k in IMGS:
    dist = collections.Counter()
    for i in range(EXT[k]):
        o = op(WS[k][i])
        if o in (0x20, 0x1f):
            dist[(m1(WS[k][i]) & 3, B(WS[k][i]))] += 1
    lanes = collections.defaultdict(list)
    for (lane, b), n in sorted(dist.items()):
        lanes[lane].append((b, n))
    print(f'  {k}: ' + ' | '.join(
        f'lane{lane}: B in [{min(b for b,_ in bs)}..{max(b for b,_ in bs)}] ({sum(n for _,n in bs)} sites)'
        for lane, bs in sorted(lanes.items())))
    allB = sorted({b for (_, b) in dist})
    print(f'    distinct B values overall: {allB}')

# ---- named-register coverage scoring: LSB-first vs MSB-first ----
print('\n== 2. defined-field coverage of every bit-test on a TXHD-mapped register ==')
lsb_hit = lsb_miss = msb_hit = msb_miss = 0
disc = []
for k in ('blob_12',):   # full census on blob_12 (board fw), spot-check others later
    for i in range(EXT[k]):
        w = WS[k][i]
        o = op(w)
        if o not in (0x20, 0x1f):
            continue
        byte = m1(w)
        word = byte >> 2
        if word not in gxl or word not in txhd or not txhd[word]:
            continue
        lane = byte & 3; b = B(w)
        lsb_bit = lane * 8 + b
        msb_bit = lane * 8 + (7 - b)
        fl = fields_at(word, lsb_bit) if lsb_bit <= 31 else None
        fm = fields_at(word, msb_bit) if msb_bit <= 31 else None
        if fl: lsb_hit += 1
        else:  lsb_miss += 1
        if fm: msb_hit += 1
        else:  msb_miss += 1
        if bool(fl) != bool(fm):
            disc.append((k, i, gxl[word], hex(byte), b, lsb_bit, fl, msb_bit, fm))
print(f'  blob_12 tests on TXHD-mapped regs: LSB-first defined {lsb_hit} / undefined {lsb_miss}'
      f'  ||  MSB-first defined {msb_hit} / undefined {msb_miss}')
print(f'  DISCRIMINATING sites ({len(disc)}):')
for t in disc[:25]:
    print(f'    {t[0]} pc=0x{t[1]:04x} {t[2]} byte={t[3]} B={t[4]}: LSB->{t[5]} [{t[6]}] vs MSB->{t[7]} [{t[8]}]')

# ---- PARSER_INT_STATUS (0xc484, word 0x3121) anchor ----
print('\n== 3. PARSER_INT_STATUS 0xc484 bit-tests (vendor watchdog = bit 6, vh265.c:8238) ==')
print(f'  TXHD fields for 0x3121: {txhd.get(0x3121, "NONE")}')
for k in IMGS:
    for i in range(EXT[k]):
        w = WS[k][i]
        if op(w) in (0x20, 0x1f) and m1(w) in range(0xc484, 0xc488):
            lane = m1(w) & 3; b = B(w)
            print(f'  {k} pc=0x{i:04x} op={op(w):#04x} byte={m1(w):#x} B={b} -> LSB bit {lane*8+b} / MSB bit {lane*8+(7-b)}')

# ---- SHIFT_COMMAND full read/test census ----
print('\n== 4. SHIFT_COMMAND 0xc438-0xc43b test sites: (pc, lane, B) x3 images ==')
for k in IMGS:
    fam = collections.Counter(); arms = []
    for i in range(EXT[k]):
        w = WS[k][i]
        if op(w) in (0x20, 0x1f) and 0xc438 <= m1(w) <= 0xc43b:
            lane = m1(w) & 3; b = B(w)
            fam[(lane, b)] += 1
            if lane != 2:
                arms.append((i, op(w), lane, b))
    print(f'  {k}: family {dict(fam)}  non-lane-2 arms: {arms}')
    print(f'    TXHD 0x310e fields: {txhd.get(0x310e)}')

# ---- SHIFT_COMMAND ST values decoded against TXHD fields ----
print('\n== 5. op18 ST values on SHIFT_COMMAND decoded vs TXHD fields ==')
DEF_OPS = {0x19, 0x1a, 0x1b, 0x1e, 0x08, 0x09, 0x0b, 0x0d, 0x0e, 0x10}
BOUND = {0x30, 0x31, 0x33, 0x01, 0x34}
def trace_def(ws, i, reg, window=48):
    for j in range(i - 1, max(-1, i - window), -1):
        w = ws[j]; o = op(w)
        if o in BOUND: return ('live-in', None)
        if o in DEF_OPS and rr(w) == reg:
            if o == 0x1a: return ('LI', imm(w))
            if o == 0x1b: return ('LUI|', imm(w))
            if o in (0x19, 0x1e, 0x10): return ('LD', m1(w))
            return ('ALU', o)
    return ('exhausted', None)
def composed(ws, i, reg, depth=0):
    if depth > 3: return None
    kind, det = trace_def(ws, i, reg)
    if kind == 'LI': return det & 0xffff
    if kind == 'LUI|':
        lo = composed(ws, det0_i(ws, i, reg, det), reg, depth + 1) if False else None
        return None
    if kind == 'LD': return ('cell', det)
    return None
def det0_i(ws, i, reg, det):  # unused helper kept minimal
    return i
for k in IMGS:
    ws = WS[k]
    print(f'  {k}:')
    for i in range(EXT[k]):
        w = ws[i]
        if op(w) == 0x18 and 0xc438 <= m1(w) <= 0xc43b:
            kind, det = trace_def(ws, i, rr(w))
            val = det if kind == 'LI' else None
            if val is None:
                print(f'    pc=0x{i:04x} lane={m1(w)&3} src={kind} {det}')
                continue
            f = []
            for hi, lo, name in txhd.get(0x310e, []):
                v = (val >> lo) & ((1 << (hi - lo + 1)) - 1)
                if v: f.append(f'{name}={v:#x}')
            print(f'    pc=0x{i:04x} lane={m1(w)&3} value={val:#06x} -> {"; ".join(f) if f else "all-zero fields"}')

# ---- ELEMENT_RESULT traffic: does fw ever touch 0xc43c-0xc43f? ----
print('\n== 6. ELEMENT_RESULT 0xc43c-0xc43f traffic (read+write ops) x3 ==')
READ_OPS = {0x19, 0x1e, 0x10, 0x20, 0x1f}
WRITE_OPS = {0x18, 0x11, 0x15, 0x16, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2a, 0x2b, 0x2c, 0x2d, 0x2e, 0x2f}
for k in IMGS:
    rd = [(i, op(WS[k][i])) for i in range(EXT[k]) if op(WS[k][i]) in READ_OPS and 0xc43c <= m1(WS[k][i]) <= 0xc43f]
    wr = [(i, op(WS[k][i])) for i in range(EXT[k]) if op(WS[k][i]) in WRITE_OPS and 0xc43c <= m1(WS[k][i]) <= 0xc43f]
    print(f'  {k}: reads {rd[:8]}{"..." if len(rd)>8 else ""} ({len(rd)})  writes {wr[:8]}{"..." if len(wr)>8 else ""} ({len(wr)})')

# ---- guard family bit under both conventions, named ----
print('\n== 7. guard bit naming under both conventions ==')
for bit, conv in ((20, 'LSB-first'), (19, 'MSB-first')):
    print(f'  {conv}: word bit {bit} = {fields_at(0x310e, bit)}')
print('  TXHD full 0x310e map:', txhd.get(0x310e))
print('  TXHD full 0x310f map:', txhd.get(0x310f))
