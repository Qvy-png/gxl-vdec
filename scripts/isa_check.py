#!/usr/bin/env python3
"""R1 ISA verification: prove blob_12 is NOT MIPS/ARM/AArch64/RV32 and IS coherent AMRISC."""
import capstone, struct, sys, os

path = sys.argv[1]
d = open(path, 'rb').read()[:16384]

tests = [
 ("MIPS LE r3000", capstone.CS_ARCH_MIPS, capstone.CS_MODE_MIPS32 | capstone.CS_MODE_LITTLE_ENDIAN),
 ("MIPS BE r3000", capstone.CS_ARCH_MIPS, capstone.CS_MODE_MIPS32),
 ("ARM LE A32",    capstone.CS_ARCH_ARM, capstone.CS_MODE_ARM + capstone.CS_MODE_LITTLE_ENDIAN),
 ("AARCH64",       capstone.CS_ARCH_ARM64, capstone.CS_MODE_LITTLE_ENDIAN),
 ("RISCV 32IMC",   capstone.CS_ARCH_RISCV, capstone.CS_MODE_RISCV32 | capstone.CS_MODE_RISCVC),
]
total = len(d) // 4
print(f"sample: {os.path.basename(path)} {total} words")
for name, arch, mode in tests:
    cs = capstone.Cs(arch, mode)
    n = 0
    bad = 0
    for ins in cs.disasm(d, 0):
        n += 1
        if 'bad' in ins.mnemonic or 'invalid' in ins.mnemonic or not ins.mnemonic:
            bad += 1
    undecoded = total - n
    print(f"  {name:15s} decoded={n:5d} bad={bad:5d} undecoded={undecoded:5d}  garbage-rate={100*(bad+undecoded)/total:.1f}%")

# AMRISC model coherence
words = [struct.unpack_from('<I', d, i)[0] for i in range(0, len(d), 4)]
top4_nz = sum(1 for w in words if w >> 28)
op_hist = {}
for w in words:
    if w:
        op_hist[(w >> 22) & 0x3f] = op_hist.get((w >> 22) & 0x3f, 0) + 1
br = [(i, w) for i, w in enumerate(words) if w and (w >> 22) & 0x3f in (0x30, 0x31)]
inr = 0
for i, w in br:
    t = (w >> 9) & 0x1fff
    if t & 0x1000:
        t -= 0x2000
    if 0 <= i + t < total:
        inr += 1
print(f"  AMRISC          top4-nonzero={top4_nz}/{total}  branches={len(br)} in-range={inr} ({100*inr//max(len(br),1)}%)")
print(f"  AMRISC op histogram: {dict(sorted(op_hist.items(), key=lambda kv: -kv[1])[:12])}")
import os
