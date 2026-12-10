#!/usr/bin/env python3
# R8 — parser fetch-resume halt: who touches PARSER_CMD_FETCH(0x450)/CMD_STATUS(0x454)
# and what does the function containing the mpc=0x700 halt actually wait for.
# ISA model per R2/R6/R7 (docs/re-mcu-regwrites.md §1):
#   28-bit instrs: op[27:22] A[21:9] B[8:5] r[4:0]; imm16=(w>>6)&0xffff = byte
#   operand from 0xc000; bit15 of imm16 = write flag; WAIT = word 0x0cc00000.
#   ops 0x18/0x19 = loads, 0x24-0x2f stores (bit15 set = MMIO, clear = DMEM<0x300),
#   0x1a = LI r,A; 0x30/0x31 = branches (imm13 signed); 0x33 = RET.
import struct, sys

def load(path, limit=16384):
    fw = open(path, "rb").read()[:limit]
    return [struct.unpack_from("<I", fw, i)[0] & 0x0fffffff for i in range(0, len(fw), 4)]

MEMOPS = (0x18, 0x19, 0x1f, 0x20)
NAMES = {  # byte offsets in the parser window, from hevc_regs.h
    0x440: "CABAC_CONTROL", 0x444: "SLICE_INFO", 0x448: "CMD_WRITE",
    0x44c: "PARSER_CORE_CTRL", 0x450: "CMD_FETCH", 0x454: "CMD_STATUS",
    0x458: "LCU_INFO", 0x45c: "HEADER_INFO", 0x300: "SCRATCH_0/DEC_STATUS",
    0x304: "SCRATCH_1/RPM", 0xc14: "INTR_REQ", 0x334: "SCRATCH_D/SCALELUT",
    0x338: "SCRATCH_E/WAIT_FLAG", 0x33c: "SCRATCH_F/LMEM_DUMP",
    0x340: "SCRATCH_G", 0x344: "SCRATCH_H", 0x34c: "SCRATCH_J/CUR_NAL",
    0x400: "PARSER_VERSION", 0x800: "MPRED_VERSION", 0x80c: "MPRED_INT_EN",
    0x810: "MPRED_INT_STATUS", 0x430: "SHIFTED_DATA", 0x43a: "SHIFT_CMD_HI",
    0xd40: "LMEM_DMA_CTRL", 0xd44: "LMEM_DMA_ADR", 0xd48: "LMEM_DMA_COUNT",
}

def fields(w): return (w >> 22) & 0x3f, (w >> 9) & 0x1fff, (w >> 5) & 0xf, w & 0x1f

def dis(words, i):
    w = words[i]
    op, A, B, r = fields(w)
    imm = (w >> 6) & 0xffff
    if w == 0x0cc00000: return "WAIT"
    if w == 0: return "nop/pad"
    if op == 0x1a: return f"LI   r{r}, 0x{A:x}"
    if op in MEMOPS:
        kind = "STORE" if imm & 0x8000 else "LOAD"
        a = imm & 0x7fff
        nm = NAMES.get(a, "")
        return f"{kind} r{r}, [0x{a:04x}]  ; {('0xc%04x ' % a) + nm if nm else '?'}"
    if op in range(0x24, 0x30):
        if imm & 0x8000:
            a = imm & 0x7fff
            return f"ST?{op:02x} r{r}, [0x{a:04x}]  ; 0xc{a:04x} {NAMES.get(a,'?')}"
        return f"DMEM r{r}, [0x{imm:04x}]"
    if op in (0x30, 0x31):
        t = A - (0x2000 if A & 0x1000 else 0)
        return f"BR{op-0x2f:x} r{r} -> 0x{i + t:x} (delta {t:+d})"
    if op == 0x33: return "RTI/RET"
    return f"op{op:02x} A=0x{A:x} B={B} r={r} imm=0x{imm:x}"

def func_bounds(words):
    """entry set = branch targets; a function = [entry, next entry/RET-run]."""
    N = len(words)
    targets = set()
    for i, w in enumerate(words):
        op, A, B, r = fields(w)
        if op in (0x30, 0x31):
            t = A - (0x2000 if A & 0x1000 else 0)
            if 0 <= i + t < N: targets.add(i + t)
    return targets

def report(name, words, halt_lo, halt_hi):
    print(f"\n===== {name} ({len(words)} words) =====")
    # 1. every site touching the parser-cmd window 0x448..0x45c
    for i, w in enumerate(words):
        op, A, B, r = fields(w)
        imm = (w >> 6) & 0xffff
        if op in MEMOPS or (op in range(0x24, 0x30)):
            a = imm & 0x7fff
            if 0x448 <= a <= 0x45c:
                mode = "W" if (imm & 0x8000) else "R"
                print(f"  site 0x{i:03x}: {mode} 0x{a:04x} {NAMES.get(a,'?')}   [{dis(words,i)}]")
    # 2. function containing the halt: walk back to nearest branch target,
    #    forward to the RET or +0x60 words
    targets = func_bounds(words)
    entry = max([t for t in targets if t <= halt_lo], default=max(0, halt_lo - 0x40))
    end = halt_hi + 0x20
    print(f"  halt region 0x{halt_lo:x}-0x{halt_hi:x}; nearest branch-target entry <= halt: 0x{entry:x}")
    # show a generous window: entry-0x10 .. end, marking WAITs and branch targets
    lo = max(0, entry - 0x10)
    for i in range(lo, min(len(words), end)):
        mark = ">>" if halt_lo <= i <= halt_hi else ("  " if i not in targets else "T ")
        print(f"  {mark} 0x{i:03x}: {dis(words, i)}   [{words[i]:07x}]")

blob12 = load("/home/qvy/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin")
golden = load("/home/qvy/Code/amrisc-re/gxl_hevc.bin")
# blob_12 halt region ~0x6f0-0x701; golden (board fw, mpc=0x700) ~0x6fe-0x70f
report("blob_12 vendor gxl_hevc", blob12, 0x6f0, 0x701)
report("mainline golden gxl_hevc (board fw)", golden, 0x6fe, 0x70f)
