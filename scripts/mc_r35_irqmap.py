#!/usr/bin/env python3
# R35 — AMRISC IRQ id <-> vector-slot <-> parser-source map + wall-park mask-state
# audit. Closes R14 §5(a) residual (id<->source naming) and sharpens H15: names the
# hardware event the wall-park spin/WAIT is waiting on, so the board tracer gets a
# per-bit expectation instead of "read the window". Conventions per R10/R22/R28/R31/R33/R34:
#   28-bit instrs; fields op[27:22] A[21:9] B[8:5] r[4:0]; imm16=(w>>6)&0xffff;
#   byte addr = 0xc000+(imm16&0x7fff) (M1 masked-byte, R22/R23); op18=ST word,
#   op19=LD word, op1a=LI imm16, op1b=OR imm<<16, op1e=LDB, op1f=TSTB, op20=TSTW,
#   op10=LD10/op11=ST11 lane, op30=BRcc op31=BR (disp bits 18:6 signed, pc+disp),
#   op33-zero=WAIT, op01-zero=RTI, op00=NOP, op1c=MASK irq / op1d=UNMASK irq
#   (imm=IRQ id, R30), op38=wait-for-irq / op3c=ack-irq (imm=IRQ id, R30).
# Vector table: base golden/blob_12 0x0b, v0.4 0x4b (R14/R25 block-index); slot for
# IRQ id i = base+i; zero words = NOP fall-through to the next non-zero entry (ISA.md
# "padding between handlers").
import struct, re, os, collections

IMAGES = {
    "golden":  "/home/qvy/Code/amrisc-re/gxl_hevc.bin",
    "blob_12": "/home/qvy/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin",
    "v0.4":    "/home/qvy/Code/meson-vdec-hevc/fw/gxl_hevc_v0.4_2025.bin",
}
VEC_BASE = {"golden": 0x0b, "blob_12": 0x0b, "v0.4": 0x4b}
# wall-park windows (R12/R16/R21): golden VLD-refill+WAIT, blob_12 same, v0.4 relocated
PARK = {"golden": (0x6dc, 0x706), "blob_12": (0x6e4, 0x706), "v0.4": (0x42c, 0x448)}

NAMES = {  # mcu-view byte names established R13-R34
    0xc008:"MINT_VEC_BASE", 0xc010:"MCPU_INTR_MSK", 0xc014:"MCPU_INTR_REQ",
    0xc200:"MBOX0", 0xc204:"MBOX1",
    0xc300:"DEC_STATUS/SCRATCH_0", 0xc304:"SCRATCH_1", 0xc308:"SCRATCH_2",
    0xc30c:"SCRATCH_3", 0xc310:"SCRATCH_4", 0xc314:"SCRATCH_5", 0xc320:"SCRATCH_8",
    0xc334:"SCRATCH_D/SCALELUT", 0xc338:"SCRATCH_E/WAIT_FLAG", 0xc33c:"SCRATCH_F",
    0xc340:"SCRATCH_G", 0xc348:"SCRATCH_I/NAL_SEARCH_CTL", 0xc35c:"DECODE_SIZE",
    0xc408:"STREAM_START_ADDR", 0xc410:"STREAM_WR_PTR", 0xc414:"STREAM_RD_PTR",
    0xc41c:"STREAM_LEVEL", 0xc420:"SHIFT_STATUS", 0xc424:"SHIFT_STARTCODE",
    0xc428:"SHIFT_CONTROL", 0xc430:"SHIFTED_DATA", 0xc434:"SHIFT_BYTE_COUNT",
    0xc438:"SHIFT_COMMAND", 0xc43c:"ELEMENT_RESULT", 0xc444:"SLICE_INFO",
    0xc44c:"PARSER_CORE_CONTROL", 0xc450:"CMD_FETCH", 0xc454:"CMD_STATUS",
    0xc458:"LCU_INFO", 0xc45c:"HEADER_INFO", 0xc460:"RESULT_0", 0xc464:"RESULT_1",
    0xc468:"RESULT_2", 0xc46c:"RESULT_3", 0xc478:"CABAC_LEFT_INFO",
    0xc484:"PARSER_INT_STATUS", 0xc488:"PARSER_INT_CONTROL", 0xc490:"LCU_START",
    0xc498:"QUANT_READ", 0xc4ac:"MANUAL_CMD", 0xc4b0:"MEM_RD_ADDR",
    0xc4b4:"MEM_WR_ADDR", 0xc4b8:"MEM_RW_DATA",
    0xc810:"MPRED_INT_STATUS", 0xc800:"MPRED_VERSION", 0xc400:"PARSER_VERSION",
    0xcd00:"IMEM_DMA_CTRL", 0xcd40:"LMEM_DMA_CTRL", 0xcd44:"LMEM_DMA_ADR",
    0xcd48:"LMEM_DMA_COUNT", 0xd004:"IPP_TOP_STATUS", 0xd810:"SAO_INT_STATUS",
    0xcc08:"VEC_BASE_SHADOW", 0xcc10:"INTR_MSK_SHADOW", 0xcc14:"INTR_REQ_SHADOW",
    0xce00:"CPU_TRACE0",
}
def nm(a): return NAMES.get(a, "")

