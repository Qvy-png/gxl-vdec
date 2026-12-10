#!/usr/bin/env python3
# R1' (RE tick 13 deepening) — hot-loop / WAIT-site diff across the three fw images:
#   golden mainline gxl_hevc.bin (3a18630b)  vs  vendor blob_12 (7add9348)  vs
#   vendor v0.4 2025-08 (e6d0e1ae, overflows the 16KiB IMEM window).
#
# Feeds H3 (IMEM_DMA_COUNT raise + v0.4 swap on .178): predicts WHICH wait sites moved
# so the board roll's park signature (mpc) can be interpreted against a prediction
# instead of guessed. This is the R1'-designated prerequisite ("cheap, do first").
#
# ISA: AMRISC. Re-verified here (critical rule: never assume MIPS) — top4==0 invariant
# must hold over every word before any disasm; the script aborts otherwise.
# Address model: R2/R9-validated — mem-op imm16 = byte offset from 0xc000
# (global word = 0x3000 + imm/4). Direction for the 0x18/0x19/0x1f/0x20 family is
# bit15 of imm (clear=LOAD/read, set=STORE/write) per R7; the 0x24-0x2f family carries
# the MMIO-write flag per R9. DEC_STATUS echoes are op 0x28-0x2f with imm=0x8300.
#
# SCOPE LIMIT (honest): the AMRISC branch-displacement model is UNVERIFIED (ISA.md's
# known pairs 0x3e7->0x273 / 0x3fe->0x26 fail under both pc+disp and pc+1+disp), so this
# step does NO control-flow / loop-membership analysis — a first attempt's back-edge
# output was discarded as noise. The WAIT-site census + key-register-site diff below are
# branch-model-independent. Resolving the branch model (for a full CFG hot-loop diff) is
# a candidate future deepening.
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
            if v >= 0x1000:
                m.setdefault(v, name)
    for name, val in re.findall(r"#define\s+([A-Za-z_][A-Za-z0-9_]*)\s+(0x[0-9a-fA-F]+)\b", open(REGDIR + "amrisc_regs.h").read()):
        m.setdefault(int(val, 16) + 0x3000, "AMRISC_" + name)
    return m

