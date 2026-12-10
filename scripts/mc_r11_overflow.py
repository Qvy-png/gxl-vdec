#!/usr/bin/env python3
# R11 (RE tick 15 deepening) — EXACTLY DISASSEMBLE THE v0.4 OVERFLOW REGION
# (words 0x1000-0x10d6: the code that physically cannot execute today because
# IMEM_DMA_COUNT loads only 0x1000 words). H3 addendum designated this as the
# next offline tick: predict which handlers the region feeds so the H3 board
# roll has sharp park-signature expectations BEFORE burning .178 boots.
#
# Prereqs consumed: R10 branch model (disp = bits 18:6, s13, words, pc+disp),
# R9 address model (imm16 = byte offset from 0xc000, global word = 0x3000+imm/4,
# bit15 of store imm = MMIO-write flag), R1' WAIT census (overflow WAITs at
# 0x10ac, 0x10d6), R7/R8 SCRATCH_F + CMD_FETCH site methodology.
#
# CRITICAL RULE: ISA re-verified (top4==0 over every word) BEFORE disassembling.
import re, struct, sys, glob, collections

REGDIR = "/home/qvy/Code/gxl-ge2d/vendor/vero3-linux/include/linux/amlogic/media/registers/regs/"
HEADERS = ["hevc_regs.h", "dos_regs.h", "parser_regs.h", "vdec_regs.h", "vdec2_regs.h", "hcodec_regs.h"]

IMGS = {
    'golden':  '/home/qvy/Code/amrisc-re/gxl_hevc.bin',
    'blob_12': sorted(glob.glob('/home/qvy/Code/tvbox-extract/mc_blobs/blob_12*'))[0],
    'v0.4':    '/home/qvy/Code/meson-vdec-hevc/fw/gxl_hevc_v0.4_2025.bin',
}
OVF_LO, OVF_HI = 0x1000, 0x10d6   # overflow extent (R1': last nonzero word 0x10d6)

def load_wordmap():
    m = {}
    for h in HEADERS:
        try: txt = open(REGDIR + h).read()
        except OSError: continue
        for name, val in re.findall(r"#define\s+([A-Za-z_][A-Za-z0-9_]*)\s+(0x[0-9a-fA-F]+)\b", txt):
            v = int(val, 16)
            if v >= 0x1000: m.setdefault(v, name)
    try:
        for name, val in re.findall(r"#define\s+([A-Za-z_][A-Za-z0-9_]*)\s+(0x[0-9a-fA-F]+)\b",
                                    open(REGDIR + "amrisc_regs.h").read()):
            m.setdefault(int(val, 16) + 0x3000, "AMRISC_" + name)
    except OSError: pass
    return m