def load(path, limit=16384):
    fw = open(path, "rb").read()[:limit]
    return [struct.unpack_from("<I", fw, i)[0] for i in range(0, len(fw), 4)]

def fields(w): return (w >> 22) & 0x3f, (w >> 9) & 0x1fff, (w >> 5) & 0xf, w & 0x1f
def imm16(w):  return (w >> 6) & 0xffff
def byte_addr(w): return 0xc000 + (imm16(w) & 0x7fff)
def sdisp(w):
    d = (w >> 6) & 0x1fff
    return d - 0x2000 if d & 0x1000 else d

def isa_gate(imgs):
    print("=== 0. ISA gate (top4==0, R1 convention) ===")
    for n, w in imgs.items():
        bad = sum(1 for x in w if x >> 28)
        print(f"  {n}: {len(w)} words, violations={bad} -> {'PASS' if bad==0 else 'FAIL'}")
        assert bad == 0

def annotate(words, i):
    w = words[i]; op, A, B, r = fields(w); im = imm16(w); a = byte_addr(w)
    if op == 0x18: return f"ST   r{r} -> [0x{a:04x}] {nm(a)}"
    if op == 0x19: return f"LD   r{r} <- [0x{a:04x}] {nm(a)}"
    if op == 0x1a: return f"LI   r{r}, 0x{im:04x}"
    if op == 0x1b: return f"OR   r{r}, 0x{im:04x}<<16"
    if op == 0x1e: return f"LDB  r{r} <- [0x{a:04x}] B={B} {nm(a)}"
    if op == 0x1f: return f"TSTB [0x{a:04x}] B={B} {nm(a)}"
    if op == 0x20: return f"TSTW [0x{a:04x}] bit{B} {nm(a)}"
    if op == 0x10: return f"LD10 r{r} <- [0x{a:04x}] B={B} {nm(a)}"
    if op == 0x11: return f"ST11 [0x{a:04x}] r{r} B={B} {nm(a)}"
    if op in (0x30, 0x31):
        d = sdisp(w); return f"BR{'cc' if op==0x30 else '  '} pc{d:+d} -> 0x{i+d:04x}"
    if op == 0x33 and (w & 0x3f) == 0: return "WAIT"
    if op == 0x01 and (w & 0x3f) == 0: return "RTI"
    if op == 0x00 and w == 0: return "NOP"
    if op == 0x1c: return f"MASK irq 0x{im:x}"
    if op == 0x1d: return f"UNMASK irq 0x{im:x}"
    if op == 0x38: return f"WAITIRQ 0x{im:x}"
    if op == 0x3c: return f"ACKIRQ 0x{im:x}"
    if 0x24 <= op <= 0x2f: return f"STop{op:02x} r{r} [0x{a:04x}] B={B} {nm(a)}"
    return f"op{op:02x} A=0x{A:04x} B={B} r={r}"

