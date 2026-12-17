#!/usr/bin/env python3
# R23 (RE entry 27 deepening) — dump-guard cell identity ADJUDICATION under the final
# address model (R18/R19/R20 residue: "LMEM[0x87] b4" vs "0xc438 bit 4" — the two
# readings differ by exactly x8 because R18/R20 extracted A=bits21:9 while R19/R22
# extract imm16=bits21:6; the guard instruction has A13=0x87 AND B=4, i.e. bits 8:6=2).
#   A. ISA gate x3 (critical rule)
#   B. Guard-family census: op20 A13==0x87 per image -> lane/B distribution
#   C. MODEL DISCRIMINATOR: runtime-named anchors resolved under M1 (masked-byte,
#      lane in address) vs M2 (A13x8 word + B bit-in-halfword):
#      golden 0x770 DEC_STATUS poll, golden 0x3f0 STREAM_LEVEL, golden 0x3fc +
#      vector-ack 0x23 PARSER_INT_STATUS (Dec-9/T7 runtime story), blob_12 0x681
#      SCRATCH_F dump-preamble, H13 byte-1 store 0x8301 (M2-inexpressible).
#   D. Write census to SHIFT_COMMAND bytes 0xc438-3b (fw) -> bit 20 hardware-driven?
#   E. Guard block disasm blob_12 0xf26-0xf2b + branch target -> dump window 0x5e2
#   F. SHIFT_COMMAND field map from TXHD secure_apb carve (same IP word index)
# workstation-only; no board access.
import struct, os, subprocess, collections

ROOT = os.path.expanduser('~/Code/meson-vdec-hevc')
IMGS = {
 'golden':  os.path.expanduser('~/Code/amrisc-re/gxl_hevc.bin'),
 'blob_12': os.path.expanduser('~/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin'),
 'v0.4':    os.path.join(ROOT, 'fw/gxl_hevc_v0.4_2025.bin'),
}
EXT = {'golden': 4096, 'blob_12': 4096, 'v0.4': 0x10d7}
READS = {0x18, 0x19, 0x1f, 0x20}
WRITES = set(range(0x24, 0x30))

def load(p):
    raw = open(p, 'rb').read()
    return [struct.unpack_from('<I', raw, i)[0] & 0x0fffffff for i in range(0, len(raw), 4)]

def op(x):  return (x >> 22) & 0x3f
def A13(x): return (x >> 9) & 0x1fff
def B(x):   return (x >> 5) & 0xf
def rr(x):  return x & 0x1f
def imm(x): return (x >> 6) & 0xffff
def m1(x):  return 0xc000 + (imm(x) & 0x7fff)          # masked-byte (R22 final model)
def m2(x):  return 0xc000 + (((A13(x) << 3)) & 0x7fff) # word=A13x8, bits8:6 fold into B

# --- A. ISA gate -------------------------------------------------------------
print('== A. ISA gate ==')
for k, p in IMGS.items():
    ft = subprocess.run(['file', '-b', p], capture_output=True, text=True).stdout.strip()
    ws = load(IMGS[k])
    bad = sum(1 for w in ws[:EXT[k]] if (w >> 28) & 0xf)
    print(f'  {k}: file={ft!r} top4!=0 words={bad}')
    assert bad == 0

# --- B. guard family ---------------------------------------------------------
print('\n== B. op20 A13==0x87 guard family ==')
for k, p in IMGS.items():
    ws = load(p)
    g = [(i, imm(i and ws[i]) & 7, B(ws[i])) for i in range(EXT[k])
         if op(ws[i]) == 0x20 and A13(ws[i]) == 0x87]
    lanes = collections.Counter(l for _, l, _ in g)
    bs = collections.Counter(b for _, _, b in g)
    m1addr = m1(ws[g[0][0]]) if g else None
    print(f'  {k}: sites={len(g)} lane(bits8:6)={dict(lanes)} B={dict(bs)}'
          f'  -> M1 byte {m1addr:#06x}' if g else f'  {k}: no guard sites')
    for i, l, b in g:
        if l == 0:
            print(f'    lane0 site @{i:#06x} raw={ws[i]:07x} (M1=M2 word test bit0)')

# --- C. model discriminators -------------------------------------------------
print('\n== C. runtime-named anchors: M1 vs M2 ==')
anchors = [
    ('golden',  0x770, 'DEC_STATUS poll (host st= echo runtime-confirmed)'),
    ('golden',  0x3f0, 'STREAM_LEVEL load (Dec-9 final-state story)'),
    ('golden',  0x3fc, 'PARSER_INT_STATUS load (Dec-9 final-state, T7 pis=2 stuck)'),
    ('golden',  0x023, 'vector PARSER-IRQ ack LD 0xc484 (R14)'),
    ('blob_12', 0x023, 'vector PARSER-IRQ ack (R14)'),
    ('blob_12', 0x681, 'dump-preamble SCRATCH_F read (R7/R11: LMEM_DUMP_ADR)'),
    ('blob_12', 0xb40, 'DEC_STATUS echo store op29 0x8300 (R22 anchor 1)'),
]
for k, pc, why in anchors:
    x = load(IMGS[k])[pc]
    print(f'  {k} {pc:#06x} raw={x:07x} op{op(x):02x} B={B(x)}: M1->{m1(x):#06x} M2->{m2(x):#06x}  [{why}]')
# H13 byte-1 store family (M2 cannot express byte lanes):
ws = load(IMGS['blob_12'])
b1 = [i for i in range(EXT['blob_12']) if op(ws[i]) in WRITES and (imm(ws[i]) & 0x7fff) == 0x301]
print(f'  blob_12 stores to 0xc301 (H13 byte-1 channel): {len(b1)} sites — M2: 0x301%8={0x301%8} inexpressible')

# --- D. writes to SHIFT_COMMAND bytes ----------------------------------------
print('\n== D. fw writes to 0xc438-3b (SHIFT_COMMAND bytes) ==')
for k, p in IMGS.items():
    ws = load(p)
    w = [(i, op(ws[i]), imm(ws[i]) & 0x7fff) for i in range(EXT[k])
         if op(ws[i]) in WRITES and (imm(ws[i]) & 0x7fff) in (0x438, 0x439, 0x43a, 0x43b)]
    print(f'  {k}: {w if w else "NONE"}')

# --- E. guard block disasm ----------------------------------------------------
print('\n== E. blob_12 done-guard block 0xf26-0xf2b ==')
ws = load(IMGS['blob_12'])
for i in range(0xf26, 0xf2c):
    x = ws[i]
    extra = ''
    if op(x) in (0x30, 0x31):
        d = (x >> 6) & 0x1fff
        if d & 0x1000: d -= 0x2000
        extra = f' -> {i+d:#06x}'
    print(f'  {i:#06x} raw={x:07x} op{op(x):02x} A13={A13(x):#05x} B={B(x)} r={rr(x)}'
          f' M1={m1(x):#06x}{extra}')

# --- F. SHIFT_COMMAND field map -----------------------------------------------
print('\n== F. SHIFT_COMMAND field map (TXHD secure_apb carve, word 0x310e == GXL) ==')
hdr = os.path.join(ROOT, 'external/vendor-regs/secure_apb-hevc-txhd.h')
txt = open(hdr).read()
i = txt.find('#define HEVC_SHIFT_COMMAND')
print('  ' + txt[max(0, i-260):i+21].replace('\n', '\n  '))
print('  => guard M1 byte 0xc43a bit4 = word bit 20 = element_read_data[31:24] LSB')
print('  => refuted M2 reading word bit 4 = shift_bits[4] (vendor SEI pop value 16)')
