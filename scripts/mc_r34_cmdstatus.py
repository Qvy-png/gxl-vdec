#!/usr/bin/env python3
# R34 — parser_function/cmd_status vocabulary: full-corpus join + MANUAL_CMD
# readback consumer audit. Closes R33 §8 residue #1 (cmd_status 0/19/22 and
# parser_function 0/1/31 semantics). Conventions per R10/R22/R28/R31/R33:
#   28-bit instrs; fields op[27:22] A[21:9] B[8:5] r[4:0]; imm16=(w>>6)&0xffff;
#   byte addr = 0xc000+(imm16&0x7fff); op18=ST word, op19=LD word, op1a=LI,
#   op1b=OR<<16, op1e=LD byte-lane, op1f=bit-test byte-lane (bit=8*lane+B&7,
#   B bit3=invert), op20=bit-test word (B=bit index), op30/31 branch disp bits
#   18:6 signed, target=pc+disp; op33-zero=WAIT.
import struct, re, subprocess, collections, os

IMAGES = {
    "golden":  "/home/qvy/Code/amrisc-re/gxl_hevc.bin",
    "blob_12": "/home/qvy/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin",
    "v0.4":    "/home/qvy/Code/meson-vdec-hevc/fw/gxl_hevc_v0.4_2025.bin",
}
CMD = [0x0401,0x8401,0x0800,0x0402,0x9002,0x1423,0x8CC3,0x1423,0x8804,0x9825,
       0x0800,0x04FE,0x8406,0x8411,0x1800,0x8408,0x8409,0x8C2A,0x9C2B,0x1C00,
       0x840F,0x8407,0x8000,0x8408,0x2000,0xA800,0x8410,0x04DE,0x840C,0x840D,
       0xAC00,0xA000,0x08C0,0x08E0,0xA40E,0xFC00,0x7C00]
LOGDIRS = [os.path.expanduser(p) for p in
           ("~/Code/meson-vdec-hevc/testdata", "~/hevc-runs", "~/hevc-unattended")]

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
    print("=== 0. ISA gate (top4==0 invariant, R1 convention) ===")
    for n, w in imgs.items():
        bad = sum(1 for x in w if x >> 28)
        print(f"  {n}: {len(w)} words, top4!=0 violations = {bad} -> {'PASS' if bad==0 else 'FAIL'}")
        assert bad == 0

def annotate(words, i):
    op, A, B, r = fields(words[i])
    im = imm16(words[i])
    a = byte_addr(words[i])
    if op == 0x18: return f"ST   r{r} -> [0x{a:04x}] word"
    if op == 0x19: return f"LD   r{r} <- [0x{a:04x}] word"
    if op == 0x1a: return f"LI   r{r}, 0x{im:04x}"
    if op == 0x1b: return f"OR   r{r}, 0x{im:04x}<<16"
    if op == 0x1e: return f"LDB  r{r} <- [0x{a:04x}] B={B}"
    if op == 0x1f: return f"TSTB [0x{a:04x}] B={B} (bit {8*(B&3)+(B&7) if (B&8)==0 else 8*(B&3)+(B&7)})"
    if op == 0x20: return f"TSTW [0x{a:04x}] bit {B}"
    if op == 0x10: return f"LD10 r{r} <- [0x{a:04x}] B={B}"
    if op == 0x11: return f"ST11 [0x{a:04x}] r{r} B={B}"
    if op in (0x30, 0x31):
        d = sdisp(words[i])
        return f"BR{'cc' if op==0x30 else '  '} pc+{d:+d} -> 0x{i+d:04x}"
    if op == 0x33 and (words[i] & 0x3f) == 0: return "WAIT"
    if op == 0x01 and (words[i] & 0x3f) == 0: return "RTI"
    if op == 0x1c: return f"MASK irq {im if im<32 else A}"
    if op == 0x1d: return f"UNMASK irq {im if im<32 else A}"
    if 0x24 <= op <= 0x2f: return f"STop{op:02x} r{r} [0x{a:04x}] B={B}"
    return f"op{op:02x} A=0x{A:04x} B={B} r={r}"

def dump(words, lo, hi, tag=""):
    for i in range(max(0, lo), min(len(words), hi)):
        print(f"    {i:04x}: {words[i]:07x}  {annotate(words,i)} {tag if i==lo else ''}")

