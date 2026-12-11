#!/usr/bin/env python3
# R33 — TXHD HEVC_PARSER module field map applied to the wall class.
# Inputs: external/vendor-regs/secure_apb-hevc-txhd.h (parser block 0x3110-0x313f),
# the 37-word program (codec_hevc_common.c:16), SKIP_CFG values, board-log pcst
# corpus, and the 3 mcu fw images. ISA model per R10/R22/R28:
#   28-bit instrs; imm16=(w>>6)&0xffff; byte addr = 0xc000+(imm&0x7fff);
#   op18=ST word, op19=LD word, op1a=LI r,imm16, op1b=OR r,imm16<<16,
#   op1e=LD byte-lane, op1f=bit-test byte-lane, op20=bit-test word,
#   ops 0x24-0x2f ST-class (0x28-2f MMIO lanes, 0x24/25 staging),
#   op30/31 branch disp bits 18:6 signed, target pc+disp; op33-zero=WAIT.
import struct, re, subprocess, collections, sys

TXHD = "/home/qvy/Code/meson-vdec-hevc/external/vendor-regs/secure_apb-hevc-txhd.h"
IMAGES = {
    "golden":  "/home/qvy/Code/amrisc-re/gxl_hevc.bin",
    "blob_12": "/home/qvy/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin",
    "v0.4":    "/home/qvy/Code/meson-vdec-hevc/fw/gxl_hevc_v0.4_2025.bin",
}
CMD = [0x0401,0x8401,0x0800,0x0402,0x9002,0x1423,0x8CC3,0x1423,0x8804,0x9825,
       0x0800,0x04FE,0x8406,0x8411,0x1800,0x8408,0x8409,0x8C2A,0x9C2B,0x1C00,
       0x840F,0x8407,0x8000,0x8408,0x2000,0xA800,0x8410,0x04DE,0x840C,0x840D,
       0xAC00,0xA000,0x08C0,0x08E0,0xA40E,0xFC00,0x7C00]
SKIP = {0: 0x0000090b, 1: 0x1b14140f, 2: 0x001b1910}
SKIP_NAMES = {  # per TXHD HEVC_PARSER_CMD_SKIP_0/1/2 field comments
    0: ["skip_addr_SaoMerge(b7:0)", "skip_addr_SaoOffData(b15:8)", "-", "-"],
    1: ["slice_type_I(b7:0)", "slice_type_P(b15:8)", "slice_type_B(b23:16)", "slice_type_RET(b31:24)"],
    2: ["pred_mode_INTRA(b7:0)", "pred_mode_INTER(b15:8)", "pred_mode_RET(b23:16)", "reserved(b31:24)"],
}
# parser-module regs (word idx 0x3110-0x313f -> GXL byte addr 0xc440-0xc4fc)
OUT_REGS = {0x444:"SLICE_INFO", 0x458:"LCU_INFO", 0x45c:"HEADER_INFO",
            0x494:"HEADER_INFO2", 0x498:"QUANT_READ", 0x460:"RESULT_0",
            0x464:"RESULT_1", 0x468:"RESULT_2", 0x46c:"RESULT_3",
            0x48c:"PICTURE_SIZE", 0x440:"CABAC?/0x3110", 0x44c:"CORE_CTRL",
            0x450:"CMD_FETCH", 0x454:"CMD_STATUS", 0x484:"PARSER_INT_STATUS",
            0x488:"IF_CONTROL", 0x490:"LCU_START", 0x4a0:"CMD_SKIP_0",
            0x4a4:"CMD_SKIP_1", 0x4a8:"CMD_SKIP_2", 0x4ac:"MANUAL_CMD",
            0x4b0:"MEM_RD_ADDR", 0x4b4:"MEM_WR_ADDR", 0x4b8:"MEM_RW_DATA",
            0x43c:"ELEMENT_RESULT", 0x438:"SHIFT_COMMAND"}

def load(path, limit=16384):
    fw = open(path, "rb").read()[:limit]
    return [struct.unpack_from("<I", fw, i)[0] & 0x0fffffff for i in range(0, len(fw), 4)]

def fields(w): return (w >> 22) & 0x3f, (w >> 9) & 0x1fff, (w >> 5) & 0xf, w & 0x1f
def imm16(w):  return (w >> 6) & 0xffff

