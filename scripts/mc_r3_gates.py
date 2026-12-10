#!/usr/bin/env python3
# R3 — vdone-without-output gate analysis for gxl_hevc mcu blob.
# Builds on the validated ISA model (docs/re-mcu-regwrites.md §1):
#   28-bit instrs op[27:22] A[21:9] B[8:5] r[4:0]; imm16=(w>>6)&0xffff = byte operand.
#   Loads ops 0x18/0x19 (bit15 clear, addr=imm16); MMIO stores ops 0x24-0x2f bit15 set.
#   LI op 0x1a (value=A). wait = word 0x0cc00000. Branch ops 0x30/0x31,
#   disp = (w>>6)&0x1fff 13-bit signed (cyrozap model). op 0x33 = return.
# Usage: mc_r3_gates.py <blob.bin> [window_lo window_hi ...]   (hex word idx)
# With no windows: prints CFG summary — per-segment echo values, branch edges,
# and backward reachability into the decode-completion cluster.
import struct, sys, collections

path = sys.argv[1]
fw = open(path, "rb").read()[:16384]
words = [struct.unpack_from("<I", fw, i)[0] & 0x0fffffff for i in range(0, len(fw), 4)]
N = len(words)

def fields(w): return (w >> 22) & 0x3f, (w >> 9) & 0x1fff, (w >> 5) & 0xf, w & 0x1f

# register naming from mainline + vendor headers
import re, os
byname = {}
for f in [os.path.join(os.path.dirname(__file__), "..", "hevc_regs.h"),
          os.path.expanduser("~/.hermes/cache/scratch/r2/h1")]:
    try: txt = open(f).read()
    except OSError: continue
    for n, v in re.findall(r"#define\s+(\w+)\s+(0x[0-9a-fA-F]+)\b", txt):
        w = int(v, 16)
        b = w * 4 if 0x3000 <= w < 0x4000 else (w if w >= 0xc000 else None)
        if b: byname.setdefault(b, n)

def rname(off):
    a = 0xc000 + off
    n = byname.get(a)
    if n: return n.replace("HEVC_ASSIST_", "").replace("HEVC_", "")
    if 0xc500 <= a <= 0xc7fc or 0xca00 <= a <= 0xcbfc or 0xcf00 <= a <= 0xcffc:
        return f"PRIV_{a:04x}"
    if 0xc200 <= a <= 0xc2fc: return f"GAP_{a:04x}"
    return f"R_{a:04x}"

def dis(i):
    w = words[i]; op, A, B, r = fields(w); imm = (w >> 6) & 0xffff
    if w == 0: return "nop"
    if w == 0x0cc00000: return "WAIT"
    if op in (0x30, 0x31):
        t = (w >> 6) & 0x1fff
        if t & 0x1000: t = -(0x1fff - t + 1)
        return f"br{op&1} {i+t:#x}" + (" [self]" if t == 0 else "")
    if op == 0x33: return f"rti"
    if op == 0x1a: return f"LI r{r},{A:#x}"
    if op in (0x18, 0x19, 0x1f, 0x20):
        kind = {0x18: "ld", 0x19: "ld", 0x1f: "ld?", 0x20: "ld?"}[op]
        if not imm & 0x8000 and imm >= 0x300 and (imm & 3) == 0:
            return f"{kind} r{r},[{rname(imm)}]"
        if not imm & 0x8000 and imm < 0x300:
            return f"{kind} r{r},[dm {imm:#x}]"
        return f"{kind} r{r},imm{imm:#x}"
    if op in range(0x24, 0x30):
        if imm & 0x8000 and (imm & 3) == 0:
            return f"st{op&0xf} [{rname(imm & 0x7fff)}],r{r}"
        if not imm & 0x8000 and imm < 0x300:
            return f"st{op&0xf} [dm {imm:#x}],r{r}"
        return f"st?/alu{op:#x} imm{imm:#x} r{r}"
    return f"op{op:#02x} A{A:#x} B{B:x} r{r} imm{imm:#x}"

# segments: boundaries = waits + branch targets
waits = [i for i, w in enumerate(words) if w == 0x0cc00000]
targets = set()
for i, w in enumerate(words):
    op = (w >> 22) & 0x3f
    if op in (0x30, 0x31):
        t = (w >> 6) & 0x1fff
        if t & 0x1000: t = -(0x1fff - t + 1)
        if 0 <= i + t < N: targets.add(i + t)
