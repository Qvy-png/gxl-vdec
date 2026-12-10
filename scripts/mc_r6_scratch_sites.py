#!/usr/bin/env python3
# R6 — locate mcu reads of SCRATCH_D (0x334/SCALELUT), SCRATCH_E (0x338/WAIT_FLAG)
# and SCRATCH_F (0x33c/LMEM_DUMP_ADR) in an AMRISC blob and dump context.
# Vendor header is WORD-indexed: SCRATCH_D=0x30cd->byte 0xc334, E=0x30ce->0xc338,
# F=0x30cf->0xc33c. mcu DM imm16 = BYTE offset from 0xc000 (R2 model).
import struct, sys

path = sys.argv[1] if len(sys.argv) > 1 else \
    "/home/qvy/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin"
fw = open(path, "rb").read()[:16384]
words = [struct.unpack_from("<I", fw, i)[0] & 0x0fffffff for i in range(0, len(fw), 4)]
N = len(words)
TARGETS = {0x334: "SCRATCH_D/SCALELUT", 0x338: "SCRATCH_E/WAIT_FLAG", 0x33c: "SCRATCH_F/LMEM_DUMP_ADR"}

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
        kind = "STORE" if imm & 0x8000 else "LOAD"
        a = imm & 0x7fff
        return f"{kind} r{r}, [0x{a:04x}]" + (f" (0xc{a:04x})" if 0x300 <= a < 0x1000 and not imm & 0x8000 else "")
    if op in range(0x24, 0x30):
        if imm & 0x8000:
            return f"ST? r{r}, [0x{imm & 0x7fff:04x}]"
        return f"DMEM r{r}, [0x{imm:04x}]"
    if op in (0x30, 0x31):
        t = A - (0x2000 if A & 0x1000 else 0)
        return f"BR{op-0x2f:x} -> 0x{i + t:x}"
    if op == 0x33:
        return "RTI/RET"
    return f"op{op:02x} A=0x{A:x} B={B} r={r} imm=0x{imm:x}"

for tgt, name in TARGETS.items():
    hits = [i for i, w in enumerate(words)
            if (w >> 22) & 0x3f in (0x18, 0x19, 0x1f, 0x20)
            and imm16(w) == tgt]  # bit15 clear = read
    print(f"{name} (0x{tgt:03x}) READ sites: {[hex(h) for h in hits]}")
    for h in hits:
        lo, hi = max(0, h - 4), min(N, h + 8)
        print(f"--- context around 0x{h:x} ---")
        for i in range(lo, hi):
            mark = ">>" if i == h else "  "
            print(f"{mark} 0x{i:03x}: {dis(i)}   [{words[i]:07x}]")
