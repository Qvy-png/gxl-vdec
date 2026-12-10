#!/usr/bin/env python3
# AMRISC v26 firmware scanner for gxl_hevc.bin (16KB GXL slice)
# ISA model (from skill Dec-7-2 notes): 28-bit instrs; op=(w>>22)&0x3f,
# imm16=(w>>6)&0xffff, bit15 of imm = write flag; memory operands are BYTE
# offsets from 0xc000. ops 0x18/0x19/0x1f/0x20 read-ish, 0x24-0x2f write-ish,
# 0x30/0x31 branches (imm13 signed), 0x1a = LI, 0x33 = return.
import struct, sys

fw = open(sys.argv[1] if len(sys.argv) > 1 else "gxl_hevc.bin", "rb").read()[:16384]
words = [struct.unpack("<I", fw[i:i+4])[0] for i in range(0, len(fw), 4)]

def decode(w, idx):
    op = (w >> 22) & 0x3f
    imm = (w >> 6) & 0xffff
    lo = w & 0x3f
    s = f"op={op:#04x} imm={imm:#06x} lo={lo:#04x}"
    if op in (0x30, 0x31):
        tgt = imm & 0x1fff
        if tgt & 0x1000:
            tgt = -(((tgt ^ 0x1fff) + 1))
        s += f"  -> {idx + tgt} ({idx+tgt:#x})"
    return s

# 1) hits for CMD_FETCH / CMD_STATUS under both addressing models
targets = {0x450: "CMD_FETCH(byte)", 0x454: "CMD_STATUS(byte)",
           0x114: "CMD_FETCH(word?)", 0x115: "CMD_STATUS(word?)",
           0x42c: "SHIFT_STATUS", 0x434: "SHIFT_BYTE_COUNT",
           0x404: "STREAM_CONTROL", 0x408: "STREAM_STATUS"}
print("== imm hits ==")
for i, w in enumerate(words):
    op = (w >> 22) & 0x3f
    imm = (w >> 6) & 0xffff
    if op in (0x30, 0x31):
        continue
    for t, name in targets.items():
        if imm in (t, t | 0x8000):
            print(f"  [{i:#x}] {name} {'W' if imm & 0x8000 else 'R'}: {decode(w & ~0xffff if False else w, i)}")

# 2) dump the halt-window function (mpc 0x6e8-0x701 gate) with context
lo, hi = (int(sys.argv[2], 0), int(sys.argv[3], 0)) if len(sys.argv) > 3 else (0x6c0, 0x720)
print(f"\n== window [{lo:#x},{hi:#x}) ==")
for i in range(lo, min(hi, len(words))):
    print(f"  [{i:#x}] {decode(words[i], i)}")
