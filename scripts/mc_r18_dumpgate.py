#!/usr/bin/env python3
# R18 — dump-handler entry condition + op30 branch polarity resolution.
# Closes R11 §7 residue ("bif (op30) condition polarity still unresolved") and
# R16's "dump window entry-CONDITION-gated (0xfd1), not reach-gated — chase it".
#
# Method (all offline, no board):
#  1. ISA gate (top4==0 x3) — critical rule, re-run before any disasm.
#  2. Locate the dump-handler window in every image (blob_12 0x5e2-0x6b0;
#     v0.4 = +0xa22 relocate; golden located via the LI-0x1000+WAIT preamble
#     fingerprint shared with blob_12 0x686/0x687).
#  3. Census every op30 whose target lands in the window = dump ENTRY ARMS.
#  4. For each arm, back-track the flag-setter chain (op20 bit-test / op11
#     byte-test / op29 compare) and the dataflow of the tested register.
#  5. Polarity anchors:
#     A1 vector entry0: op20 test LMEM[0x60] b7 -> op30 -> service 0x738.
#        LMEM[0x60] = cached DEC_STATUS (STORE at dispatch head 0x62);
#        host command byte bit7 set ONLY for 0xf0/0xf1/0xff (DISCARD/ACTION_DONE
#        per vh265.c + our codec_hevc.c) — both classes are LIVE in our
#        protocol, so entry0 liveness alone does NOT discriminate; the
#        discriminator is WHICH handler 0x738 feeds (see A2).
#     A2 service body: what 0x738 does with the command (ff/discard vs parse).
#     A3 spin-exit consistency: backward op30 poll loops observed at the wall.
#  6. LMEM cell traffic census: who LOADs/STOREs/tests cells 0x60/0x86/0x87/0x67
#     — names the dump gate's writer; if no mcu store exists, the cell value is
#     DMEM-image-borne (host workspace) or flag-op-written (op2a-class staging).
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

W = {k: load(v) for k, v in IMAGES.items()}
def f28(w): return w & 0x0fffffff
def fields(w):
    w = f28(w); return (w >> 22) & 0x3f, (w >> 9) & 0x1fff, (w >> 5) & 0xf, w & 0x1f
def bdisp(w):
    d = (f28(w) >> 6) & 0x1fff
    return d - 0x2000 if d & 0x1000 else d

def isa_gate():
    for k, ws in W.items():
        bad = sum(1 for w in ws if (w >> 28) != 0)
        print(f"ISA gate {k}: {len(ws)} words, top4!=0 violations = {bad}")
        assert bad == 0, f"ISA gate FAILED for {k}"

def show(name, lo, hi, note=""):
    print(f"--- {name} {lo:#05x}..{hi:#05x} {note} ---")
    for i in range(lo, hi):
        w = W[name][i]; op, A, B, r = fields(w)
        extra = f"  -> {i + bdisp(w):#06x}" if op in (0x30, 0x31) else ""
        print(f"{i:#05x}: op{op:02x} A={A:#05x} B={B:x} r={r:<2d}{extra}")

def dump_arms(k, lo, hi):
    """op30 sites whose target lands inside [lo,hi] (the dump window)."""
    out = []
    for i in range(EXTENT[k]):
        op, A, B, r = fields(W[k][i])
        if op == 0x30:
            t = i + bdisp(W[k][i])
            if lo <= t <= hi:
                out.append((i, t))
    return out

def flag_chain(k, br_pc, depth=6):
    """Back-track from an op30: nearest preceding flag-setters (ops that are
    not nop/branch/wait), recording (pc, op, A, B, r)."""
    chain, i = [], br_pc - 1
    while i >= 0 and len(chain) < depth:
        op, A, B, r = fields(W[k][i])
        if op not in (0x00, 0x30, 0x31, 0x33):
            chain.append((i, op, A, B, r))
        i -= 1
    return chain

def reg_writers(k, reg, before_pc, window=40):
    """ops writing `reg` in the preceding `window` words (op18 LOAD r=dst,
    op1a LI r=dst, op20 test r=dst per A2 convention — flag-op destination)."""
    out = []
    for i in range(max(0, before_pc - window), before_pc):
        op, A, B, r = fields(W[k][i])
        if r == reg and op in (0x18, 0x1a, 0x20, 0x11, 0x10, 0x1e, 0x1f, 0x0e, 0x08):
            out.append((i, op, A, B))
    return out

LOGDIRS = [os.path.expanduser(p) for p in
           ("~/hevc-runs", "~/hevc-unattended", "~/Code/meson-vdec-hevc/testdata",
            "~/.hermes/cache/scratch/hevc-re", "~/.hermes/cache/scratch/hevc-t69",
            "~/work-journals")]
def mine_mpc():
    mpc = collections.Counter()
    for d in LOGDIRS:
        for f in glob.glob(os.path.join(d, "**"), recursive=True):
            if not os.path.isfile(f): continue
            try: txt = open(f, errors="ignore").read()
            except Exception: continue
            mpc.update(int(x, 16) for x in re.findall(r"mpc=([0-9a-f]{4,5})", txt))
    return mpc