def is_st(op):  return op == 0x18 or 0x28 <= op <= 0x2f or op in (0x24, 0x25) or op in (0x11, 0x12, 0x15, 0x16)
def is_ld(op):  return op in (0x19, 0x10, 0x1e)
def byte_addr(w):
    a = imm16(w) & 0x7fff
    return 0xc000 + a

def mem_bank(v):
    v &= 0x3ff
    if v < 256:   return f"stream_fifo[{v}]"
    if v < 320:   return f"context_mem[{v-256}]"
    if v < 449:   return f"cmd_mem_RD[{v-320}]"
    if 512 <= v < 641: return f"cmd_mem_WR[{v-512}]"
    return f"OUT-OF-MAP[{v}]"

def trace_li(words, i, reg, back=10):
    """reconstruct the value loaded into reg by op1a LI / op1b OR<<16 before site i"""
    val, src = None, []
    for j in range(max(0, i - back), i):
        op, A, B, r = fields(words[j])
        if r != reg: continue
        if op == 0x1a: val = imm16(words[j]) & 0xffff; src.append((j, f"LI 0x{val:x}"))
        elif op == 0x1b:
            v2 = imm16(words[j]) & 0xffff
            val = (val or 0) | (v2 << 16); src.append((j, f"OR 0x{v2:x}<<16"))
        elif op in (0x19, 0x10, 0x1e): val = None; src.append((j, "LD-fed(cold)"))
    return val, src

def txhd_block():
    txt = open(TXHD).read().splitlines()
    out, cmt = {}, []
    for ln in txt:
        s = ln.strip()
        if s.startswith("//"):
            cmt.append(s[2:].strip())
        elif s.startswith("#define HEVC_"):
            m = re.match(r"#define\s+(\S+)\s+\(\((0x31[0-9a-f]+)\s*<<", s)
            if m: out[m.group(1)] = (int(m.group(2), 16), cmt[-14:])
            cmt = []
        else:
            cmt = []
    return out

def decode_pcst():
    print("=== 1. pcst corpus re-decoded under TXHD CMD_STATUS map "
          "(hi16=parser_cmd, [9:5]=parser_function, [4:0]=cmd_status) ===")
    o = subprocess.run("grep -rhoE 'pcst=[0-9a-f]+' ~/Code/meson-vdec-hevc/testdata/ "
                       "~/hevc-unattended/ 2>/dev/null | sort | uniq -c | sort -rn",
                       shell=True, capture_output=True, text=True).stdout
    for ln in o.splitlines():
        m = re.match(r"\s*(\d+)\s+pcst=([0-9a-f]+)", ln)
        if not m: continue
        n, v = int(m.group(1)), int(m.group(2), 16)
        hi, lo = v >> 16, v & 0xffff
        fn, st = (lo >> 5) & 0x1f, lo & 0x1f
        idx = CMD.index(hi) if hi in CMD else None
        live = ""
        if idx is None:
            for i, w in enumerate(CMD):
                if (w & 0xFC00) == (hi & 0xFC00):
                    idx, live = i, f" (arg LIVE {w & 0x3ff:#x}->{hi & 0x3ff:#x})"
        pcmd6 = (hi >> 10) & 0x3f
        print(f"  {v:#010x} x{n}: cmd={hi:#06x} idx={idx}{live} "
              f"parser_command[5:0]={pcmd6:#02x} function={fn}({fn:#02x}) cmd_status={st}({st:#02x})")

def program():
    print("\n=== 2. 37-word program + NAMED skip targets (TXHD SKIP_0/1/2) ===")
    roles = {}
    for k, v in SKIP.items():
        for b in range(4):
            idx = (v >> (8 * b)) & 0xff
            roles.setdefault(idx, []).append(f"SKIP_{k}.{SKIP_NAMES[k][b].split('(')[0]}")
    for i, w in enumerate(CMD):
        op, svc, sm, arg = (w >> 12) & 0xf, (w >> 12) & 1, (w >> 10) & 3, w & 0x3ff
        note = " ".join(roles.get(i, []))
        print(f" {i:2d} {w:#06x} op{op:X} sm{sm} arg={arg:#04x}{' [svc]' if svc else ''}  {note}")

