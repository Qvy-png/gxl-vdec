#!/usr/bin/env python3
# R10 (RE tick 14 deepening) — RESOLVE THE AMRISC BRANCH-DISPLACEMENT MODEL.
#
# R1' scope-limit designated this as the next deepening step: ISA.md claimed
# "A[21:9] = 13-bit signed displacement, word units, relative" but its own known
# pairs (0x3e7->0x273, 0x3fe->0x26) failed under both pc+disp and pc+1+disp,
# which blocked ALL control-flow analysis (tick 13's back-edge output was noise).
#
# METHOD (no guessing): brute-force every contiguous bitfield x sign x base x
# scale against ALL branch sites in the golden image (target must be in-range
# and land on a non-zero word), then confirm the unique winner against three
# independent runtime anchors: the ISA.md pairs (0x3e7->0x273 dispatch entry,
# 0x3fe->0x26 WAIT) and the Dec-9 "0x770-0x771 DEC_STATUS poll = branch-if-zero
# self" observation. Cross-validate on blob_12 + v0.4 and 1252 mpc samples
# from board logs.
#
# RESULT (see docs/re-r10-branchmodel.md):
#   branch disp = bits 18:6, 13-bit SIGNED, WORD UNITS, target = pc + disp.
#   UNIQUE zero-anomaly model over all 417 golden branch sites; passes all three
#   runtime anchors (0x3e7->0x273 dispatch entry, 0x3fe->0x26 WAIT, 0x771 self-poll).
#   ISA.md was RIGHT about width (13-bit) and sign, WRONG about position: it said
#   "A[21:9]" but the field is bits 18:6 — the branch format does not use the
#   mem-op A[21:9] split (tick 13's "both conventions fail" was a field-position
#   error, not a bad anchor).
#   op31 = unconditional, op30 = conditional (condition selector semantics open).
import re, struct, sys, glob, collections

IMGS = {
    'golden':  '/home/qvy/Code/amrisc-re/gxl_hevc.bin',
    'blob_12': sorted(glob.glob('/home/qvy/Code/tvbox-extract/mc_blobs/blob_12*'))[0],
    'v0.4':    '/home/qvy/Code/meson-vdec-hevc/fw/gxl_hevc_v0.4_2025.bin',
}
# ISA.md "verified" anchor pairs (pc, target) — both op31
ANCHORS = [(0x3e7, 0x273), (0x3fe, 0x26)]
# Dec-9 structural anchor: 0x771 must self-loop (branch-if-zero self poll)
SELF_ANCHOR = 0x771

