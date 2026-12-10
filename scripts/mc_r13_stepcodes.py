#!/usr/bin/env python3
# R13 (RE tick 17 deepening) — STEP-CODE DECODE TABLE for H13.
# H13 arms a read-only kthread polling HEVC_ASSIST_SCRATCH_0 (DEC_STATUS) every
# <=5 ms to catch the mcu's transient byte-1 step codes (bits 15:8) between host
# commands. R12 proved the step-code stores sit INSIDE the dispatch arms, so the
# poll decodes WHICH ARM ran — but only with the value->site vocabulary.
#
# This script extracts it offline for all 3 images:
#  - every MMIO store into the SCRATCH window (bytes 0xc300-0xc35c), classified
#    by byte slot (0x301 = DEC_STATUS byte-1 = the H13 channel; siblings =
#    per-arm trace tags incl. SCRATCH_1/DECODE_INFO and SCRATCH_G/DEBUG_REG1)
#  - source staging per site: LI constant (decoded vs vendor DEC_STATUS enum),
#    LOAD of DEC_STATUS itself (command echo), or computed (bitfield ops)
#  - blob_12 region context + nearest preceding WAIT + following branch
#  - blob_12 -> v0.4 delta for the H3 roll
#
# Models consumed (all previously validated): R2 imm16 address model
# (imm16=(w>>6)&0xffff, bit15=write flag, byte addr 0xc000+imm&0x7fff),
# R10 branch model (disp=bits18:6 s13 words, target=pc+disp), R12 dispatch
# structure + cc field (bits 21:19). LI = op 0x1a, value = A = bits 22:9.
# ISA gate (top4==0) re-verified before any decode, per loop doctrine.
import struct, collections

IMGS = {
    'golden':  '/home/qvy/Code/amrisc-re/gxl_hevc.bin',
    'blob_12': '/home/qvy/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin',
    'v0.4':    '/home/qvy/Code/meson-vdec-hevc/fw/gxl_hevc_v0.4_2025.bin',
}

# Vendor DEC_STATUS vocabulary (vh265.c:574-606, amrisc-re snapshot)
VENDOR_CODES = {
    0x00: 'DEC_IDLE', 0x01: 'NAL_UNIT_VPS', 0x02: 'NAL_UNIT_SPS',
    0x03: 'NAL_UNIT_PPS', 0x04: 'NAL_UNIT_CODED_SLICE_SEGMENT',
    0x05: 'CODED_SLICE_SEGMENT_DAT', 0x06: 'SLICE_DECODING', 0x07: 'NAL_UNIT_SEI',
    0x08: 'SLICE_SEGMENT_DONE', 0x09: 'NAL_SEARCH_DONE', 0x0a: 'DECPIC_DATA_DONE',
    0x0b: 'DECPIC_DATA_ERROR', 0x0c: 'SEI_DAT', 0x0d: 'SEI_DAT_DONE',
    0x0e: 'NAL_DECODE_DONE', 0x12: 'DATA_REQUEST', 0x20: 'DECODE_BUFEMPTY',
    0x21: 'DECODE_TIMEOUT', 0x22: 'SEARCH_BUFEMPTY', 0x23: 'DECODE_OVER_SIZE',
    0x24: 'DECODE_BUFEMPTY2', 0x30: 'DUMP_LMEM', 0x50: 'FIND_NEXT_PIC_NAL',
    0x51: 'FIND_NEXT_DVEL_NAL', 0x80: '4k2k_60HZ_NOT_SUPPORT',
    0xf0: 'DISCARD_NAL', 0xfd: 'ACTION_DEC_CONT', 0xfe: 'ACTION_ERROR',
    0xff: 'ACTION_DONE',
}

# SCRATCH byte-slot names (GXL hevc_regs.h: SCRATCH_n = 0xc300+4n;
# vh265.c:734 DECODE_INFO = SCRATCH_1; skill: DEBUG_REG1/2 = SCRATCH_G/H)
def slot_name(a):
    base, off = a & ~3, a & 3
    names = {0x300: 'SCRATCH_0/DEC_STATUS', 0x304: 'SCRATCH_1/DECODE_INFO',
             0x308: 'SCRATCH_2', 0x30c: 'SCRATCH_3', 0x310: 'SCRATCH_4',
             0x314: 'SCRATCH_5', 0x318: 'SCRATCH_6', 0x31c: 'SCRATCH_7',
             0x320: 'SCRATCH_8', 0x324: 'SCRATCH_9', 0x328: 'SCRATCH_A',
             0x32c: 'SCRATCH_B', 0x330: 'SCRATCH_C', 0x334: 'SCRATCH_D/SCALELUT',
             0x338: 'SCRATCH_E/WAIT_FLAG', 0x33c: 'SCRATCH_F/LMEM_DUMP_ADR',
             0x340: 'SCRATCH_G/DEBUG_REG1', 0x344: 'SCRATCH_H/DEBUG_REG2',
             0x348: 'SCRATCH_I', 0x34c: 'SCRATCH_J/CUR_NAL_UNIT_TYPE'}
    if base not in names: return f'?0x{a:04x}'
    return f'{names[base]}+{off}' if off else names[base]