bounds = sorted(set(waits) | targets); bset = set(bounds)
def seg_of(i):
    h = 0
    for b in bounds:
        if b <= i: h = b
        else: break
    return h

# per-segment: echo values (LI->SCRATCH_0 store, reset only at waits), edges, loads
seg_code = collections.defaultdict(list)
for i, w in enumerate(words): seg_code[seg_of(i)].append(i)
seg_echo, seg_edges, seg_loads = {}, {}, {}
for sg in sorted(seg_code):
    regval = {}; echos = []; edges = set(); loads = []
    for i in seg_code[sg]:
        w = words[i]; op, A, B, r = fields(w); imm = (w >> 6) & 0xffff
        if op == 0x1a: regval[r] = A
        elif op in (0x18, 0x19) and not imm & 0x8000 and imm >= 0x300:
            loads.append(rname(imm)); regval[r] = None
        elif op in range(0x24, 0x30) and imm & 0x8000 and (imm & 0x7fff) == 0x300:
            v = regval.get(r)
            echos.append(v if isinstance(v, int) else "?")
        if op in (0x30, 0x31):
            t = (w >> 6) & 0x1fff
            if t & 0x1000: t = -(0x1fff - t + 1)
            edges.add(i + t)
        if w == 0x0cc00000: regval = {}
    seg_echo[sg] = echos; seg_edges[sg] = edges; seg_loads[sg] = sorted(set(loads))

# CFG at segment level: next segment + branch targets
seglist = sorted(seg_code)
nxt = {sg: None for sg in seglist}
for k, sg in enumerate(seglist):
    last = seg_code[sg][-1]
    # fallthrough = instruction after segment's last, unless last is branch/rti
    w = words[last]; op = (w >> 22) & 0x3f
    if op not in (0x30, 0x31, 0x33) and last + 1 < N and k + 1 < len(seglist):
        nxt[sg] = seglist[k + 1]
succ = {sg: ({nxt[sg]} if nxt[sg] is not None else set()) | {seg_of(t) for t in seg_edges[sg] if 0 <= t < N} for sg in seglist}
pred = collections.defaultdict(set)
for sg, ss in succ.items():
    for d in ss: pred[d].add(sg)

COMPLETION = [sg for sg in seglist if sg in (0x16e, 0xd17, 0xf3a)]
# backward reachability from completion segments
reach = set(); stack = list(COMPLETION)
while stack:
    s = stack.pop()
    if s in reach: continue
    reach.add(s); stack.extend(pred[s])

mode = " ".join(sys.argv[2:])
if len(sys.argv) > 2:
    args = sys.argv[2:]
    for k in range(0, len(args) - 1, 2):
        lo, hi = int(args[k], 16), int(args[k + 1], 16)
        print(f"===== window {lo:#x}..{hi:#x} =====")
        for sg in seglist:
            if lo <= sg <= hi:
                tag = ""
                if seg_echo[sg]: tag += f"  ECHO{seg_echo[sg]}"
                if sg in reach: tag += "  <R3-reachable>"
                print(f"-- seg {sg:#05x} preds={sorted(p for p in pred[sg])}{tag}")
                for i in seg_code[sg]:
                    print(f"   {i:#05x}: {words[i]:08x}  {dis(i)}")
else:
    print(f"segments={len(seglist)} completion={COMPLETION}")
    print(f"backward-reachable set ({len(reach)}): {sorted(reach)}")
    print("\nsegments that ECHO and are NOT backward-reachable from completion (dead echoes?):")
    for sg in seglist:
        if seg_echo[sg] and sg not in reach:
            print(f"  {sg:#05x} echo={seg_echo[sg]} loads={seg_loads[sg]}")
    print("\ngate segments (on a path INTO a completion seg; branch out or read a gate reg):")
    for sg in sorted(reach):
        into = [d for d in succ[sg] if d in reach and d in COMPLETION]
        if into:
            print(f"  {sg:#05x} -> {into} echo={seg_echo[sg]} reads={seg_loads[sg]}")
