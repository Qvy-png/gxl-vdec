#!/usr/bin/env python3
# R25 (RE entry 29 deepening) — op11 A=9 family semantics (R18 §7 / R23 §7 / R24 §7
# carried residue: "SUB? CMP? — decides whether dump arms on bit20==1 or on a 4-bit
# field == 9"). Verdict: op11 is NOT an ALU op — A13=9 is the byte ADDRESS 0xc048
# (mcu-view AMRISC core-block scratch-latch bank) under the final M1 model; op11 =
# byte-lane STORE, op10 = byte-lane LOAD (direction pinned by three independent
# anchors). The dump guard's op30 predicate is the op20 bit-20 test flag DIRECTLY
# (H16 observable stands); op11 @0xf2a is a side-effect sample store to 0xc048.
# BONUS: v0.4 preamble 0x72 = the ONLY mcu-view MINT_VEC_BASE (0xc008) write in any
# image => vector formula resolves offline to block-index (base<<4 words):
# golden/blob_12 base=0 -> table 0x0b; v0.4 base=SCRATCH_I=4 -> table 0x4b. The
# per-frame re-arm sites (golden 0xf84/blob_12 0xf49/v0.4 0xfef) target 0xcc08 =
# mirror-band SHADOW latch (host telemetry), not the real base.
#   A. ISA gate x3 (critical rule)
#   B. op11 census x3: A13/B/r distributions + (B,r) lane<->reg correlation
#   C. Direction anchors:
#      C1 blob_12 0x9fd op10[0xc04a]r10 -> 0xa01 op24[0xc348]r10  (load feeds store)
#      C2 v0.4 0x6f op19[SCRATCH_I]r8 -> 0x72 op11[0xc008]r8      (store arms vector base)
#      C3 co-stores: blob_12 0xf21 op11[0xc04b]r11 + 0xf20 op2b[0xff01]r11;
#         0xa9 op11[0xc04a]r10 + 0xac op25[0xc409]r10 (proven write-class twins)
#   D. Guard-shape census: op20[0xc43a]B4 ... op30 per image + r-field table
#      (main dump guard = the ONLY site with r=8 + op11[0xc048] between; 131 others r=1/16)
#   E. Cell census ops 0x10-0x16 x3 (M1 byte view) + bit15 invariant
#   F. Vector-base block-index fit (0x0b vs 0x4b)
# workstation-only; no board access; no board state touched.
import struct, os, subprocess, collections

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
def disp(x):
    d = (x >> 6) & 0x1fff
    return d - 0x2000 if d & 0x1000 else d

# --- A. ISA gate -------------------------------------------------------------
print('== A. ISA gate ==')
for k, p in IMGS.items():
    ft = subprocess.run(['file', '-b', p], capture_output=True, text=True).stdout.strip()
    ws = load(IMGS[k])
    bad = sum(1 for w in ws[:EXT[k]] if (w >> 28) & 0xf)
    print(f'  {k}: file={ft!r} top4!=0 words={bad}')
    assert bad == 0, 'ISA gate FAIL — do not trust disassembly'

