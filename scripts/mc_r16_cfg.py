#!/usr/bin/env python3
# R16 — full static CFG reconstruction + runtime mpc cross-check.
# Closes R10's gap ("static reach from 0x0 = 391/3992, indirect dispatch unmodeled")
# and REFUTES its entry picture: boot-flow reachability alone (branches + WAIT-resume
# + RTI-fallthrough) reaches 375/4096 blob_12 words and MISSES 36/40 observed mpc.
#
# Edge model (validated against 40 distinct runtime mpc values from 2249 board samples):
#   - branch: op30 (cc=0 flag-cond) / op31 (cc=7 uncond); disp = bits 18:6, 13-bit
#     signed, WORD units, target = pc + disp                                    [R10]
#   - op30 -> {pc+disp, pc+1}; op31 -> {pc+disp}
#   - SPIN-EXIT (NEW, R16): op31 with disp<=0 (self/backward = spin loop) ALSO -> pc+1:
#     the core is interrupted mid-spin and RTI resumes past the branch. Explains
#     33/40 observed values incl. every hot region; WAIT-only parks explain 4/40.
#   - WAIT -> pc+1 (vector-handler resume falls back through the WAIT)      [R10/R14]
#   - RTI -> pc+1 fall-through (boot skeleton continues into the vector table)
#   - roots: {0x0}
# Residue: 7 observed values sit only at FORWARD-jump fall-throughs (roots 0x170,
# 0x1ac, 0x3e7, 0x780) = call/return (MSP stack emulation per R14) or runtime
# MINT_VEC_BASE re-arm entry — unresolved offline, H14 discriminates.
#
# ISA gate re-run first (critical rule): top4==0 on every word of every image.
import struct, re, os, glob, collections

IMAGES = {
    "golden":  "/home/qvy/Code/amrisc-re/gxl_hevc.bin",
    "blob_12": "/home/qvy/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin",
    "v0.4":    "/home/qvy/Code/meson-vdec-hevc/fw/gxl_hevc_v0.4_2025.bin",
}
EXTENT = {"golden": 4096, "blob_12": 4096, "v0.4": 0x10d7}
WAIT = 0x0cc00000
RTI  = 0x00400000

def load(path):
    fw = open(path, "rb").read()
    return [struct.unpack_from("<I", fw, i)[0] for i in range(0, len(fw), 4)]

def isa_gate(words, name):
    bad = sum(1 for w in words if (w >> 28) != 0)
    print(f"ISA gate {name}: {len(words)} words, top4!=0 violations = {bad}")
    assert bad == 0, f"ISA gate FAILED for {name}"

def succs(words, pc, n, spin=True):
    w = words[pc] & 0x0fffffff
    op = (w >> 22) & 0x3f
    if w == RTI:
        return [pc + 1] if pc + 1 < n else []
    if op in (0x30, 0x31):
        d = (w >> 6) & 0x1fff
        if d & 0x1000: d -= 0x2000
        t = pc + d
        e = [t] if 0 <= t < n else []
        if op == 0x30 or (spin and d <= 0):
            if pc + 1 < n: e.append(pc + 1)
        return e
    return [pc + 1] if pc + 1 < n else []

def reach(words, n, roots=(0,), **kw):
    seen, stack = set(), [r for r in roots if 0 <= r < n]
    while stack:
        pc = stack.pop()
        if pc in seen: continue
        seen.add(pc)
        stack.extend(s for s in succs(words, pc, n, **kw) if s not in seen)
    return seen

def runs(pcs, n):
    out, start = [], None
    for pc in range(n + 1):
        dead = pc < n and pc in pcs
        if dead and start is None: start = pc
        if not dead and start is not None:
            out.append((start, pc - start)); start = None
    return out

LOGDIRS = [os.path.expanduser(p) for p in
           ("~/hevc-runs", "~/hevc-unattended", "~/Code/meson-vdec-hevc/testdata",
            "~/.hermes/cache/scratch/hevc-re", "~/.hermes/cache/scratch/hevc-t69",
            "~/work-journals")]
def mine():
    mpc, pcs = collections.Counter(), collections.Counter()
    nfiles = 0
    for d in LOGDIRS:
        for f in glob.glob(os.path.join(d, "**"), recursive=True):
            if not os.path.isfile(f): continue
            try: txt = open(f, errors="ignore").read()
            except Exception: continue
            a = re.findall(r"mpc=([0-9a-f]{4,5})", txt)
            if a:
                nfiles += 1; mpc.update(int(x, 16) for x in a)
            pcs.update(re.findall(r"pcst=([0-9a-f]{8})", txt))
    return mpc, pcs, nfiles

ANCHORS = [
    ((0x00, 0x25), "boot preamble + vector table"),
    ((0x26, 0x27), "idle park WAIT pair"),
    ((0x28, 0x61), "phase-1 dispatch (LD DEC_STATUS@0x2f)"),
    ((0x62, 0xf6), "phase-2 dispatch head + arms"),
    ((0x12f, 0x12f), "CMD_FETCH site1"),
    ((0x160, 0x1f0), "cmd-poll / engine-status staging (0x1db cluster)"),
    ((0x266, 0x266), "idle head (op2-zero)"),
    ((0x2e5, 0x2e5), "CMD_FETCH site2"),
    ((0x3e7, 0x3f3), "idle-poll hot spin (0x3ef cluster)"),
    ((0x3f5, 0x418), "MEM shuttle cluster (R15 RPM path)"),
    ((0x5e2, 0x6b0), "done-path LMEM dump handler (0 runtime hits per R11)"),
    ((0x6e8, 0x701), "VLD shift-refill WAIT window (wall park)"),
    ((0x712, 0x728), "handler D re-poll"),
    ((0x72a, 0x74a), "vector entry0 service dispatch"),
    ((0x74b, 0x780), "service handlers (0x76x/0x77x)"),
    ((0x906, 0x956), "DEC_IDLE/starve region"),
    ((0xf2f, 0xf33), "decode-done poll segment"),
    ((0xf48, 0xf49), "MINT_VEC_BASE re-arm"),
]
def classify(pc):
    for (lo, hi), name in ANCHORS:
        if lo <= pc <= hi: return name
    return "other"