def census(name):
    words = load(IMAGES[name])
    print(f"\n=== 3. fw census {name}: MANUAL_CMD / MEM window / output-reg directions ===")
    dirs = collections.defaultdict(lambda: [0, 0])  # reg -> [LD, ST]
    manual_st, manual_ld, memrd, memwr, memdata = [], [], [], [], []
    for i, w in enumerate(words):
        op, A, B, r = fields(w)
        a = byte_addr(w)
        if not (0xc440 <= a <= 0xc4fc): continue
        off = a - 0xc000
        nm = OUT_REGS.get(off, f"0x{off:03x}")
        if is_ld(op): dirs[nm][0] += 1
        elif is_st(op) or op in (0x1f, 0x20): dirs[nm][1] += 1 if is_st(op) else 0
        if op == 0x18 and off == 0x4ac:
            val, src = trace_li(words, i, r)
            manual_st.append((i, val, src))
        if op == 0x19 and off == 0x4ac:
            manual_ld.append(i)
        if op == 0x18 and off == 0x4b0:
            val, src = trace_li(words, i, r)
            memrd.append((i, val, src))
        if op == 0x18 and off == 0x4b4:
            val, src = trace_li(words, i, r)
            memwr.append((i, val, src))
        if off == 0x4b8:
            memdata.append((i, "LD" if is_ld(op) else "ST"))
    print("  reg: LD/ST word+lane sites:")
    for nm, (ld, st) in sorted(dirs.items()):
        print(f"    {nm:18s} LD={ld:3d} ST={st:3d}")
    print("  MANUAL_CMD 0xc4ac ST-word sites (write = [24:16]context_addr|[15:0]cmd):")
    for i, val, src in manual_st:
        if val is None:
            print(f"    0x{i:04x}: LD-fed value (not LI-composable)")
        else:
            ctx, cmd = (val >> 16) & 0x1ff, val & 0xffff
            print(f"    0x{i:04x}: val={val:#09x} ctx_addr={ctx:#04x} cmd={cmd:#06x}"
                  + ("  <- WALL CMD" if cmd == 0xa41f else ""))
    print("  MANUAL_CMD 0xc4ac LD-word sites (read = bin results/ready/status/data):")
    for i in manual_ld:
        # what does the mcu test right after?
        nxt = []
        for j in range(i + 1, min(i + 6, len(words))):
            op2, A2, B2, r2 = fields(words[j])
            if op2 in (0x1f, 0x20): nxt.append(f"bit-test B={B2} A={A2:#x}")
            elif op2 in (0x1e,): nxt.append(f"lane-op B={B2}")
            elif op2 in (0x30, 0x31):
                disp = (words[j] >> 6) & 0x1fff
                if disp & 0x1000: disp -= 0x2000
                nxt.append(f"BR{op2-0x2f:x}->{j+disp:#x}")
        print(f"    0x{i:04x}: " + "; ".join(nxt))
    print("  MEM_RD_ADDR 0xc4b0 ST sites (read-address port):")
    for i, val, src in memrd:
        print(f"    0x{i:04x}: " + (f"cell={val & 0x3ff} -> {mem_bank(val)}" if val is not None else "LD-fed"))
    print("  MEM_WR_ADDR 0xc4b4 ST sites (write-address port):")
    for i, val, src in memwr:
        print(f"    0x{i:04x}: " + (f"cell={val & 0x3ff} -> {mem_bank(val)}" if val is not None else "LD-fed"))
    print(f"  MEM_RW_DATA 0xc4b8 sites: {collections.Counter(d for _, d in memdata)}")
    for i, d in memdata:
        print(f"    0x{i:04x}: {d}")

if __name__ == "__main__":
    decode_pcst()
    program()
    for nm in IMAGES:
        census(nm)
    print("\n=== 4. TXHD parser-block field map (extracted) ===")
    for reg, (idx, cmts) in sorted(txhd_block().items()):
        if 0x3110 <= idx <= 0x313f and cmts:
            print(f"  {reg} (0x{idx:04x} -> GXL 0x{0xc440 + (idx - 0x3110) * 4:#x}):")
            for c in cmts:
                if c: print(f"      {c}")