def manual_audit(imgs):
    print("\n=== 1. MANUAL_CMD 0xc4ac consumer audit (what does the mcu TEST "
          "on the readback?) ===")
    for name, words in imgs.items():
        st_sites  = [i for i, w in enumerate(words) if fields(w)[0] == 0x18 and byte_addr(w) == 0xc4ac]
        ld_sites  = [i for i, w in enumerate(words) if fields(w)[0] == 0x19 and byte_addr(w) == 0xc4ac]
        lane_sites= [i for i, w in enumerate(words) if fields(w)[0] in (0x1e,0x1f,0x10,0x11) and byte_addr(w) in (0xc4ac,0xc4ad,0xc4ae,0xc4af)]
        print(f"\n  [{name}] ST@{[hex(x) for x in st_sites]} LD@{[hex(x) for x in ld_sites]} laneops@{[hex(x) for x in lane_sites]}")
        for s in ld_sites:
            print(f"    --- LD site 0x{s:04x}: window 0x{s-6:04x}..0x{s+14:04x}")
            dump(words, s-6, s+15)

def corpus():
    print("\n=== 2. full pcst corpus join (pcst x co-fields) ===")
    rows = []
    pat = re.compile(r"pcst=([0-9a-f]+)")
    for d in LOGDIRS:
        if not os.path.isdir(d): continue
        for root, _, files in os.walk(d):
            for f in files:
                p = os.path.join(root, f)
                try: txt = open(p, errors="ignore").read()
                except Exception: continue
                for ln in txt.splitlines():
                    m = pat.search(ln)
                    if not m: continue
                    g = lambda k: (re.search(k + r"=([0-9a-fx/]+)", ln) or [None,None])[1]
                    rows.append(dict(pcst=int(m.group(1),16), st=g("st"), intr=g("intr"),
                                     mpc=g("mpc"), lvl=g("lvl"), rd=g("rd"), wr=g("wr"),
                                     wf=g("wf"), q=g("q"), srcq=g("srcq"), dp=g("dp"),
                                     outs=g("outputs"), src=f))
    by = collections.defaultdict(list)
    for r in rows: by[r["pcst"]].append(r)
    print(f"  total pcst samples: {len(rows)}, distinct: {len(by)}")
    for v, rs in sorted(by.items(), key=lambda kv: -len(kv[1])):
        cmd16, lo16 = (v >> 16) & 0xffff, v & 0xffff
        fn, stt = (lo16 >> 5) & 0x1f, lo16 & 0x1f
        pc = cmd16 >> 10
        idx = [i for i,c in enumerate(CMD) if c == cmd16]
        idxfam = [i for i,c in enumerate(CMD) if (c>>10) == pc and (c & 0x3f) == (cmd16 & 0x3f) and c != cmd16]
        def uniq(k):
            s = {r[k] for r in rs if r[k] is not None}
            return sorted(s)[:6]
        print(f"\n  pcst=0x{v:08x} x{len(rs)}  cmd16=0x{cmd16:04x} (idx {idx or 'LIVE arg of '+str(idxfam)})"
              f" parser_command[5:0]=0x{pc:02x} fn={fn} st={stt}")
        print(f"    st={uniq('st')} intr={uniq('intr')} mpc={uniq('mpc')} wf={uniq('wf')}")
        print(f"    rd distinct={len(uniq('rd'))}{uniq('rd')[:3]} lvl distinct={len(uniq('lvl'))}{uniq('lvl')[:3]}")
        print(f"    wr distinct={len(uniq('wr'))}{uniq('wr')[:3]} srcs={sorted({os.path.basename(r['src']) for r in rs})[:4]}")
    return by

def table_decode():
    print("\n=== 3. program context around observed commands (op8 field-selector family) ===")
    for name, cmd in (("healthy idx1",0x8401), ("idx26",0x8410), ("wall idx34",0xA40E),
                      ("live wall",0xA41F), ("END idx35",0xFC00)):
        i = CMD.index(cmd) if cmd in CMD else None
        print(f"  {name}: 0x{cmd:04x}" + (f" idx={i}" if i is not None else " (not a table word — live arg)"))
    # op8 sm1 args sorted = field selector numbering
    fam = [(i, c & 0x3ff) for i, c in enumerate(CMD) if (c >> 14) == 0b10 and ((c >> 10) & 3) == 1]
    print("  op8-sm1 arg set:", sorted(a for _, a in fam), "idxs:", sorted(i for i, _ in fam))
    # observed pcst st values vs fn
    print("  observed (cmd16, fn, st): (8401,1,22) (8410,0,19) (a41f,31,0) (fc00,0,0)")
    print("  DEC_STATUS host cmd vocabulary for contrast: 04 05 08 0a 0e f0 ff")

if __name__ == "__main__":
    imgs = {n: load(p) for n, p in IMAGES.items()}
    isa_gate(imgs)
    manual_audit(imgs)
    corpus()
    table_decode()
