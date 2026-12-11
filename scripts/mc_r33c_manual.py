#!/usr/bin/env python3
# R33c — MANUAL_CMD injection shape under the CORRECTED model (R22/R28):
# imm16=(w>>6)&0xffff, byte=0xc000+(imm&0x7fff), op18=ST word, op19=LD word,
# op1a=LI r,imm16, op1b=OR r,imm16<<16. Verify: is the injected value 0xa41f
# (wall cmd) or 0x1483 (R15's old-A-field misread)?
import struct
IMAGES = {
    "golden":  "/home/qvy/Code/amrisc-re/gxl_hevc.bin",
    "blob_12": "/home/qvy/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin",
    "v0.4":    "/home/qvy/Code/meson-vdec-hevc/fw/gxl_hevc_v0.4_2025.bin",
}
def load(path, limit=16384):
    fw = open(path, "rb").read()[:limit]
    return [struct.unpack_from("<I", fw, i)[0] & 0x0fffffff for i in range(0, len(fw), 4)]
def fields(w): return (w >> 22) & 0x3f, (w >> 9) & 0x1fff, (w >> 5) & 0xf, w & 0x1f
def imm16(w):  return (w >> 6) & 0xffff

def d(w):
    op, A, B, r = fields(w)
    imm = imm16(w)
    if w == 0: return "nop/pad"
    if op == 0x33 and (w & 0x3ffff) == 0: return "WAIT"
    if op == 0x1a: return f"LI   r{r}, 0x{imm:x}"
    if op == 0x1b: return f"OR   r{r}, 0x{imm:x}<<16"
    if op == 0x18: return f"ST   r{r}, [0x{0xc000+(imm & 0x7fff):04x}]"
    if op == 0x19: return f"LD   r{r}, [0x{0xc000+(imm & 0x7fff):04x}]"
    if op in (0x30, 0x31):
        disp = imm & 0x1fff
        if disp & 0x1000: disp -= 0x2000
        return f"BR{op-0x2f:x} r{r} disp={disp:+d}"
    return f"op{op:02x} B={B} r={r} imm=0x{imm:x}"

for nm, path in IMAGES.items():
    words = load(path)
    # find ST/LD sites on 0xc4ac (MANUAL_CMD)
    sites = [i for i, w in enumerate(words)
             if fields(w)[0] in (0x18, 0x19) and 0xc000 + (imm16(w) & 0x7fff) == 0xc4ac]
    print(f"===== {nm}: MANUAL_CMD sites at {['0x%x' % s for s in sites]} =====")
    for s in sites:
        print(f"  --- context around 0x{s:04x} ---")
        for i in range(max(0, s - 4), min(len(words), s + 5)):
            mark = ">>" if i == s else "  "
            print(f"  {mark} 0x{i:04x}: {d(words[i])}")
    print()
