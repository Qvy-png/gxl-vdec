#!/usr/bin/env python3
# R15 — parser-cmd table ISA decode.
# Evidence: (a) mcu disasm at the two CMD_FETCH(0x450) poll sites per image,
# (b) the 37-word program structure, (c) SKIP_CFG byte lists, (d) observed pcst
# values from board logs. ISA model per R2/R8/R10/R12/R14 (docs/re-mcu-regwrites.md):
#   28-bit instrs op[27:22] A[21:9] B[8:5] r[4:0]; imm16=(w>>6)&0xffff byte operand
#   from 0xc000; WAIT = 0x0cc00000; branches disp = bits 18:6 13-bit signed, pc+disp.
import struct, re, sys, collections

def load(path, limit=16384):
    fw = open(path, "rb").read()[:limit]
    return [struct.unpack_from("<I", fw, i)[0] & 0x0fffffff for i in range(0, len(fw), 4)]

NAMES = {
    0x440: "CABAC_CONTROL", 0x444: "SLICE_INFO", 0x448: "CMD_WRITE",
    0x44c: "PARSER_CORE_CTRL", 0x450: "CMD_FETCH", 0x454: "CMD_STATUS",
    0x458: "LCU_INFO", 0x45c: "HEADER_INFO", 0x300: "SCRATCH_0/DEC_STATUS",
    0x304: "SCRATCH_1/RPM", 0xc14: "INTR_REQ", 0x334: "SCRATCH_D/SCALELUT",
    0x338: "SCRATCH_E/WAIT_FLAG", 0x33c: "SCRATCH_F/LMEM_DUMP",
    0x340: "SCRATCH_G", 0x344: "SCRATCH_H", 0x34c: "SCRATCH_J/CUR_NAL",
    0x350: "SCRATCH_K", 0x354: "SCRATCH_L", 0x358: "SCRATCH_M", 0x35c: "SCRATCH_N/DECODE_SIZE",
    0x348: "SCRATCH_I/NAL_SEARCH_CTL",
    0x400: "PARSER_VERSION", 0x404: "STREAM_CONTROL", 0x414: "STREAM_RD",
    0x418: "STREAM_STATUS", 0x41c: "STREAM_LEVEL", 0x420: "SHIFT_STATUS",
    0x424: "SHIFT_STARTCODE", 0x428: "SHIFT_BYTE_COUNT", 0x42c: "SHIFT_START_ADDR",
    0x430: "SHIFTED_DATA", 0x434: "SHIFT_LEN", 0x438: "SHIFT_COMMAND",
    0x43c: "SHIFT_MODE", 0x810: "MPRED_INT_STATUS", 0xd810 & 0xffff: "SAO_INT_STATUS(g)",
}
MEMOPS = (0x18, 0x19, 0x1f, 0x20)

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
        return f"{kind} r{r}, [0x{a:04x}]  ; {NAMES.get(a,'?')}"
    if op in range(0x24, 0x30):
        if imm & 0x8000:
            a = imm & 0x7fff
            return f"ST?{op:02x} r{r}, [0x{a:04x}]  ; {NAMES.get(a,'?')}"
        return f"DMEM r{r}, [0x{imm:04x}]  ; cell"
    if op in (0x30, 0x31):
        disp = (w >> 6) & 0x1fff
        if disp & 0x1000: disp -= 0x2000
        return f"BR{op-0x2f:x} r{r} -> 0x{i + disp:x} (delta {disp:+d})"
    if op == 0x33: return "RTI/RET"
    return f"op{op:02x} A=0x{A:x} B={B} r={r} imm=0x{imm:x}"

NAMES.update({
    0x444: "SLICE_INFO", 0x460: "RESULT_0", 0x464: "RESULT_1", 0x468: "RESULT_2",
    0x46c: "RESULT_3", 0x484: "PARSER_INT_STATUS", 0x488: "IF_CONTROL",
    0x48c: "PICTURE_SIZE", 0x494: "HEADER_INFO2", 0x498: "QUANT_READ",
    0x4ac: "MANUAL_CMD", 0x4b0: "MEM_RD_ADDR", 0x4b4: "MEM_WR_ADDR", 0x4b8: "MEM_RW_DATA",
})