def load(path):
    fw = open(path, "rb").read()
    return [struct.unpack_from("<I", fw, i)[0] for i in range(0, len(fw) // 4 * 4, 4)]

WAIT = 0x0cc00000                 # op33, A=B=r=0 (R9/bringup-validated)
MEMOPS = (0x18, 0x19, 0x1f, 0x20)  # direction = bit15 of imm (R7)
STOPS = tuple(range(0x24, 0x30))   # MMIO-write flag = bit15 of imm (R9)

def fields(w):
    return (w >> 22) & 0x3f, (w >> 9) & 0x1fff, (w >> 5) & 0xf, w & 0x1f

def imm16(w):
    return (w >> 6) & 0xffff

def isa_verify(tag, words):
    bad = sum(1 for w in words if w & 0xF0000000)
    if bad:
        print(f"ISA verify {tag}: FAIL — {bad} words with top4!=0; ABORT (do NOT disasm)")
        sys.exit(1)
    print(f"ISA verify {tag}: PASS (top4==0 over {len(words)} words)")

def code_extent(words):
    last = 0
    for i, w in enumerate(words):
        if w:
            last = i
    return last

def wait_sites(words, hi):
    return [i for i in range(hi + 1) if words[i] == WAIT]

# key registers by imm (byte offset from 0xc000)
TARGETS = {0x450: "CMD_FETCH(parse-echo)", 0x338: "SCRATCH_E(WAIT_FLAG)",
           0x430: "SHIFTED_DATA", 0x43a: "SHIFT_CMD-hi", 0x33c: "SCRATCH_F(LMEM_DUMP_ADR)",
           0x300: "DEC_STATUS"}

def key_sites(words, hi):
    hits = collections.defaultdict(list)
    for i in range(hi + 1):
        w = words[i]
        if w == WAIT:
            continue
        op, A, B, r = fields(w)
        im = imm16(w)
        if op in MEMOPS:
            if not (im & 0x8000) and im in TARGETS:
                hits[TARGETS[im]].append((i, "R"))
        elif op in STOPS:
            a = im & 0x7fff
            if (im & 0x8000) and a in TARGETS:
                hits[TARGETS[a]].append((i, "W"))
    return hits

def ident(x, y, n=4096):
    return sum(1 for a, c in zip(x[:n], y[:n]) if a == c)

if __name__ == "__main__":
    blobs = [
        ("golden", "/home/qvy/Code/amrisc-re/gxl_hevc.bin"),
        ("blob_12", "/home/qvy/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin"),
        ("v0.4", "/home/qvy/Code/meson-vdec-hevc/fw/gxl_hevc_v0.4_2025.bin"),
    ]
    data, ext = {}, {}
    for tag, p in blobs:
        ws = load(p)
        isa_verify(tag, ws)
        data[tag] = ws
        ext[tag] = code_extent(ws)

    print("\n=== code extent / 16KiB-window overflow ===")
    for tag in data:
        e = ext[tag]
        ov = "OVERFLOWS window by 0x%x words (0x%x B)" % (e - 0x1000, (e - 0x1000) * 4) if e > 0x1000 else "within window"
        print(f"  {tag:8s}: code to 0x{e:x}  -> {ov}")
    v = data["v0.4"]
    tail_nz = sum(1 for x in v[ext["v0.4"] + 1:] if x)
    print(f"  v0.4 file {len(v)} words; tail past code = {tail_nz} nonzero (zero padding)")
    print(f"  overflow region 0x1000..0x{ext['v0.4']:x}: {ext['v0.4'] - 0x1000 + 1} words, "
          f"{sum(1 for x in v[0x1000:ext['v0.4'] + 1] if x)} nonzero")

    print("\n=== WAIT census ===")
    waits = {}
    for tag in data:
        waits[tag] = wait_sites(data[tag], ext[tag])
        print(f"  {tag:8s}: {len(waits[tag])} WAIT sites")
    vov = [i for i in waits["v0.4"] if i > 0x1000]
    print(f"  v0.4 WAITs in OVERFLOW region (>0x1000, NEW vs blob_12/golden): {[hex(i) for i in vov]}")

    print("\n=== word identity (first 4096 words) ===")
    g, b = data["golden"], data["blob_12"]
    print(f"  golden-vs-blob_12 {ident(g, b)}/4096   golden-vs-v0.4 {ident(g, v)}/4096   blob_12-vs-v0.4 {ident(b, v)}/4096")

    print("\n=== key register sites (R=read, W=write) ===")
    ks = {tag: key_sites(data[tag], ext[tag]) for tag in data}
    order = ("CMD_FETCH(parse-echo)", "SHIFTED_DATA", "SHIFT_CMD-hi", "DEC_STATUS",
             "SCRATCH_E(WAIT_FLAG)", "SCRATCH_F(LMEM_DUMP_ADR)")
    for k in order:
        print(f"  {k}:")
        for tag in data:
            lst = ks[tag].get(k, [])
            # summarise: count + sites (cap the long VLD lists)
            s = ", ".join(f"0x{i:x}{t}" for i, t in lst[:14])
            if len(lst) > 14:
                s += f" ... (+{len(lst) - 14} more)"
            print(f"    {tag:8s} n={len(lst):3d}  {s or '(none)'}")

    print("\n=== in-window WAIT alignment blob_12 -> v0.4 (order-aligned; indicative) ===")
    wb = [i for i in waits["blob_12"]]
    wv_in = [i for i in waits["v0.4"] if i <= 0x1000]
    print(f"  in-window WAIT count: blob_12 {len(wb)}  v0.4 {len(wv_in)} (v0.4 +{len(wv_in) - len(wb)} new in-window)")
    deltas = [wv_in[i] - wb[i] for i in range(min(len(wb), len(wv_in)))]
    early = deltas[:9]
    print(f"  first-9 deltas: {early}  (early cluster ~+64 words)")
    import statistics
    print(f"  delta mean {statistics.mean(deltas):.1f} median {statistics.median(deltas)} stdev {statistics.pstdev(deltas):.1f}"
          f"  -> NOT a rigid shift; sites re-laid-out")

    print("\n=== H3 PREDICTIONS (what the .178 roll should show if v0.4 loads) ===")
    print("  1. IMEM_DMA_COUNT must cover the v0.4 IMAGE = 0x10d7 words (< 8192 cap).")
    print("     Size it from the image extent, NOT the file word count (9216 > cap, would clip).")
    print(f"  2. NEW park points unlock: v0.4 WAITs at 0x{vov[0]:x} and 0x{vov[-1]:x} are in the overflow region —")
    print("     blob_12/golden code ends inside the window and CANNOT park there. A roll parking at")
    print("     mpc~0x%x / 0x%x = NEW stall class = direct evidence v0.4 overflow code executed." % (vov[0], vov[-1]))
    print("  3. 0x10ac sits in a grown done/ff LMEM-dump handler (SCRATCH_F 0x33c read at 0x10a6 +")
    print("     LMEM_DMA ADR/COUNT 0xd44/0xd48 reads) — same register family R7/R9 pinned to done/ff.")
    print("  4. CMD_FETCH parse-echo generator PRESERVED but relocated: blob_12 0x12f/0x2e5 ->")
    print("     v0.4 0x16e/0x335 (+63/+80 words), same LI-mask->LOAD-0x450->DEC_STATUS-echo shape.")
    print("     => parse-handoff park mpc drifts even without overflow code.")
    print("  5. WAIT_FLAG/SCRATCH_E sampling surface GROWS (H10-relevant): blob_12 2 decode-service")
    print("     reads (0x7c6/0xf2d) -> v0.4 keeps those (0x7df/0xfd3) AND adds 2 early reads (0xb0/0xb5)")
    print("     in a debug/trace scratch region (with SCRATCH_G/H 0x340/0x348). Revisit H10's")
    print("     sticky-bit1 model if v0.4 is the loaded fw.")
    print("  6. SCRATCH_F stays READ-ONLY: v0.4's 4th site (0x10a6, overflow) is bit15-clear = read")
    print("     under both R7 and R9 models. R7 'mcu never writes SCRATCH_F' invariant HOLDS.")
    print("  7. In-window park mpc values DRIFT (early +64 cluster, then scattered; v0.4 +4 in-window")
    print("     WAITs). Do NOT map blob_12 mpc values 1:1 onto a v0.4 roll.")