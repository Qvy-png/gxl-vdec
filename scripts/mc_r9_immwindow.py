#!/usr/bin/env python3
# R9 — resolve the R8-open imm>=0x1000 out-of-window address class.
# Model under test (R2-validated, extended): imm16 = byte offset from 0xc000
# (global word = 0x3000 + imm/4), bit15 of imm = write flag for store ops.
# Discriminators:
#  (a) global VPU byte map  -> out-of-window LOADs name against vendor headers
#  (b) DMEM extension       -> bit15-clear STOREs at unaligned imms (0x7849!) prove cells, not MMIO
#  (c) bank aliasing        -> falsified if 0x1810 names SAO_INT_STATUS while in-window 0x810 names MPRED_INT_STATUS
import re, struct, sys, collections

REGDIR = "/home/qvy/Code/gxl-ge2d/vendor/vero3-linux/include/linux/amlogic/media/registers/regs/"
HEADERS = ["hevc_regs.h", "dos_regs.h", "parser_regs.h", "vdec_regs.h", "vdec2_regs.h", "hcodec_regs.h"]

def load_wordmap():
    m = {}
    for h in HEADERS:
        try:
            txt = open(REGDIR + h).read()
        except OSError:
            continue
        for name, val in re.findall(r"#define\s+([A-Za-z_][A-Za-z0-9_]*)\s+(0x[0-9a-fA-F]+)\b", txt):
            v = int(val, 16)
            if v >= 0x1000:          # global word indices only (small values are field widths etc.)
                m.setdefault(v, name)
    for name, val in re.findall(r"#define\s+([A-Za-z_][A-Za-z0-9_]*)\s+(0x[0-9a-fA-F]+)\b", open(REGDIR + "amrisc_regs.h").read()):
        m.setdefault(int(val, 16) + 0x3000, "AMRISC_" + name)  # skill: amrisc values need +0x3000
    return m

def load(path, limit=16384):
    fw = open(path, "rb").read()[:limit]
    return [struct.unpack_from("<I", fw, i)[0] & 0x0fffffff for i in range(0, len(fw), 4)]

LOADS = (0x18, 0x19, 0x1f, 0x20)
STORES = tuple(range(0x24, 0x30))

def fields(w):
    return (w >> 22) & 0x3f, (w >> 9) & 0x1fff, (w >> 5) & 0xf, w & 0x1f

def block(word):
    if 0x3000 <= word <= 0x32ff: return "HEVC-assist/parser"
    if 0x3300 <= word <= 0x33ff: return "AMRISC core"
    if 0x3400 <= word <= 0x35ff: return "VDEC_HEVC IPP/DBLK"
    if 0x3600 <= word <= 0x37ff: return "VDEC_HEVC SAO/IQIT"
    if 0x3800 <= word <= 0x3eff: return "VDEC_HEVC_B?"
    if 0x3f00 <= word <= 0x3fff: return "DOS common"
    if 0x1c00 <= word <= 0x1fff: return "VDEC_1"
    if 0x2000 <= word <= 0x2fff: return "VDEC2"
    return "?"

