#!/usr/bin/env python3
# R14 (RE tick 18 deepening) — AMRISC INTERRUPT VECTOR TABLE + MINT_VEC_BASE MODEL.
# R13 opened it ("preamble 0x0b-0x24 = vector table; mcu re-arms MINT_VEC_BASE from
# SCRATCH_I at 0xf48/49; host controls vector base via NAL_SEARCH_CTL — unexplored
# hazard"). This script closes the offline part: names the control block from the
# vendor amrisc_regs.h (word idx x4 = DOS byte offset), auto-detects the vector
# table base per image (boot skeleton anchor), enumerates vector entries + their
# handler targets, censuses ALL AMRISC control-block refs and ALL SCRATCH_I refs
# (read vs write class), and dumps the re-arm context.
#
# Models consumed (all previously validated): R2 imm16 address model
# (imm16=(w>>6)&0xffff, byte addr 0xc000+imm&0x7fff; direction by OPCODE CLASS:
# ops 0x18/0x19/0x1f/0x20 = read, ops 0x24-0x2f = write — bit15 alone is NOT
# the direction flag for 0x24-0x2f, see blob_12 0x9ed SCRATCH_I store),
# R10 branch model (disp=bits18:6 s13 words, target=pc+disp), R12 cc field.
# ISA gate (top4==0) re-verified before any decode, per loop doctrine.
import struct

IMGS = {
    'golden':  '/home/qvy/Code/amrisc-re/gxl_hevc.bin',
    'blob_12': '/home/qvy/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin',
    'v0.4':    '/home/qvy/Code/meson-vdec-hevc/fw/gxl_hevc_v0.4_2025.bin',
}

# vendor drivers/amlogic/amports/arch/regs/amrisc_regs.h — WORD indices into the
# 0xc000 DOS window (byte = 0xc000 + 4*word). Mainline hevc_regs.h names only
# MSP/MPSR/INTR_MSK/INTR_REQ; MINT_VEC_BASE..CPU_TRACE come from the vendor file.
AMR = {
    0x300: 'MSP', 0x301: 'MPSR', 0x302: 'MINT_VEC_BASE', 0x303: 'MCPU_INTR_GRP',
    0x304: 'MCPU_INTR_MSK', 0x305: 'MCPU_INTR_REQ', 0x306: 'MPC_P', 0x307: 'MPC_D',
    0x308: 'MPC_E', 0x309: 'MPC_W', 0x321: 'CPSR', 0x322: 'CINT_VEC_BASE',
    0x326: 'CPC_P', 0x327: 'CPC_D', 0x328: 'CPC_E', 0x329: 'CPC_W',
    0x340: 'IMEM_DMA_CTRL', 0x341: 'IMEM_DMA_ADR', 0x342: 'IMEM_DMA_COUNT',
    0x343: 'WRRSP_IMEM', 0x350: 'LMEM_DMA_CTRL', 0x351: 'LMEM_DMA_ADR',
    0x352: 'LMEM_DMA_COUNT', 0x353: 'WRRSP_LMEM', 0x360: 'MAC_CTRL1',
    0x361: 'ACC0REG1', 0x362: 'ACC1REG1', 0x370: 'MAC_CTRL2', 0x380: 'CPU_TRACE',
}
# imm16 byte-offset -> amrisc name
AMR_BY_IMM = {4 * (w - 0x300): n for w, n in AMR.items()}

SCRATCH_NAMES = {
    0x340: 'SCRATCH_G', 0x344: 'SCRATCH_H', 0x348: 'SCRATCH_I/NAL_SEARCH_CTL',
    0x34c: 'SCRATCH_J',
}

READS = (0x18, 0x19, 0x1f, 0x20)
WRITES = tuple(range(0x24, 0x30))

def load(p):
    raw = open(p, 'rb').read()
    return [struct.unpack_from('<I', raw, i)[0] & 0x0fffffff for i in range(0, len(raw), 4)]

def op(w):  return (w >> 22) & 0x3f
def A(w):   return (w >> 9) & 0x1fff
def B(w):   return (w >> 5) & 0xf
def r(w):   return w & 0x1f
def imm(w): return (w >> 6) & 0xffff
def is_wait(w): return w == 0x0cc00000
def is_rti(w):  return w == 0x00400000
def branch_target(w, pc):
    if op(w) not in (0x30, 0x31): return None
    d = (w >> 6) & 0x1fff
    if d & 0x1000: d -= 0x2000
    return pc + d