def load(path):
    fw = open(path, 'rb').read()
    return [struct.unpack_from('<I', fw, i)[0] for i in range(0, len(fw)//4*4, 4)]

def isa_verify(tag, words):
    bad = sum(1 for w in words if w & 0xF0000000)
    if bad:
        print(f"ISA verify {tag}: FAIL — {bad} words top4!=0; ABORT"); sys.exit(1)
    print(f"ISA verify {tag}: PASS ({len(words)} words, top4==0)")

def sgn(v, b): return v - (1 << b) if v & (1 << (b - 1)) else v

LOADS = (0x18, 0x19, 0x1f, 0x20)
STORES = tuple(range(0x24, 0x30))

def fields(w):
    return ((w >> 22) & 0x3f, (w >> 9) & 0x1fff, (w >> 5) & 0xf, w & 0x1f, (w >> 6) & 0xffff)

def branch_target(w, pc):
    op = (w >> 22) & 0x3f
    if op not in (0x30, 0x31): return None
    return pc + sgn((w >> 6) & 0x1fff, 13)

def name_imm(imm, wmap):
    word = 0x3000 + imm // 4
    nm = wmap.get(word, "")
    al = "" if imm % 4 == 0 else f"+{imm%4}"
    return word, nm, al

def dis_line(w, i, wmap):
    """Annotated line + (kind, detail) record for census."""
    op, A, B, r, imm = fields(w)
    if w == 0: return "nop", ("nop", None)
    if op == 0x33 and A == 0 and B == 0 and r == 0: return "WAIT", ("wait", i)
    if op == 0x01 and w == 0x0400000: return "RTI", ("rti", None)
    if op in (0x30, 0x31):
        t = branch_target(w, i)
        cond = "b" if op == 0x31 else "bif"
        return f"{cond} {t:+d} -> 0x{t:04x}  (B={B:x})", ("branch", (i, t, op))
    if op == 0x1a:
        return f"LI r{r}, 0x{A:x}", ("li", (r, A))
    if op in LOADS:
        if imm & 0x8000:
            return f"op{op:02x} r{r} LOAD? [0x{imm:04x} bit15!] B={B:x}", ("oddload", imm)
        word, nm, al = name_imm(imm, wmap)
        tag = nm + al if nm else "?"
        return f"op{op:02x} r{r} LOAD [0x{imm:04x}] -> 0x{word:04x} {tag}", ("load", (imm, tag))
    if op in STORES:
        if imm & 0x8000:
            a = imm & 0x7fff
            word, nm, al = name_imm(a, wmap)
            tag = nm + al if nm else "?"
            return f"op{op:02x} r{r} MMIO-ST [0x{a:04x}] -> 0x{word:04x} {tag}", ("mmio_st", (a, tag))
        word, nm, al = name_imm(imm, wmap)
        return f"op{op:02x} r{r} DMEM-ST [0x{imm:04x}]", ("dmem_st", imm)
    return f"op{op:02x} A=0x{A:x} B={B:x} r={r:<2d} imm=0x{imm:x}", ("other", op)

def extent(words): return max(i for i, w in enumerate(words) if w)

def main():
    wmap = load_wordmap()
    imgs = {k: load(p) for k, p in IMGS.items()}
    for k, w in imgs.items(): isa_verify(k, w)
    v, b = imgs['v0.4'], imgs['blob_12']
    ev, eb = extent(v), extent(b)
    assert ev == OVF_HI, f"v0.4 extent moved: 0x{ev:x}"

    # ---- 1. ENTRY CENSUS: who can reach the overflow region? ----
    print("\n===== 1. ENTRY into overflow [0x1000..0x10d6] =====")
    entries = []
    for i in range(ev + 1):
        t = branch_target(v[i], i)
        if t is not None and OVF_LO <= t <= OVF_HI:
            entries.append((i, t, (v[i] >> 22) & 0x3f))
    for i, t, op in entries:
        print(f"  in-window branch 0x{i:04x} ({'u' if op==0x31 else 'cond'}) -> 0x{t:04x}")
    print(f"  total: {len(entries)} branch entries")
    # fall-through from 0xfff
    for i in (0xffe, 0xfff):
        s, _ = dis_line(v[i], i, wmap)
        print(f"  word 0x{i:04x}: {s}   {'<-- FALL-THROUGH into 0x1000!' if i==0xfff else ''}")
    # WAIT-resume entries: a WAIT at 0xfff resumes at 0x1000 (pc+1)
    if (v[0xfff] >> 22) & 0x3f == 0x33: print("  WAIT at 0xfff => resume lands in overflow")

    # ---- 2. EXITS: overflow branches back in-window ----
    print("\n===== 2. EXIT from overflow to in-window =====")
    exits = []
    for i in range(OVF_LO, OVF_HI + 1):
        t = branch_target(v[i], i)
        if t is not None and t < OVF_LO:
            exits.append((i, t, (v[i] >> 22) & 0x3f))
        elif t is not None and t > OVF_HI:
            print(f"  !! 0x{i:04x} branches beyond extent -> 0x{t:x} (invalid)")
    for i, t, op in exits:
        print(f"  0x{i:04x} ({'u' if op==0x31 else 'cond'}) -> 0x{t:04x}")
    print(f"  total: {len(exits)}")

    # ---- 3. FULL DISASSEMBLY 0xff0..0x10d6 (context head included) ----
    print("\n===== 3. DISASSEMBLY 0x0ff0..0x10d6 =====")
    recs = []
    for i in range(0xff0, OVF_HI + 1):
        s, rec = dis_line(v[i], i, wmap)
        recs.append((i, rec))
        mark = "  <== WAIT" if rec[0] == "wait" else ""
        print(f"  0x{i:04x}: {s}{mark}")

    # ---- 4. SPECIAL-SITE census inside overflow ----
    print("\n===== 4. SPECIAL SITES in overflow =====")
    specials = {
        'CMD_FETCH poll (LOAD 0x450)': lambda r: r[0] == 'load' and r[1][0] == 0x450,
        'DEC_STATUS write (MMIO-ST 0x300)': lambda r: r[0] == 'mmio_st' and r[1][0] == 0x300,
        'SCRATCH_F read (LOAD 0x33c)': lambda r: r[0] == 'load' and r[1][0] == 0x33c,
        'SCRATCH_E/WAIT_FLAG read (LOAD 0x338)': lambda r: r[0] == 'load' and r[1][0] == 0x338,
        'LMEM_DMA ADR (0xd44)': lambda r: r[0] in ('load','mmio_st') and (r[1][0] if isinstance(r[1], tuple) else r[1]) in (0xd44,),
        'LMEM_DMA COUNT (0xd48)': lambda r: r[0] in ('load','mmio_st') and (r[1][0] if isinstance(r[1], tuple) else r[1]) in (0xd48,),
        'LMEM_DMA CTRL (0xd40)': lambda r: r[0] in ('load','mmio_st') and (r[1][0] if isinstance(r[1], tuple) else r[1]) in (0xd40,),
        'MPRED_INT_STATUS (0x810)': lambda r: r[0] == 'load' and r[1][0] == 0x810,
        'SAO_INT_STATUS (0x1810)': lambda r: r[0] == 'load' and r[1][0] == 0x1810,
        'STREAM_LEVEL (0x419)': lambda r: r[0] == 'load' and r[1][0] == 0x419,
        'MBOX0/1 (0x200/0x204)': lambda r: r[0] == 'load' and r[1][0] in (0x200, 0x204),
    }
    for label, pred in specials.items():
        hits = [i for i, r in recs if OVF_LO <= i <= OVF_HI and pred(r)]
        if hits: print(f"  {label}: {[hex(h) for h in hits]}")
    # LI values feeding DEC_STATUS stores (echo staging): LI then store within 6 words
    print("  LI->DEC_STATUS-ST pairs (echo value staging):")
    last_li = {}
    for i, r in recs:
        if r[0] == 'li': last_li[r[1][0]] = (i, r[1][1])
        if r[0] == 'mmio_st' and r[1][0] == 0x300:
            reg = v[i] & 0x1f
            src = last_li.get(reg)
            print(f"    0x{i:04x}: ST r{reg}" + (f"  (r{reg} <- LI 0x{src[1]:x} @0x{src[0]:x})" if src else "  (value from earlier ALU)"))

    # ---- 5. WAIT deep-dive: preceding poll shape + post-resume ----
    print("\n===== 5. WAIT sites in overflow: what gate do they wait on? =====")
    waits = [i for i, r in recs if r[0] == 'wait']
    for wpos in waits:
        print(f"\n  --- WAIT @ 0x{wpos:04x} ---")
        # find nearest preceding LOAD of a status reg + branch pair (poll window)
        for i in range(max(OVF_LO, wpos - 14), wpos):
            s, rec = dis_line(v[i], i, wmap)
            print(f"    pre 0x{i:04x}: {s}")
        for i in range(wpos + 1, min(OVF_HI, wpos + 7) + 1):
            s, rec = dis_line(v[i], i, wmap)
            print(f"    post 0x{i:04x}: {s}")
        # who branches INTO the post-WAIT resume block?
        rt = [j for j in range(OVF_LO, OVF_HI+1)
              if (t := branch_target(v[j], j)) is not None and t == wpos + 1]
        print(f"    resume-target in-degree from branches: {[hex(x) for x in rt] or 'none (fall-through only)'}")

    # ---- 6. blob_12 provenance: fingerprint-match overflow blocks ----
    print("\n===== 6. blob_12 provenance (16-word exact-block fingerprint) =====")
    for lo in range(OVF_LO, OVF_HI + 1, 16):
        blk = v[lo:lo + 16]
        pos = -1
        for j in range(eb - len(blk) + 1):
            if b[j:j + len(blk)] == blk: pos = j; break
        print(f"  v0.4 0x{lo:04x}-0x{min(lo+15,OVF_HI):04x}: " +
              (f"== blob_12 0x{pos:04x} (delta {pos-lo:+#x})" if pos >= 0 else "NO exact match in blob_12 (grown/new code)"))

    # ---- 7. in-window WAIT census delta (context: which handlers moved) ----
    print("\n===== 7. cross-check: v0.4 WAITs vs blob_12 (count + overflow share) =====")
    for tag, img in (('blob_12', b), ('v0.4', v)):
        ext = extent(img)
        ws = [i for i in range(ext + 1) if img[i] == 0x0cc00000]
        print(f"  {tag}: {len(ws)} WAITs, ext 0x{ext:x}, in-overflow: {[hex(x) for x in ws if x >= 0x1000]}")

if __name__ == '__main__':
    main()