def census(tag, words, wmap):
    print(f"\n===== {tag} ({len(words)} words) =====")
    ld_oo = collections.Counter(); ld_oo_ops = collections.Counter()
    st_mmio_oo = collections.Counter(); dmem_hi = collections.Counter(); dmem_hi_ops = collections.Counter()
    ld_bit15 = 0; named = 0; total_oo = 0
    for i, w in enumerate(words):
        op, A, B, r = fields(w)
        imm = (w >> 6) & 0xffff
        if op in LOADS:
            if imm & 0x8000:
                ld_bit15 += 1
                continue
            total_oo_hit = imm >= 0x1000
            if total_oo_hit:
                ld_oo[imm] += 1; ld_oo_ops[op] += 1; total_oo += 1
                if 0x3000 + imm // 4 in wmap: named += 1
        elif op in STORES:
            if imm & 0x8000:
                if (imm & 0x7fff) >= 0x1000:
                    st_mmio_oo[imm & 0x7fff] += 1
            elif imm >= 0x1000:
                dmem_hi[imm] += 1; dmem_hi_ops[op] += 1
    print(f"loads with bit15 set (model violation): {ld_bit15}")
    print(f"out-of-window LOAD sites: {total_oo} distinct {len(ld_oo)}, named-vs-header: {named}")
    top = sorted(ld_oo.items(), key=lambda kv: -kv[1])
    for imm, n in top:
        word = 0x3000 + imm // 4
        nm = wmap.get(word, "")
        al = "" if imm % 4 == 0 else f" !unaligned(+{imm%4})"
        print(f"  imm 0x{imm:04x} x{n:<3} -> word 0x{word:04x} [{block(word)}] {nm}{al}")
    print("out-of-window load op histogram:", dict(ld_oo_ops))
    print(f"\nMMIO STOREs (bit15 set) with addr>=0x1000: {sum(st_mmio_oo.values())} sites")
    for imm, n in sorted(st_mmio_oo.items()):
        word = 0x3000 + imm // 4
        print(f"  write 0x{imm:04x} x{n} -> word 0x{word:04x} [{block(word)}] {wmap.get(word,'?')}")
    print(f"\nbit15-CLEAR STOREs imm>=0x1000 (DMEM-cell candidates): {sum(dmem_hi.values())} sites, op hist {dict(dmem_hi_ops)}")
    unal = sum(n for imm, n in dmem_hi.items() if imm % 4)
    print(f"  unaligned imms: {unal} sites ({'PROVES not byte-MMIO' if unal else 'all word-aligned — ambiguous'})")
    hi = sorted(dmem_hi.items())
    print(f"  cell range 0x{hi[0][0]:x}..0x{hi[-1][0]:x}; top cells:", ", ".join(f"0x{i:x}x{n}" for i, n in sorted(dmem_hi.items(), key=lambda kv:-kv[1])[:10]))

def dump_region(tag, words, lo, hi, wmap):
    print(f"\n----- {tag} region 0x{lo:x}-0x{hi:x} -----")
    for i in range(lo, hi + 1):
        w = words[i]
        op, A, B, r = fields(w)
        imm = (w >> 6) & 0xffff
        if w == 0x0cc00000:
            print(f"  0x{i:04x}: WAIT"); continue
        if op in LOADS and not (imm & 0x8000):
            word = 0x3000 + imm // 4
            print(f"  0x{i:04x}: op{op:02x} r{r} LOAD [0x{imm:04x}] -> 0x{word:04x} {wmap.get(word,'')}")
        elif op in STORES:
            if imm & 0x8000:
                a = imm & 0x7fff; word = 0x3000 + a // 4
                print(f"  0{i:04x}: op{op:02x} r{r} MMIO-ST [0x{a:04x}] -> 0x{word:04x} {wmap.get(word,'')}")
            else:
                print(f"  0x{i:04x}: op{op:02x} r{r} DMEM-ST [0x{imm:04x}]")
        elif op == 0x1a:
            print(f"  0x{i:04x}: LI r{r}, 0x{A:x}")
        else:
            print(f"  0x{i:04x}: op{op:02x} A=0x{A:x} B={B} r={r} imm=0x{imm:x}")

if __name__ == "__main__":
    wmap = load_wordmap()
    blobs = [
        ("mainline golden gxl_hevc.bin", "/home/qvy/Code/amrisc-re/gxl_hevc.bin"),
        ("vendor blob_12 (gxl_hevc)", "/home/qvy/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin"),
        ("vendor v0.4 2025-08", "/home/qvy/Code/meson-vdec-hevc/fw/gxl_hevc_v0.4_2025.bin"),
    ]
    for tag, path in blobs:
        census(tag, load(path), wmap)
    g = load(blobs[0][1]); b = load(blobs[1][1])
    dump_region("golden pre-WAIT", g, 0x6f8, 0x706, wmap)
    dump_region("blob_12 pre-WAIT", b, 0x6ea, 0x6f8, wmap)