# blob_12 region map (R12 docs/re-r12-dispatch.md)
B12_REGIONS = [
    (0x0027, 0x00f6, 'wake+dispatch chain'),
    (0x0140, 0x017f, 'service/RPM staging'),
    (0x0180, 0x01fb, 'geometry/IPP config'),
    (0x01dc, 0x01ea, 'idle-poll variant'),
    (0x0206, 0x0272, 'wait@0x206 region'),
    (0x0273, 0x0275, 'idle-return head'),
    (0x0276, 0x02ff, 'handlers A'),
    (0x0300, 0x03ff, 'handlers B'),
    (0x0400, 0x06e7, 'handlers C (0x5e2-0x6b0 dump)'),
    (0x06e8, 0x0701, 'VLD shift-refill loop'),
    (0x0702, 0x076f, 'handlers D'),
    (0x0770, 0x0771, 'DEC_STATUS self-spin'),
    (0x0772, 0x08f6, 'handlers E'),
    (0x08f7, 0x0f2e, 'handlers F'),
    (0x0f2f, 0x0f33, 'done region'),
    (0x0f34, 0x0fff, 'tail (SAO poll 0xf3a)'),
]
def b12_region(pc):
    for lo, hi, nm in B12_REGIONS:
        if lo <= pc <= hi: return nm
    return 'other'

LOADS = (0x18, 0x19, 0x1f, 0x20)
STORES = tuple(range(0x24, 0x30))

def load(p):
    raw = open(p, 'rb').read()
    return [struct.unpack_from('<I', raw, i)[0] & 0x0fffffff for i in range(0, len(raw), 4)]

def op(w):  return (w >> 22) & 0x3f
def A(w):   return (w >> 9) & 0x1fff
def r(w):   return w & 0x1f
def imm(w): return (w >> 6) & 0xffff
def is_wait(w): return w == 0x0cc00000
def is_rti(w):  return w == 0x00400000
def branch_target(w, pc):
    if op(w) not in (0x30, 0x31): return None
    d = (w >> 6) & 0x1fff
    if d & 0x1000: d -= 0x2000
    return pc + d

def trace(ws, site):
    """Backward-trace the store's source register. Returns (kind, detail, flags).
    kind: const (LI), cmd-echo (LD 0x300), copy (LD other), computed (ALU), unknown."""
    reg = r(ws[site])
    flags = ''
    for d in range(1, 65):
        i = site - d
        if i < 0: break
        w = ws[i]
        o = op(w)
        if is_rti(w):
            return 'unknown', f'rti@0x{i:04x}', flags
        if w == 0:
            continue  # nop/pad
        if is_wait(w):
            flags += f'xwait@0x{i:04x} '
            continue
        if o in (0x30, 0x31):
            flags += f'xbr@0x{i:04x} '
            continue
        if r(w) != reg:
            continue  # instruction does not write our source register
        if o == 0x1a:
            return 'const', A(w), flags
        if o in LOADS:
            a = imm(w) & 0x7fff
            if a == 0x300: return 'cmd-echo', f'LD[0x300]@0x{i:04x}', flags
            return 'copy', f'LD[0x{a:04x}]@0x{i:04x}', flags
        if o in STORES:
            continue  # stores don't write registers
        # any other op writing reg = ALU/bitfield staging
        return 'computed', f'op{o:02x}@0x{i:04x}(A={A(w):#x})', flags
    return 'unknown', 'window', flags

def next_branch(ws, site, limit=8):
    for i in range(site + 1, min(len(ws), site + 1 + limit)):
        t = branch_target(ws[i], i)
        if t is not None:
            kind = 'b' if op(ws[i]) == 0x31 else 'bif'
            return f'{kind}->0x{t:04x}'
    return ''

def nearest_wait_before(ws, site):
    for i in range(site - 1, max(site - 200, -1), -1):
        if is_wait(ws[i]): return i
    return None