def dis(i, w):
    o = op(w)
    if w == 0: return 'nop'
    if is_wait(w): return 'WAIT'
    if is_rti(w): return 'RTI'
    if o in (0x30, 0x31):
        kind = 'b' if o == 0x31 else 'bif'
        return f'{kind}->0x{branch_target(w, i):04x}'
    if o == 0x1a:  # LI: imm is A*8 (data value), NOT an address — no annotation
        return f'op1a LI r{r(w)} <- {A(w):#x}'
    d = 'WR' if o in WRITES else ('RD' if o in READS else '  ')
    a = imm(w) & 0x7fff
    nm = AMR_BY_IMM.get(a) or SCRATCH_NAMES.get(a)
    return f'op{o:02x} {d} [{a:#05x}]' + (f' ;{nm}' if nm else '') + f' r={r(w)}'

def find_table_base(ws):
    """Boot skeleton anchor: op20 test of imm 0x303 (SCRATCH_0 byte3) immediately
    followed by a bif = vector entry0. golden/blob_12 -> 0x0b, v0.4 -> 0x4b."""
    for i in range(0, 0x100):
        if op(ws[i]) == 0x20 and imm(ws[i]) & 0x7fff == 0x303 and op(ws[i+1]) == 0x30:
            return i + 1
    raise RuntimeError('boot skeleton not found')

def vector_entries(ws, base):
    """From entry0 to the first WAIT after base+0x18: every branch/bif is an entry."""
    ents = []
    i = base
    while i < len(ws) and not is_wait(ws[i]):
        t = branch_target(ws[i], i)
        if t is not None:
            kind = 'bif' if op(ws[i]) == 0x30 else 'b'
            # LD immediately before a b = status-read ack entry
            pre = ''
            if op(ws[i-1]) in READS and (imm(ws[i-1]) & 0x7fff) in (0x484, 0x414):
                pre = f'LD[0x{(imm(ws[i-1]) & 0x7fff)+0xc000:04x}]+'
            ents.append((i - base, i, f'{pre}{kind}', t))
        i += 1
    return ents, i  # (entries, WAIT pc)

def main():
    imgs = {}
    print('== 0. ISA gate (critical rule: verify before disassembling) ==')
    for k, p in IMGS.items():
        raw = open(p, 'rb').read()
        bad = sum(1 for i in range(0, len(raw), 4)
                  if (struct.unpack_from('<I', raw, i)[0] >> 28) != 0)
        assert bad == 0, f'{k}: {bad} top4 violations — NOT AMRISC, abort'
        imgs[k] = load(p)
        print(f'  {k}: {len(imgs[k])} words, top4==0 PASS')

    for k, ws in imgs.items():
        base = find_table_base(ws)
        print(f'\n===== {k} =====  vector entry0 @ 0x{base:04x} (table block 0x{base & ~0xf:02x})')
        ents, wait_pc = vector_entries(ws, base)
        print(f'  park pair: WAIT@0x{wait_pc:04x} RTI@0x{wait_pc+1:04x}')
        print('  VECTOR ENTRIES (offset from entry0):')
        for off, pc, kind, t in ents:
            tgt = f'0x{t:04x}'
            note = ''
            if t == pc - off + 0xb or t == base: note = ' (re-test entry0)'
            if kind.startswith('LD'): note = ' (status-read ack)' + note
            if t == base + 0x15: note = ' (loop)'
            print(f'    +{off:#05x} @0x{pc:04x}: {kind} -> {tgt}{note}')
            for j in range(t, min(t + 3, len(ws))):
                print(f'        target: {j:#05x}: {dis(j, ws[j])}')
        print('  AMRISC CONTROL-BLOCK REFS (vendor amrisc_regs.h names):')
        for i, w in enumerate(ws):
            o = op(w)
            if o in READS or o in WRITES:
                a = imm(w) & 0x7fff
                nm = AMR_BY_IMM.get(a)
                if nm:
                    d = 'WR' if o in WRITES else 'RD'
                    print(f'    {i:#06x} {d} {nm:<15} {dis(i, w)}')
        print('  SCRATCH_I/J REFS (direction by opcode class):')
        for i, w in enumerate(ws):
            o = op(w)
            if o in READS or o in WRITES:
                a = imm(w) & 0x7fff
                nm = SCRATCH_NAMES.get(a)
                if nm and 'SCRATCH_I' in nm or (nm and 'SCRATCH_J' in nm):
                    d = 'WR' if o in WRITES else 'RD'
                    print(f'    {i:#06x} {d} {nm:<24} {dis(i, w)}')

    print('\n===== cross-image summary =====')
    for k in imgs:
        base = find_table_base(imgs[k])
        ws = imgs[k]
        rearm = [i for i, w in enumerate(ws)
                 if op(w) in WRITES and (imm(w) & 0x7fff) == 0xc08]
        si_wr = [i for i, w in enumerate(ws)
                 if op(w) in WRITES and (imm(w) & 0x7fff) == 0x348]
        print(f'  {k}: table@0x{base:04x}  MINT_VEC_BASE writes: {[hex(x) for x in rearm]}'
              f'  SCRATCH_I writes: {[hex(x) for x in si_wr]}')

if __name__ == '__main__':
    main()
