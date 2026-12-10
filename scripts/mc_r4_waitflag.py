#!/usr/bin/env python3
# R4 — locate the mcu's SCRATCH_E (WAIT_FLAG, DM imm 0x334) reads in blob_12
# and dump the surrounding code so we can see what the mcu branches on.
# ISA model per mc_regwrites.py: 28-bit words op[27:22] A[21:9] B[8:5] r[4:0];
# loads = ops 0x18/0x19 (bit15 of imm clear), imm16=(w>>6)&0xffff = byte off 0xc000.
import struct, sys

path = sys.argv[1] if len(sys.argv) > 1 else \
    "/home/qvy/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin"
fw = open(path, "rb").read()[:16384]
words = [struct.unpack_from("<I", fw, i)[0] & 0x0fffffff for i in range(0, len(fw), 4)]
N = len(words)

def fields(w):
    return (w >> 22) & 0x3f, (w >> 9) & 0x1fff, (w >> 5) & 0xf, w & 0x1f

def imm16(w):
    return (w >> 6) & 0xffff

def dis(i):
    w = words[i]
    op, A, B, r = fields(w)
    imm = imm16(w)
    if w == 0x0cc00000:
        return "WAIT"
    if op == 0x1a:
        return f"LI   r{r}, 0x{A:x}"
    if op in (0x18, 0x19, 0x1f, 0x20):
        kind = "LOAD" if not (imm & 0x8000) else "ST?"
        return f"{kind} r{r}, [0x{imm:04x}]" + (f" (0xc{imm:04x})" if 0x300 <= imm < 0x1000 and not (imm & 0x8000) else "")
    if op in range(0x24, 0x30):
        if imm & 0x8000:
            return f"STORE r{r}, [0x{imm & 0x7fff:04x}] (0xc{imm & 0x7fff:04x})"
        return f"DMEM r{r}, [0x{imm:04x}]"
    if op in (0x30, 0x31):
        t = A - (0x2000 if A & 0x1000 else 0)
        return f"BR{op-0x2f:x} -> 0x{i + t:x}"
    if op == 0x33:
        return "RTI/RET"
    return f"op{op:02x} A=0x{A:x} B=0x{B:x} r={r} imm=0x{imm:x}"

# find loads of 0x334 (SCRATCH_E / WAIT_FLAG)
hits = [i for i, w in enumerate(words)
        if (w >> 22) & 0x3f in (0x18, 0x19, 0x1f, 0x20)
        and imm16(w) == 0x334]
print(f"SCRATCH_E (0x334) load sites: {[hex(h) for h in hits]}")
for h in hits:
    lo, hi = max(0, h - 6), min(N, h + 14)
    print(f"\n--- context around 0x{h:x} ---")
    for i in range(lo, hi):
        mark = ">>" if i == h else "  "
        print(f"{mark} 0x{i:03x}: {dis(i)}   [{words[i]:07x}]")
