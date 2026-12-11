#!/usr/bin/env python3
# R32b — CMD_FETCH 0xc450 transaction shape: context dump around every
# window-touching site in the parse-service regions + where the LI 0x1000
# mask is actually applied (which LD feeds it). Settles the H15
# "CMD_FETCH readback == 0x1000 proves write-strobe" expectation.
import struct, os, collections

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
def B(x):   return (x >> 5) & 0xf
def rr(x):  return x & 0x1f
def imm(x): return (x >> 6) & 0xffff
def m1(x):  return 0xc000 + (imm(x) & 0x7fff)

NAMES = {0x18:'ST', 0x19:'LD', 0x1a:'LI', 0x1b:'ORHI', 0x1e:'LDB', 0x1f:'TSTB',
         0x20:'TST', 0x10:'LDR', 0x11:'STR', 0x12:'ST12', 0x13:'ST13',
         0x15:'ST15', 0x16:'ST16', 0x30:'b.cond', 0x31:'b', 0x34:'MSP',
         0x1c:'MASK', 0x1d:'UNMASK', 0x38:'op38', 0x3c:'op3c', 0x01:'RTI?', 0x00:'nop?'}
def dis(w):
    o = op(w)
    if o == 0x33 and imm(w) == 0 and B(w) == 0: return 'WAIT'
    if o == 0x01 and imm(w) == 0 and B(w) == 0: return 'RTI'
    if o in (0x30, 0x31):
        d = imm(w) & 0x1fff
        if d >= 0x1000: d -= 0x2000
        return f'{NAMES.get(o,hex(o))} {d:+d}'
    if o in NAMES:
        a = NAMES[o]
        if o in (0x18, 0x19, 0x1e, 0x10, 0x11, 0x1f, 0x20) or 0x24 <= o <= 0x2f:
            return f'{a} r{rr(w)},[{m1(w):#x}]' + (f' B={B(w)}' if o in (0x1f, 0x20) else '')
        if o == 0x1a: return f'LI r{rr(w)},{imm(w):#x}'
        if o == 0x1b: return f'ORHI r{rr(w)},{imm(w):#x}<<16'
        return f'{a} r{rr(w)},{imm(w):#x} B={B(w)}'
    if 0x24 <= o <= 0x2f: return f'ST{o:02x} r{rr(w)},[{m1(w):#x}]'
    return f'op{o:02x} r{rr(w)},{imm(w):#x} B={B(w)}'

for k, p in IMGS.items():
    ws = load(p)
    print(f'\n===== {k} =====')
    # every site touching 0xc450-0xc453
    hits = [i for i in range(EXT[k]) if 0xc450 <= m1(ws[i]) <= 0xc453 and op(ws[i]) not in (0x30, 0x31)]
    print(f'  CMD_FETCH sites: {[hex(h) for h in hits]}')
    for h in hits:
        print(f'  --- context @0x{h:04x} ---')
        for j in range(max(0, h - 8), min(EXT[k], h + 10)):
            mark = '>>' if j == h else '  '
            print(f'  {mark} 0x{j:04x}: {dis(ws[j])}')
    # where is LI 0x1000 used?
    print('  LI 0x1000 consumers:')
    for i in range(EXT[k]):
        if op(ws[i]) == 0x1a and imm(ws[i]) == 0x1000:
            r = rr(ws[i])
            for j in range(i + 1, min(EXT[k], i + 12)):
                w = ws[j]
                if op(w) in (0x08, 0x09, 0x0b, 0x0d, 0x0e) and rr(w) != r:
                    pass
                if op(w) in (0x18, 0x11, 0x15, 0x16, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2a, 0x2b, 0x2c, 0x2d, 0x2e, 0x2f) and rr(w) == r:
                    print(f'    @0x{i:04x} LI -> consumed by ST @{j:04x} {dis(w)}')
                    break
                if op(w) in (0x30, 0x31):
                    print(f'    @0x{i:04x} LI -> branch @{j:04x} {dis(w)}')
                    break
