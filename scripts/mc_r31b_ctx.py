#!/usr/bin/env python3
# R31b — context dumps for the B-bit3 adjudication: PARSER_INT_STATUS B=8 tests,
# AMR2 B=9 tests, element-read command sites, and the guard block.
import struct, os, sys
ROOT = os.path.expanduser('~/Code/meson-vdec-hevc')
IMGS = {'golden': os.path.expanduser('~/Code/amrisc-re/gxl_hevc.bin'),
        'blob_12': os.path.expanduser('~/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin'),
        'v0.4': os.path.join(ROOT, 'fw/gxl_hevc_v0.4_2025.bin')}
def load(p):
    raw = open(p, 'rb').read()
    return [struct.unpack_from('<I', raw, i)[0] & 0x0fffffff for i in range(0, len(raw), 4)]
WS = {k: load(p) for k, p in IMGS.items()}
op = lambda x: (x >> 22) & 0x3f
Bf = lambda x: (x >> 5) & 0xf
rr = lambda x: x & 0x1f
imm = lambda x: (x >> 6) & 0xffff
m1 = lambda x: 0xc000 + (imm(x) & 0x7fff)
NAMES = {0x18:'ST.w', 0x19:'LD.w', 0x1a:'LI', 0x1b:'ORhi', 0x1c:'MASK', 0x1d:'UNMASK',
         0x1e:'LD.b', 0x1f:'TEST.b', 0x20:'TEST', 0x34:'MSP', 0x33:'WAIT', 0x01:'RTI',
         0x30:'b.cond', 0x31:'b', 0x0e:'ALU1e', 0x09:'ALU9', 0x08:'ALU8', 0x0b:'ALUb',
         0x0d:'ALUd', 0x0a:'ALUa', 0x0c:'ALUc', 0x0f:'ALUf', 0x11:'ST.lane', 0x10:'LD.lane',
         0x15:'ST15', 0x16:'ST16', 0x24:'ST24', 0x25:'ST25', 0x26:'ST26', 0x27:'ST27',
         0x28:'ST28', 0x29:'ST29', 0x2a:'ST2a', 0x2b:'ST2b', 0x02:'ALU2', 0x03:'ALU3',
         0x04:'ALU4', 0x05:'ALU5', 0x06:'ALU6', 0x07:'ALU7', 0x00:'nop?'}
def line(k, i):
    w = WS[k][i]; o = op(w)
    s = f'  0x{i:04x} {w:08x} {NAMES.get(o, f"op{o:02x}")}'
    if o in (0x30, 0x31):
        d = (imm(w) >> 0) & 0x1fff
        if d >= 0x1000: d -= 0x2000
        s += f' r{rr(w)} -> 0x{(i + d) & 0xfff:04x}'
    elif o in (0x18, 0x19, 0x1e, 0x1f, 0x20, 0x10, 0x11, 0x15, 0x16, 0x1c, 0x1d, 0x38, 0x3c):
        extra = f' [0x{m1(w):05x}]' if o not in (0x1c, 0x1d) else f' irq{imm(w)}'
        s += f' r{rr(w)}{extra}' + (f' B={Bf(w)}' if o in (0x1f, 0x20) else '')
    elif o == 0x1a:
        s += f' r{rr(w)}, {imm(w):#x}'
    elif o == 0x1b:
        s += f' r{rr(w)}, {imm(w):#x}<<16'
    else:
        s += f' r{rr(w)} B={Bf(w)} A={imm(w):#x}'
    return s
def dump(k, lo, hi, label):
    print(f'== {k} 0x{lo:04x}-0x{hi:04x} — {label} ==')
    for i in range(lo, hi + 1):
        print(line(k, i))
    print()
# blob_12: PARSER_INT_STATUS tests + element-read commands + guard block
dump('blob_12', 0x283, 0x29c, 'vector/parse region w/ PARSER_INT_STATUS B=8 test @0x289')
dump('blob_12', 0x7c4, 0x7d8, 'VLD region PARSER test @0x7ce')
dump('blob_12', 0x264, 0x280, 'element-read cmd writes 0x180/0x380 + ELEMENT_RESULT LDs')
dump('blob_12', 0xaa4, 0xac4, '0x180 write @0xaac + ELEMENT_RESULT LD @0xaba')
dump('blob_12', 0xf20, 0xf30, 'main dump guard block')
dump('blob_12', 0x44, 0x58, 'AMR2 B=9 tests @0x48/0x4d/0x51')
dump('blob_12', 0x224, 0x240, 'live-in ST @0x229 + ALU9 @0x23a on SHIFT_COMMAND')