def main():
    print("== R18: dump-handler entry condition + op30 polarity ==\n")
    isa_gate(); print()

    # --- dump windows: blob_12 0x5e2-0x6b0 (R11); v0.4 = +0xa22; golden via
    #     LI-0x1000+WAIT preamble fingerprint.
    WIN = {"blob_12": (0x5e2, 0x6b0), "v0.4": (0x1004, 0x10d2)}
    # golden: find the preamble fingerprint (op1a A=0x1000 within 4 of a WAIT)
    gold_pre = []
    for i in range(EXTENT["golden"]):
        op, A, B, r = fields(W["golden"][i])
        if op == 0x33 and A == 0:
            for j in range(max(0, i - 4), i):
                oj, Aj, _, _ = fields(W["golden"][j])
                if oj == 0x1a and Aj == 0x1000:
                    gold_pre.append((j, i))
    print(f"golden LI-0x1000+WAIT preambles: {[(hex(a), hex(b)) for a, b in gold_pre]}")
    # golden dump window: from first preamble head back to its handler start
    # (mirror blob_12 geometry: preamble 0x686 sits 0xa4 after window start 0x5e2)
    if gold_pre:
        g0 = gold_pre[0][0] - 0xa4
        WIN["golden"] = (g0, gold_pre[-1][1] + 0x20)
        print(f"golden dump window (estimated by geometry): {WIN['golden'][0]:#05x}-{WIN['golden'][1]:#05x}")

    for k in ("golden", "blob_12", "v0.4"):
        arms = dump_arms(k, *WIN[k])
        print(f"\n{k}: dump ENTRY ARMS (op30 -> window): " +
              ", ".join(f"{a:#05x}->{t:#05x}" for a, t in arms))
        for a, t in arms:
            ch = flag_chain(k, a, depth=3)
            print(f"  arm {a:#05x}: flag chain back: " +
                  " | ".join(f"{p:#05x} op{op:02x} A={A:#05x} B={B:x} r={r}" for p, op, A, B, r in ch))

    # --- polarity anchor A1/A2: entry0 guard + what the service does
    print("\n== anchor: vector entry0 guard + service head ==")
    E0 = {"golden": (0x0a, 0x0b, 0x75f), "blob_12": (0x0a, 0x0b, 0x738), "v0.4": (0x4a, 0x4b, 0x72a)}
    for k, (tp, bp, svc) in E0.items():
        show(k, tp, bp + 1, "entry0 guard")
        show(k, svc, svc + 12, "entry0 service head")

    # --- LMEM cell traffic census
    print("\n== LMEM cell traffic (op18=LOAD op19=STORE op20=TEST op1a=LI) ==")
    for k in ("golden", "blob_12", "v0.4"):
        print(f"--- {k} ---")
        for cell in (0x60, 0x86, 0x87, 0x67, 0x69, 0x6b, 0x6c, 0x7e, 0x7f):
            ld = [i for i in range(EXTENT[k]) if fields(W[k][i])[0] == 0x18 and fields(W[k][i])[1] == cell]
            st = [i for i in range(EXTENT[k]) if fields(W[k][i])[0] == 0x19 and fields(W[k][i])[1] == cell]
            ts = [i for i in range(EXTENT[k]) if fields(W[k][i])[0] == 0x20 and fields(W[k][i])[1] == cell]
            print(f"  [{cell:#04x}] LOADx{len(ld)} {[hex(x) for x in ld[:8]]} "
                  f"STOREx{len(st)} {[hex(x) for x in st[:8]]} TESTx{len(ts)} {[hex(x) for x in ts[:8]]}")

    # --- main-arm dataflow: r8 writers before the guard
    print("\n== main dump arm r8 dataflow ==")
    for k, g in (("blob_12", 0xf2a), ("v0.4", 0xfd0)):
        ws = reg_writers(k, 8, g + 1, window=20)
        print(f"{k} guard@{g:#05x}: r8 writers behind: " +
              " | ".join(f"{p:#05x} op{op:02x} A={A:#05x} B={B:x}" for p, op, A, B in ws))

    # --- runtime cross-check: mpc hits in guard blocks / arms / windows
    mpc = mine_mpc()
    print(f"\nmpc corpus: {sum(mpc.values())} samples, {len(mpc)} distinct")
    checks = {
        "blob_12 done-guard block 0xf17-0xf2b": ("blob_12", 0xf17, 0xf2b),
        "blob_12 dump window 0x5e2-0x6b0":      ("blob_12", 0x5e2, 0x6b0),
        "blob_12 entry0 svc 0x738-0x74a":       ("blob_12", 0x738, 0x74a),
        "blob_12 arm 0x64 block 0x28-0x66":     ("blob_12", 0x28, 0x66),
    }
    for name, (k, lo, hi) in checks.items():
        hits = {p: c for p, c in mpc.items() if lo <= p <= hi}
        print(f"  {name}: {sum(hits.values())} hits " +
              (f"top: {sorted(hits.items(), key=lambda x: -x[1])[:6]}" if hits else ""))

    # --- backward-op30 poll inventory (polarity A3): conditional branches with
    #     disp<=0 = poll loops; their fall-through vs taken targets vs runtime.
    print("\n== backward/self op30 (conditional poll) sites ==")
    for k in ("golden", "blob_12", "v0.4"):
        pol = []
        for i in range(EXTENT[k]):
            op, A, B, r = fields(W[k][i])
            if op == 0x30 and bdisp(W[k][i]) <= 0:
                pol.append((i, i + bdisp(W[k][i])))
        obs = [(a, t) for a, t in pol if a in mpc or (a + 1) in mpc]
        print(f"  {k}: {len(pol)} backward-op30; on-branch/next observed: " +
              ", ".join(f"{a:#05x}->{t:#05x}" for a, t in obs[:12]))

if __name__ == "__main__":
    main()