def census(ws, name):
    print(f'\n===== {name} =====')
    sites = []
    for i, w in enumerate(ws):
        if op(w) in STORES and imm(w) & 0x8000:
            a = imm(w) & 0x7fff
            if 0x300 <= a <= 0x35c:
                sites.append((i, a))
    b1 = [i for i, a in sites if a == 0x301]
    sib = [(i, a) for i, a in sites if a not in (0x300, 0x301)]
    word_echo = [i for i, a in sites if a == 0x300]
    print(f'  SCRATCH-window MMIO stores: byte-1(0x301) x{len(b1)}, '
          f'word(0x300) x{len(word_echo)}, sibling byte slots x{sib and len(sib) or 0}')
    rows = []
    for s in b1:
        kind, detail, flags = trace(ws, s)
        rows.append((s, kind, detail, flags))
    print(f'\n  H13 PRIMARY CHANNEL — DEC_STATUS byte-1 (bits 15:8) stores:')
    print(f'    {"site":>7} {"kind":>9} {"value/meaning":<38} {"region":<26} {"after-WAIT":>10} follow')
    for s, kind, detail, flags in rows:
        if kind == 'const' and isinstance(detail, int):
            mean = f'{detail:#x} = {VENDOR_CODES.get(detail & 0xff, "?")}'
        elif kind == 'cmd-echo':
            mean = 'DEC_STATUS value (host cmd echo)'
        elif kind == 'copy':
            mean = f'{detail}'
        else:
            mean = f'{detail}'
        regnm = b12_region(s) if name == 'blob_12' else '-'
        wpos = nearest_wait_before(ws, s)
        fl = (' ' + flags.strip()) if flags else ''
        print(f'    {s:#07x} {kind:>9} {mean:<38} {regnm:<26} '
              f'{(f"0x{wpos:04x}" if wpos is not None else "-"):>10} {next_branch(ws, s)}{fl}')
    consts = collections.Counter(d for _, k, d, _ in rows if k == 'const')
    print(f'  const-stamp histogram: ' +
          ', '.join(f'{v:#x}({VENDOR_CODES.get(v & 0xff, "?")})x{n}' for v, n in sorted(consts.items())))
    kinds = collections.Counter(k for _, k, _, _ in rows)
    print(f'  staging classes: {dict(kinds)}')
    print(f'\n  SIBLING TRACE-TAG SLOTS (same echo family, NOT cleared by word-echo):')
    for s, a in sib:
        kind, detail, flags = trace(ws, s)
        v = f'{detail:#x}={VENDOR_CODES.get(detail & 0xff, "?")}' if kind == 'const' else detail
        regnm = b12_region(s) if name == 'blob_12' else '-'
        print(f'    0x{s:04x} -> {slot_name(a):<28} {kind:>9} {v}  [{regnm}]')
    return rows

def delta(a_rows, b_rows):
    print('\n===== blob_12 -> v0.4 byte-1 staging-class histogram (relocation-robust) =====')
    def key(k, d):
        if k == 'const': return f'const:{d:#x}({VENDOR_CODES.get(d & 0xff, "?")})'
        if k == 'computed': return 'computed:' + d.split('(')[0].split('@')[0] + d.split('(')[1].rstrip(')') if '(' in d else k
        if k == 'copy': return 'copy:' + d.split(']')[0] + ']'
        return k
    ca = collections.Counter(key(k, d) for _, k, d, _ in a_rows)
    cb = collections.Counter(key(k, d) for _, k, d, _ in b_rows)
    for cls in sorted(set(ca) | set(cb)):
        mark = '  SAME' if ca.get(cls, 0) == cb.get(cls, 0) else '  DELTA'
        print(f' {mark}  {cls}: blob_12 x{ca.get(cls, 0)} -> v0.4 x{cb.get(cls, 0)}')

def main():
    imgs = {}
    print('== 0. ISA gate (critical rule: verify before disassembling) ==')
    for k, p in IMGS.items():
        raw = open(p, 'rb').read()
        bad = sum(1 for i in range(0, len(raw), 4)
                  if (struct.unpack_from('<I', raw, i)[0] >> 28) != 0)
        n = len(raw) // 4
        assert bad == 0, f'{k}: {bad} top4 violations — NOT AMRISC, abort'
        imgs[k] = load(p)
        print(f'  {k}: {n} words, top4==0 PASS')
    rows = {k: census(imgs[k], k) for k in ('golden', 'blob_12', 'v0.4')}
    delta(rows['blob_12'], rows['v0.4'])

if __name__ == '__main__':
    main()
