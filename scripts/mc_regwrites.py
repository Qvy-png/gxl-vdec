#!/usr/bin/env python3
# R2 — AMRISC gxl_hevc.bin register-write graph generator.
# Address model (validated docs/re-mcu-regwrites.md §1): 28-bit instrs
# op[27:22] A[21:9] B[8:5] r[4:0]; imm16=(w>>6)&0xffff is the byte operand.
# Loads: ops 0x18/0x19 bit15-clear, addr=imm16 (0x300..0xfff -> 0xc000+addr).
# MMIO stores: ops 0x24-0x2f bit15-set, byte addr 0xc000+(imm&0x7fff).
# DMEM stores: same ops, bit15 clear, imm<0x300. LI: op 0x1a, value=A.
# wait instr = word 0x0cc00000. Segments = spans between waits/branch targets.
# Usage: mc_regwrites.py <blob.bin> [name-header.h ...]
import struct, sys, re, collections

path = sys.argv[1]
fw = open(path, "rb").read()[:16384]
words = [struct.unpack_from("<I", fw, i)[0] & 0x0fffffff for i in range(0, len(fw), 4)]
N = len(words)

def fields(w): return (w >> 22) & 0x3f, (w >> 9) & 0x1fff, (w >> 5) & 0xf, w & 0x1f

byname = {}
hdrs = sys.argv[2:] or [
    __file__.rsplit("/", 1)[0] + "/../hevc_regs.h"]
for f in hdrs:
    try: txt = open(f).read()
    except OSError: continue
    for n, v in re.findall(r"#define\s+(\w+)\s+(0x[0-9a-fA-F]+)\b", txt):
        w = int(v, 16)
        b = w * 4 if 0x3000 <= w < 0x4000 else (w if w >= 0xc000 else None)
        if b: byname.setdefault(b, n)

def rname(off):
    a = 0xc000 + off
    n = byname.get(a)
    if n: return n.replace("HEVC_ASSIST_", "").replace("HEVC_", "")
    if 0xc500 <= a <= 0xc7fc or 0xca00 <= a <= 0xcbfc or 0xcf00 <= a <= 0xcffc:
        return f"PRIV_{a:04x}"
    if 0xc200 <= a <= 0xc2fc: return f"GAP_{a:04x}"
    return f"R_{a:04x}"

waits = [i for i, w in enumerate(words) if w == 0x0cc00000]
targets = set()
for i, w in enumerate(words):
    op, A, B, r = fields(w)
    if op in (0x30, 0x31):
        t = A - (0x2000 if A & 0x1000 else 0)
        if 0 <= i + t < N: targets.add(i + t)
bounds = sorted(set(waits) | targets); bset = set(bounds)

def seg_of(i):
    h = 0
    for b in bounds:
        if b <= i: h = b
        else: break
    return h

regval, cellval = {}, {}
stores, loads = [], []
for i, w in enumerate(words):
    op, A, B, r = fields(w); imm = (w >> 6) & 0xffff
    if i in bset: regval = {}; cellval = {}
    aligned = (imm & 3) == 0
    is_mm = op in range(0x24, 0x30) and imm & 0x8000 and aligned and 0x100 <= (imm & 0x7fff) <= 0xf30
    is_dm = op in range(0x24, 0x30) and not imm & 0x8000 and aligned and imm < 0x300
    if op == 0x1a: regval[r] = A
    elif op in (0x18, 0x19) and not imm & 0x8000:
        if imm < 0x300: regval[r] = cellval.get(imm, f"cell{imm:#04x}")
        else:
            regval[r] = f"rd:{rname(imm)}"; loads.append(dict(idx=i, off=imm, seg=seg_of(i)))
    elif not (is_mm or is_dm) and op not in (0x30, 0x31, 0x33, 0, 1, 2) and op < 0x34:
        regval.pop(r, None)
    if is_mm:
        v = regval.get(r)
        if isinstance(v, str) and v.startswith("cell"):
            v = cellval.get(int(v[4:], 16), v)
        stores.append(dict(idx=i, off=imm & 0x7fff, seg=seg_of(i), val=v))
    elif is_dm:
        cellval[imm] = regval.get(r)
    if op in (0x30, 0x31): regval = {}

segs = collections.defaultdict(list)
for s in stores: segs[s["seg"]].append(s)
print(f"{len(stores)} MMIO stores, {len(loads)} MMIO loads, {len(waits)} waits, {len(bounds)} segments")
for sg in sorted(segs):
    ss = sorted(segs[sg], key=lambda x: x["idx"])
    ne = sum(1 for s in ss if s["off"] == 0x300)
    seq = " -> ".join(rname(s["off"]) + (f"={s['val']}" if s["off"] == 0x300 and isinstance(s["val"], int) else "") for s in ss)
    rd = sorted({rname(l["off"]) for l in loads if l["seg"] == sg})
    print(f"seg {sg:#05x} echoes={ne}\n   W: {seq}\n   R: {rd}")