def main():
    print("== R16: static CFG reconstruction + runtime mpc cross-check ==\n")
    words = {k: load(v) for k, v in IMAGES.items()}
    for k, w in words.items(): isa_gate(w, k)
    print()

    R_nospin = {k: reach(w, EXTENT[k], spin=False) for k, w in words.items()}
    R = {k: reach(w, EXTENT[k]) for k, w in words.items()}
    for k in IMAGES:
        n = EXTENT[k]
        print(f"{k}: boot-only reach {len(R_nospin[k])}/{n} -> spin-model reach {len(R[k])}/{n}")

    mpc, pcs, nfiles = mine()
    obs = sorted(mpc)
    print(f"\nmpc corpus: {sum(mpc.values())} samples, {len(obs)} distinct, {nfiles} files")
    for label, RS in (("boot-only", R_nospin), ("spin-model", R)):
        miss = [p for p in obs if p not in RS["blob_12"]]
        print(f"  {label:11s}: {len(obs)-len(miss)}/{len(obs)} observed mpc reachable"
              + ("" if not miss else f"; misses: " + ", ".join(f"{p:#05x}" for p in miss)))

    print("\nobserved mpc by region (count-weighted):")
    byreg = collections.Counter()
    for p, c in mpc.items(): byreg[classify(p)] += c
    for reg, c in byreg.most_common(): print(f"  {c:6d}  {reg}")

    # spin-loop inventory (blob_12): backward/self op31 = park sites
    w12 = words["blob_12"]
    def bdisp(w):
        d = (w >> 6) & 0x1fff
        return d - 0x2000 if d & 0x1000 else d
    spins = [pc for pc in range(EXTENT["blob_12"])
             if ((w12[pc] & 0x0fffffff) >> 22) == 0x31 and (w12[pc] & 0x0fffffff) != RTI
             and bdisp(w12[pc] & 0x0fffffff) <= 0]
    obs_in_spins = [hex(p) for p in obs if p in spins]
    print(f"\nblob_12 spin-exit sites (op31 d<=0): {len(spins)}; observed mpc ON a spin site: {obs_in_spins}")

    # R11 re-check: dump-handler window now statically reachable?
    dump = set(range(0x5e2, 0x6b1))
    print(f"R11 dump-handler window 0x5e2-0x6b0: statically reachable under spin model = "
          f"{len(dump & R['blob_12'])}/{len(dump)} words (runtime hits still ZERO per R11 "
          f"=> entry-condition-gated, not reachability-gated)")

    # dead inventory under spin model
    dead = set(range(EXTENT["blob_12"])) - R["blob_12"]
    rr = runs(dead, EXTENT["blob_12"])
    print(f"\nblob_12 dead under spin model: {len(dead)} words in {len(rr)} runs; top runs:")
    for s, l in sorted(rr, key=lambda x: -x[1])[:10]:
        print(f"  {s:#05x}..{s+l-1:#05x} len {l:4d}  {classify(s)}")

    # v0.4 delta
    d_new = R["v0.4"] - R["blob_12"]
    print(f"\nv0.4 spin-model reach {len(R['v0.4'])}/{EXTENT['v0.4']} (+{len(d_new)} vs blob_12 set-diff)")
    for s, l in sorted(runs(d_new, EXTENT["v0.4"]), key=lambda x: -x[1])[:10]:
        print(f"  v0.4-new run {s:#05x}..{s+l-1:#05x} len {l}")

    # pcst substate table (R15 residue)
    CMD = [0x0401,0x8401,0x0800,0x0402,0x9002,0x1423,0x8CC3,0x1423,0x8804,0x9825,
           0x0800,0x04FE,0x8406,0x8411,0x1800,0x8408,0x8409,0x8C2A,0x9C2B,0x1C00,
           0x840F,0x8407,0x8000,0x8408,0x2000,0xA800,0x8410,0x04DE,0x840C,0x840D,
           0xAC00,0xA000,0x08C0,0x08E0,0xA40E,0xFC00,0x7C00]
    print("\npcst substate observations (lo-16) per cmd idx:")
    for v, c in pcs.most_common():
        hi, lo = int(v[:4], 16), int(v[4:], 16)
        idx = CMD.index(hi) if hi in CMD else None
        if idx is None:
            base = hi & 0xFC00
            cands = [i for i, x in enumerate(CMD) if (x & 0xFC00) == base and (x >> 10 & 3) == (hi >> 10 & 3)]
            idx = cands[0] if len(cands) == 1 else None
        print(f"  {v} x{c}: idx={idx} cmd={hi:#06x} substate={lo:#06x}"
              + ("" if idx is not None and CMD[idx] == hi else " (arg-live)"))

if __name__ == "__main__":
    main()