def touches(w):
    """MMIO-ish byte addresses a word touches under M1 (data-movement + bit-test ops)."""
    op = fields(w)[0]
    if op in (0x18,0x19,0x1e,0x1f,0x20,0x10,0x11) or 0x24 <= op <= 0x2f:
        return [byte_addr(w)]
    return []

def handler_digest(words, entry, maxw=48):
    """From a vector entry pc, walk until RTI (or maxw), collect branch targets + MMIO touched."""
    tgts, mmios, ops_seen = [], collections.Counter(), []
    for i in range(entry, min(entry + maxw, len(words))):
        w = words[i]; op = fields(w)[0]
        if op in (0x30, 0x31):
            t = i + sdisp(w); tgts.append(t)
        for a in touches(w):
            mmios[a] += 1
        if op == 0x01 and (w & 0x3f) == 0:
            ops_seen.append(f"RTI@{i:04x}"); break
        if op == 0x33 and (w & 0x3f) == 0:
            ops_seen.append(f"WAIT@{i:04x}")
    return tgts, mmios, ops_seen

def vector_map(imgs):
    print("\n=== 1. Vector table: slot -> effective entry (NOP fall-through) -> handler digest ===")
    out = {}
    for name, words in imgs.items():
        base = VEC_BASE[name]
        # effective entry per slot: first non-zero word at base+id..base+0x1f
        print(f"\n  [{name}] table base 0x{base:04x}")
        eff = {}
        for sid in range(0x20):
            pc = base + sid
            e = pc
            while e < base + 0x26 and words[e] == 0:
                e += 1
            eff[sid] = e
            w = words[e]; op = fields(w)[0]
            if e == base + 0x26 and op == 0x33:  # terminal WAIT+RTI block
                print(f"    id 0x{sid:02x} slot {pc:04x} -> {e:04x} (terminal WAIT+RTI idle)")
                continue
            desc = annotate(words, e)
            if op in (0x30, 0x31):
                tgts, mmios, extra = handler_digest(words, e + sdisp(words[e]))
                mm = ", ".join(f"0x{a:04x}{('/'+nm(a)) if nm(a) else ''}x{c}" for a, c in list(mmios.items())[:6])
                print(f"    id 0x{sid:02x} slot {pc:04x} -> {e:04x}: {desc} | handler MMIO[{mm}] {extra}")
            else:
                tgts, mmios, extra = handler_digest(words, e)
                mm = ", ".join(f"0x{a:04x}{('/'+nm(a)) if nm(a) else ''}x{c}" for a, c in list(mmios.items())[:6])
                print(f"    id 0x{sid:02x} slot {pc:04x} -> {e:04x}: {desc} | MMIO[{mm}] {extra}")
        out[name] = eff
    return out

def irq_census(imgs):
    print("\n=== 2. IRQ-op census (op1c MASK / op1d UNMASK / op38 WAITIRQ / op3c ACKIRQ) ===")
    cen = {}
    for name, words in imgs.items():
        sites = []
        for i, w in enumerate(words):
            op = fields(w)[0]
            if op in (0x1c, 0x1d, 0x38, 0x3c):
                kind = {0x1c:"MASK",0x1d:"UNMASK",0x38:"WAITIRQ",0x3c:"ACKIRQ"}[op]
                sites.append((i, kind, imm16(w)))
        cen[name] = sites
        ids = collections.defaultdict(lambda: [0,0,0,0])
        for _, k, iid in sites:
            ids[iid][("MASK","UNMASK","WAITIRQ","ACKIRQ").index(k)] += 1
        print(f"\n  [{name}] {len(sites)} sites; per-id (mask,unmask,wait,ack):")
        for iid in sorted(ids):
            print(f"    id 0x{iid:02x}: {tuple(ids[iid])}")
    return cen