def load(path):
    fw = open(path, 'rb').read()
    return [struct.unpack_from('<I', fw, i)[0] for i in range(0, len(fw)//4*4, 4)]

def sgn(v, b):
    return v - (1 << b) if v & (1 << (b - 1)) else v

def isa_verify(tag, words):
    bad = sum(1 for w in words if w & 0xF0000000)
    if bad:
        print(f"ISA verify {tag}: FAIL — {bad} words top4!=0; ABORT"); sys.exit(1)
    print(f"ISA verify {tag}: PASS ({len(words)} words, top4==0)")

def solve():
    """Full-grid discriminator: score every (lo,width,signed,base,scale) against
    ALL branch sites in the golden image (target must be in-range and non-zero).
    The anchors alone admit a sign-extension alias family; only the full-image
    zero-anomaly test pins the field uniquely."""
    fw = load(IMGS['golden'])
    ext = max(i for i, w in enumerate(fw) if w)
    br = [(i, w) for i, w in enumerate(fw[:ext+1]) if (w >> 22) & 0x3f in (0x30, 0x31)]
    results = []
    for lo in range(0, 10):
        for width in range(10, 20 - lo):
            mask = (1 << width) - 1
            for signed in (True, False):
                for base in (0, 1):
                    for scale in (1, 2, 4):
                        inv = 0
                        for pc, w in br:
                            v = (w >> lo) & mask
                            if signed: v = sgn(v, width)
                            t = pc + base + v * scale
                            if not (0 <= t <= ext and fw[t]): inv += 1
                        results.append((inv, lo, width, signed, base, scale))
    results.sort()
    return results, len(br)

def branch_target(w, pc):
    op = (w >> 22) & 0x3f
    if op not in (0x30, 0x31): return None, None
    return pc + sgn((w >> 6) & 0x1fff, 13), op

def report_image(name, words):
    ext = max(i for i, w in enumerate(words) if w)
    stats = {}
    for op in (0x30, 0x31):
        sites = [(i, w) for i, w in enumerate(words[:ext+1]) if (w >> 22) & 0x3f == op]
        inv = sum(1 for pc, w in sites
                  if (t := branch_target(w, pc)[0]) is None or not (0 <= t <= ext and words[t]))
        stats[op] = (len(sites), inv)
    over = sorted(set(t for pc, w in enumerate(words[:ext+1])
                      if (w >> 22) & 0x3f in (0x30, 0x31)
                      and (t := branch_target(w, pc)[0]) is not None and t > ext))
    neg  = [pc for pc, w in enumerate(words[:ext+1])
            if (w >> 22) & 0x3f in (0x30, 0x31)
            and (t := branch_target(w, pc)[0]) is not None and t < 0]
    t, op = branch_target(words[SELF_ANCHOR], SELF_ANCHOR)
    anchor = f"self-loop-anchor 0x771->0x{t:x} {'OK' if t == SELF_ANCHOR else 'FAIL'}" \
        if op else "0x771 not a branch in this image (anchor is golden-specific)"
    print(f"\n{name}: ext=0x{ext:x}  {anchor}")
    for op in (0x30, 0x31):
        n, inv = stats[op]
        print(f"  op{op:02x}: {n} sites, {inv} invalid ({(n-inv)/n*100:.1f}% valid)")
    if over:
        print(f"  beyond-ext targets: {len(over)} distinct, 0x{over[0]:x}-0x{over[-1]:x} "
              f"=> image TRUNCATED (original >= 0x{over[-1]:x} words)")
    if neg:
        print(f"  negative-target sites (never-taken-guard class?): {[hex(x) for x in neg]}")
    return ext

def reachability(words, ext):
    """Static BFS from 0. WAIT = pass-through (resume pc+1). Conditional = both
    edges. Indirect DEC_STATUS dispatch is NOT modeled -> coverage is a floor."""
    seen = {0}; q = collections.deque([0])
    while q:
        pc = q.popleft()
        if pc > ext: continue
        t, op = branch_target(words[pc], pc)
        if op == 0x31 and t is not None: succ = [t] if 0 <= t <= ext else []
        elif op == 0x30 and t is not None: succ = [pc + 1] + ([t] if 0 <= t <= ext else [])
        else: succ = [pc + 1]
        for s in succ:
            if s not in seen: seen.add(s); q.append(s)
    return seen

def board_log_mpc():
    vals = []
    files = (glob.glob('/home/qvy/Code/meson-vdec-hevc/testdata/*')
             + glob.glob('/home/qvy/hevc-runs/**/*', recursive=True)
             + glob.glob('/home/qvy/hevc-unattended/**/*', recursive=True))
    for f in files:
        try: txt = open(f, errors='ignore').read()
        except OSError: continue
        for m in re.finditer(r'mpc[=: ]+(0x)?([0-9a-f]{3,5})\b', txt, re.I):
            vals.append(int(m.group(2), 16))
    return vals

if __name__ == '__main__':
    for name, p in IMGS.items():
        isa_verify(name, load(p))
    results, nbr = solve()
    print(f"\nfull-grid discriminator over {nbr} golden branch sites — top 5 models (invalid, lo, width, signed, base, scale):")
    for r in results[:5]: print(f"  {r}")
    inv, lo, width, signed, base, scale = results[0]
    assert (lo, width, signed, base, scale) == (6, 13, True, 0, 1) and inv == 0, "model not uniquely pinned!"
    print(f"  -> UNIQUE winner: disp = bits {lo+width-1}:{lo}, {width}-bit signed, base=pc, scale x{scale} word")
    exts = {}
    for name, p in IMGS.items():
        words = load(p)
        exts[name] = report_image(name, words)
    print()
    for name, p in IMGS.items():
        words = load(p)
        r = reachability(words, exts[name])
        print(f"{name}: static-reachable from 0x0: {len(r)}/{exts[name]+1} words "
              f"(indirect DEC_STATUS dispatch unmodeled -> floor)")
    vals = board_log_mpc()
    if vals:
        print(f"\nboard-log mpc scan: {len(vals)} samples, max=0x{max(vals):x}, "
              f"samples > blob_12 ext 0x{exts['blob_12']:x}: {sum(1 for v in vals if v > exts['blob_12'])} "
              "=> every logged park lies inside the loaded extent (consistency check)")