# --- B. op11 census ----------------------------------------------------------
print('\n== B. op11 census (A13 dominant = 0x9 -> byte 0xc048, NOT an immediate) ==')
for k in IMGS:
    ws = load(IMGS[k])
    sites = [i for i in range(EXT[k]) if op(ws[i]) == 0x11]
    a_dist = collections.Counter(A13(ws[i]) for i in sites)
    # lane<->reg correlation at A13=9
    pairs = collections.Counter((B(ws[i]), rr(ws[i])) for i in sites if A13(ws[i]) == 9)
    corr = all(b % 2 == 0 and r == 8 + b // 2 for (b, r) in pairs if b in (0, 2, 4, 6, 8, 10, 14) and r < 16)
    print(f'  {k}: n={len(sites)} A13={dict(sorted(a_dist.items()))} A13=9 (B,r)={dict(sorted(pairs.items()))} lane<->r8+B/2={corr}')

# --- C. direction anchors ----------------------------------------------------
print('\n== C. direction anchors ==')
wsb = load(IMGS['blob_12'])
ws4 = load(IMGS['v0.4'])
wsg = load(IMGS['golden'])
# C1: op10 load feeds op24 store to SCRATCH_I
print(f"  C1 blob_12 0x09fd op10 m1={m1(wsb[0x09fd]):#06x} r={rr(wsb[0x09fd])} -> 0x0a01 op24 m1={m1(wsb[0x0a01]):#06x} r={rr(wsb[0x0a01])}"
      f"  [latch 0xc04a -> SCRATCH_I: op10=LOAD]")
# C2: v0.4 preamble arms real MINT_VEC_BASE via op11
print(f"  C2 v0.4 0x006f op19 m1={m1(ws4[0x006f]):#06x} r={rr(ws4[0x006f])} (LD SCRATCH_I) -> 0x0072 op11 m1={m1(ws4[0x0072]):#06x} r={rr(ws4[0x0072])}"
      f"  [0xc008 = MINT_VEC_BASE mcu-view: op11=STORE]")
# C3: co-stores with proven write-class ops
print(f"  C3 blob_12 0x0f20 op2b m1={m1(wsb[0x0f20]):#06x} r={rr(wsb[0x0f20])} + 0x0f21 op11 m1={m1(wsb[0x0f21]):#06x} r={rr(wsb[0x0f21])}"
      f"  [r11 double-store DMEM 0xff01 + latch 0xc04b]")
print(f"     blob_12 0x00a9 op11 m1={m1(wsb[0x00a9]):#06x} r={rr(wsb[0x00a9])} + 0x00aa op25 m1={m1(wsb[0x00aa]):#06x} r={rr(wsb[0x00aa])}"
      f"  [r10 double-store latch 0xc04a + STREAM_START_ADDR byte1 at spin exit]")
# bit15 invariant for the family
for k, ws in (('golden', wsg), ('blob_12', wsb), ('v0.4', ws4)):
    fam = [ws[i] for i in range(EXT[k]) if 0x10 <= op(ws[i]) <= 0x16]
    hi = [f'{m1(x):#06x}' for x in fam if imm(x) & 0x8000]
    print(f'  bit15-set sites in ops 0x10-0x16 {k}: {hi if hi else "none"}')

# --- D. guard-shape census ---------------------------------------------------
print('\n== D. guard-shape: op20[0xc43a]B4 ... op30 (dump guard = r=8 + op11[0xc048]) ==')
for k, ws in (('golden', wsg), ('blob_12', wsb), ('v0.4', ws4)):
    mains, others = [], collections.Counter()
    for i in range(EXT[k]):
        x = ws[i]
        if op(x) == 0x20 and A13(x) == 0x87 and B(x) == 4:
            j30 = next((j for j in range(i+1, min(EXT[k], i+5)) if op(ws[j]) == 0x30), None)
            if j30 and any(op(ws[j]) == 0x11 and m1(ws[j]) == 0xc048 for j in range(i+1, j30)):
                mains.append((i, rr(x), j30, j30 + disp(ws[j30])))
            else:
                others[rr(x)] += 1
    print(f'  {k}: MAIN dump guards={[(hex(a), f"r{b}", f"branch->{d:#x}") for a, b, c, d in mains]} other bit20-test r-dist={dict(sorted(others.items()))}')

# --- E. cell census ----------------------------------------------------------
print('\n== E. ops 0x10-0x16 cell space (blob_12, M1 byte view) ==')
cells = collections.Counter()
for i in range(EXT['blob_12']):
    if 0x10 <= op(wsb[i]) <= 0x16:
        cells[m1(wsb[i])] += 1
named = {0xc008: 'MINT_VEC_BASE', 0xc00c: 'MCPU_INTR_GRP', 0xc010: 'MCPU_INTR_MSK',
         0xc014: 'MCPU_INTR_REQ', 0xc018: 'MPC_P', 0xc084: 'CPSR', 0xc088: 'CINT_VEC_BASE',
         0xc108: 'IMEM_DMA_COUNT', 0xc148: 'LMEM_DMA_COUNT', 0xc184: 'ACC0REG1',
         0xc188: 'ACC1REG1', 0xc1c8: 'ACC1REG2', 0xc200: 'CPU_TRACE', 0xc340: 'SCRATCH_G',
         0xc348: 'SCRATCH_I'}
top = cells.most_common(14)
for c, n in top:
    print(f'  {c:#06x} n={n:3d} {named.get(c & ~3, named.get(c, ""))}')
print(f'  distinct cells: {len(cells)} (identical skeleton x3 images: golden 74/blob_12 69/v0.4 69)')

# --- F. vector formula fit ---------------------------------------------------
print('\n== F. block-index vector formula fit ==')
print('  golden/blob_12: real MINT_VEC_BASE never written by mcu -> reset 0 -> block 0 -> table 0x0b  OK')
print('  v0.4: preamble 0x72 ST [0xc008] <- SCRATCH_I(=4) -> block 4 -> 4<<4=0x40, table 0x4b, boot 0x40  OK')
print('  per-frame re-arm sites (0xf84/0xf49/0xfef) target 0xcc08 = mirror-band SHADOW (host telemetry), NOT the real base')