def brackets(imgs, cen):
    print("\n=== 3. Bracket resource audit: MMIO touched inside op1c..op1d same-id pairs ===")
    for name, words in imgs.items():
        masks = [(i, iid) for i, k, iid in cen[name] if k == "MASK"]
        unms  = {(iid, i) for i, k, iid in cen[name] if k == "UNMASK"}
        per_id = collections.defaultdict(collections.Counter)
        n_open = 0
        for i, iid in masks:
            nxt = [j for k, j in unms if k == iid and i < j <= i + 80]
            if not nxt:
                n_open += 1; continue
            j = min(nxt)
            for x in range(i, j + 1):
                for a in touches(words[x]):
                    per_id[iid][a] += 1
        print(f"\n  [{name}] {len(masks)} MASK sites ({n_open} unpaired -> mask-to-RTI)")
        for iid in sorted(per_id):
            top = ", ".join(f"0x{a:04x}{('/'+nm(a)) if nm(a) else ''}x{c}" for a, c in per_id[iid].most_common(8))
            print(f"    id 0x{iid:02x} brackets protect: {top}")

def park_windows(imgs):
    print("\n=== 4. Wall-park window disassembly (spin body + WAIT) ===")
    for name, words in imgs.items():
        lo, hi = PARK[name]
        print(f"\n  [{name}] 0x{lo:04x}..0x{hi:04x}")
        for i in range(lo, hi):
            mark = ""
            op = fields(words[i])[0]
            if op in (0x1c, 0x1d, 0x38, 0x3c): mark = "   <== IRQ-OP"
            if op == 0x33 and (words[i] & 0x3f) == 0: mark = "   <== WAIT"
            print(f"    {i:04x}: {words[i]:07x}  {annotate(words,i)}{mark}")

def wait_sites(imgs):
    print("\n=== 5. WAIT (op33-zero) sites x3 + enclosing IRQ-op proximity ===")
    for name, words in imgs.items():
        waits = [i for i, w in enumerate(words) if fields(w)[0] == 0x33 and (w & 0x3f) == 0]
        print(f"\n  [{name}] {len(waits)} WAITs; those with an IRQ-op within +-12 words:")
        for i in waits:
            near = [(j, annotate(words, j)) for j in range(max(0, i-12), min(len(words), i+13))
                    if fields(words[j])[0] in (0x1c, 0x1d, 0x38, 0x3c)]
            if near:
                print(f"    WAIT@{i:04x}: " + "; ".join(f"{j:04x} {t}" for j, t in near))

def corpus_join(imgs):
    print("\n=== 6. runtime corpus: mpc samples inside park windows + co-fields ===")
    LOGDIRS = [os.path.expanduser(p) for p in
               ("~/Code/meson-vdec-hevc/testdata", "~/hevc-runs", "~/hevc-unattended")]
    rows = []
    pat = re.compile(r"mpc=([0-9a-f]+)")
    for d in LOGDIRS:
        if not os.path.isdir(d): continue
        for root, _, files in os.walk(d):
            for f in files:
                try: txt = open(os.path.join(root, f), errors="ignore").read()
                except Exception: continue
                for ln in txt.splitlines():
                    m = pat.search(ln)
                    if not m: continue
                    g = lambda k: (re.search(k + r"=([0-9a-fx/]+)", ln) or [None, None])[1]
                    rows.append((int(m.group(1), 16), g("st"), g("intr"), g("pcst"), f))
    print(f"  total mpc samples: {len(rows)}")
    for name, (lo, hi) in PARK.items():
        inw = [r for r in rows if lo <= r[0] <= hi]
        vals = collections.Counter(f"{r[0]:04x}" for r in inw)
        intr = collections.Counter(r[2] for r in inw if r[2])
        st   = collections.Counter(r[1] for r in inw if r[1])
        pcst = collections.Counter(r[3] for r in inw if r[3])
        print(f"  [{name}] window {lo:04x}-{hi:04x}: {len(inw)} hits  mpc={dict(vals.most_common(8))}")
        print(f"      intr={dict(intr.most_common(6))} st={dict(st)} pcst={dict(pcst.most_common(4))}")

if __name__ == "__main__":
    imgs = {n: load(p) for n, p in IMAGES.items()}
    isa_gate(imgs)
    vector_map(imgs)
    cen = irq_census(imgs)
    brackets(imgs, cen)
    park_windows(imgs)
    wait_sites(imgs)
    corpus_join(imgs)
