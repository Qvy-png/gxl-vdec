#!/usr/bin/env python3
# R7 — full SCRATCH_F (0x33c byte-offset; LMEM_DUMP_ADR == RPM_CMD_REG alias)
# usage profile: mcu READS and WRITES in blob_12 (vendor) + mainline golden.
# Reuses R6 disasm model: op18/19/1f/20 = mem ops, imm16 bit15 = write flag,
# imm16 = byte offset from 0xc000 for DOS regs (0x300..0xfff window).
import struct, sys

def load(path, limit=16384):
    fw = open(path, "rb").read()[:limit]
    return [struct.unpack_from("<I", fw, i)[0] & 0x0fffffff for i in range(0, len(fw), 4)]

MEMOPS = (0x18, 0x19, 0x1f, 0x20)

def fields(w):
    return (w >> 22) & 0x3f, (w >> 9) & 0x1fff, (w >> 5) & 0xf, w & 0x1f

def imm16(w):
    return (w >> 6) & 0xffff

def dis(words, i):
    w = words[i]
    op, A, B, r = fields(w)
    imm = imm16(w)
    if w == 0x0cc00000:
        return "WAIT"
    if op == 0x1a:
        return f"LI   r{r}, 0x{A:x}"
    if op in MEMOPS:
        kind = "STORE" if imm & 0x8000 else "LOAD"
        a = imm & 0x7fff
        tag = f" (DOS 0xc{a:04x})" if 0x300 <= a < 0x1000 and not (imm & 0x8000) else ""
        return f"{kind} r{r}, [0x{a:04x}]{tag}"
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

def scan(name, words, tgt=0x33c):
    print(f"===== {name} ({len(words)} words) =====")
    for mode, bit in (("READ", 0), ("WRITE", 0x8000)):
        hits = [i for i, w in enumerate(words)
                if ((w >> 22) & 0x3f) in MEMOPS and (imm16(w) & 0x7fff) == tgt
                and (imm16(w) & 0x8000) == bit]
        print(f"SCRATCH_F {mode} sites: {[hex(h) for h in hits]}")
        for h in hits:
            lo, hi = max(0, h - 6), min(len(words), h + 10)
            print(f"--- context around 0x{h:x} ---")
            for i in range(lo, hi):
                mark = ">>" if i == h else "  "
                print(f"{mark} 0x{i:03x}: {dis(words, i)}   [{words[i]:07x}]")

blob12 = load("/home/qvy/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin")
golden = load("/home/qvy/Code/amrisc-re/gxl_hevc.bin")
scan("blob_12 vendor gxl_hevc", blob12)
scan("mainline golden gxl_hevc", golden)