IMAGES = {
    "golden":   ("/home/qvy/Code/amrisc-re/gxl_hevc.bin", 0x13d, 0x2f1),
    "blob_12":  ("/home/qvy/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin", 0x12f, 0x2e5),
    "v0.4":     ("/home/qvy/Code/meson-vdec-hevc/fw/gxl_hevc_v0.4_2025.bin", 0x16e, 0x335),
}

# the 37-word program (vendor vh265.c:619 == mainline codec_hevc_common.c:16, byte-identical)
CMD = [0x0401,0x8401,0x0800,0x0402,0x9002,0x1423,0x8CC3,0x1423,0x8804,0x9825,
       0x0800,0x04FE,0x8406,0x8411,0x1800,0x8408,0x8409,0x8C2A,0x9C2B,0x1C00,
       0x840F,0x8407,0x8000,0x8408,0x2000,0xA800,0x8410,0x04DE,0x840C,0x840D,
       0xAC00,0xA000,0x08C0,0x08E0,0xA40E,0xFC00,0x7C00]
SKIP = {0: 0x0000090b, 1: 0x1b14140f, 2: 0x001b1910}
PCST_OBS = {0xa41f03e0: 296, 0x84100013: 24, 0xfc000000: 13, 0x84010036: 8}

def cmd_split(w):
    """field model: op[15:12] svc=bit12 sm=[11:10] arg=[9:0]"""
    return (w >> 12) & 0xf, (w >> 12) & 1, (w >> 10) & 3, w & 0x3ff

def table():
    print("idx  word    op svc sm arg   note")
    for i, w in enumerate(CMD):
        op, svc, sm, arg = cmd_split(w)
        note = ""
        if svc:
            note = "MCU-call" + (" END" if op in (7, 15) else "")
        for pc in PCST_OBS:
            if (pc >> 16) == w: note += f" pcst-exact x{PCST_OBS[pc]}"
            elif (pc >> 16) & 0xFC00 == w & 0xFC00 and (pc >> 16) != w:
                note += f" pcst-live x{PCST_OBS[pc]} (arg live: {w&0x3ff:#x}->{pc>>16&0x3ff:#x})"
        print(f"{i:3d}  {w:#06x}  {op:2d}  {svc}   {sm}  {arg:#04x}  {note}")
    print("\nSKIP_CFG byte-lists (LE):")
    for k, v in SKIP.items():
        idxs = [(v >> (8*j)) & 0xff for j in range(4)]
        print(f"  SKIP_{k} = {v:#010x} -> idxs {idxs} -> " +
              ", ".join(f"{i}:{CMD[i]:#06x}" if i < 37 else "OOR" for i in idxs))
    # pcst obs vs table
    print("\npcst_hi vs table membership:")
    for pc, n in PCST_OBS.items():
        hi = pc >> 16
        in_t = hi in CMD
        print(f"  {pc:#010x} x{n}: hi={hi:#06x} in-table={in_t}"
              + ("" if in_t else f" (nearest: idx {CMD.index(hi & ~0x3ff | (CMD[34]&0x3ff)) if False else 34} 0xA40E-class)" if hi & 0xFC00 == 0xA400 else ""))

def results(name="blob_12"):
    path = IMAGES[name][0]
    words = load(path)
    targets = [0x444, 0x458, 0x45c, 0x460, 0x464, 0x468, 0x46c, 0x48c, 0x494, 0x498,
               0x4ac, 0x4b0, 0x4b4, 0x4b8]
    print(f"--- {name}: mcu refs to parser-core result/info window ---")
    for i, w in enumerate(words):
        op, A, B, r = fields(w)
        imm = (w >> 6) & 0xffff
        if op in MEMOPS or op in range(0x24, 0x30):
            a = imm & 0x7fff
            if a in targets:
                print(f"  0x{i:04x}: {dis(words, i)}")

def dump(words, center, before=14, after=26, tag=""):
    print(f"--- {tag} around 0x{center:x} ---")
    for i in range(max(0, center - before), min(len(words), center + after)):
        mark = ">>" if i == center else "  "
        print(f"{mark} 0x{i:04x}: {dis(words, i)}")

if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else "fetch"
    if what == "table":
        table()
    elif what == "results":
        for nm in IMAGES:
            results(nm)
            print()
    elif what == "fetch":
        for name, (path, s1, s2) in IMAGES.items():
            words = load(path)
            dump(words, s1, tag=f"{name} site1")
            print()
            dump(words, s2, tag=f"{name} site2")
            print()
