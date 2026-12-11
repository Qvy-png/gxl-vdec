#!/usr/bin/env python3
# R17 — call/return model: op34 + MSP semantics to close R16's 7/40 CFG residue.
# VERDICT: there is NO call/return mechanism. The residue = two hardware-vector
# entry heads (0x67 cascade dispatch, 0x111 CMD_FETCH parse service) + two
# branch-squash sites (0x3e6, 0x77f: pending LEVEL IRQ re-fires during a forward
# branch inside a handler; RTI resumes pc+1, branch squashed).
#
# op34 census: shares the branch-disp field position (bits 18:6) with NEGATIVE
# values (-1/-2/-3/-0xc) and sits immediately before WAIT sites -> MSP-relative
# register save/restore (boot op34 A=0 r=1 after LI r1,0x80 = MSP init).
# MSP is NEVER touched via LOAD/STORE (0 hits A=0xc00-0xc03 all images).
#
# Guard-head skeleton (op20 test LMEM[0x60] bit7 r31 — the cmd-echo snapshot
# guard, R14 entry0 pattern) is identical x3 images:
#   golden 0x00a/0x06e/0x11f | blob_12 0x00a/0x067/0x111 | v0.4 0x04a/0x0e0/0x150
#
# Final model (blob_12, 40-distinct observed-mpc corpus, 2249 samples):
#   roots {0x0} + vector heads {0x67, 0x111} + squash {0x3e6, 0x77f}
#   + R16 edges (op30->{t,pc+1}, op31->{t}, spin op31 d<=0 ->+pc+1, WAIT->pc+1,
#   RTI->pc+1)  =>  reach 2870/4096, observed 40/40.
# ISA gate re-run first (critical rule): top4==0 on every word of every image.
import struct, re, os, glob, collections

IMAGES = {
    "golden":  "/home/qvy/Code/amrisc-re/gxl_hevc.bin",
    "blob_12": "/home/qvy/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin",
    "v0.4":    "/home/qvy/Code/meson-vdec-hevc/fw/gxl_hevc_v0.4_2025.bin",
}
EXTENT = {"golden": 4096, "blob_12": 4096, "v0.4": 0x10d7}
GUARD = (0x20 << 22) | (0x60 << 9) | (7 << 5) | 31   # op20 test [0x60] b7 r31
VEC_HEADS = {"golden": (0x0a, 0x6e, 0x11f), "blob_12": (0x0a, 0x67, 0x111), "v0.4": (0x4a, 0xe0, 0x150)}
# squash sites are corpus-derived => blob_12 only (no runtime mpc corpus for golden/v0.4)

def load(path):
    fw = open(path, "rb").read()
    return [struct.unpack_from("<I", fw, i)[0] for i in range(0, len(fw), 4)]

def op(x): return (x >> 22) & 0x3f
def disp(x):
    d = (x >> 6) & 0x1fff
    return d - 0x2000 if d & 0x1000 else d

def isa_gate(words, name):
    bad = sum(1 for w in words if (w >> 28) != 0)
    print(f"ISA gate {name}: {len(words)} words, top4!=0 violations = {bad}")
    assert bad == 0, f"ISA gate FAILED for {name}"

def succs(words, pc, n, squash):
    x = words[pc] & 0x0fffffff
    if x == 0x00400000: return [pc + 1] if pc + 1 < n else []
    o = op(x)
    if o in (0x30, 0x31):
        d = disp(x); t = pc + d
        e = [t] if 0 <= t < n else []
        if o == 0x30 or d <= 0 or pc in squash:
            if pc + 1 < n: e.append(pc + 1)
        return e
    return [pc + 1] if pc + 1 < n else []

def reach(words, n, roots, squash=frozenset()):
    seen, st = list(roots), set(roots)
    while seen:
        pc = seen.pop()
        for s in succs(words, pc, n, squash):
            if s not in st: st.add(s); seen.append(s)
    return st

LOGDIRS = [os.path.expanduser(p) for p in
           ("~/hevc-runs", "~/hevc-unattended", "~/Code/meson-vdec-hevc/testdata",
            "~/.hermes/cache/scratch/hevc-re", "~/.hermes/cache/scratch/hevc-t69",
            "~/work-journals")]
def mine():
    mpc = collections.Counter()
    for d in LOGDIRS:
        for f in glob.glob(os.path.join(d, "**"), recursive=True):
            if not os.path.isfile(f): continue
            try: txt = open(f, errors="ignore").read()
            except Exception: continue
            mpc.update(int(x, 16) for x in re.findall(r"mpc=([0-9a-f]{4,5})", txt))
    return mpc

def main():
    print("== R17: op34/MSP + vector-head/squash model closing R16 residue ==\n")
    words = {k: load(v) for k, v in IMAGES.items()}
    for k, w in words.items(): isa_gate(w, k)

    # op34 census (control-flow? no: all A=0x3ff/0x3fe sites have negative bits-18:6
    # field and sit immediately before WAIT -> MSP-relative save/restore)
    print("\nop34 sites per image (word, imm=bits18:6, r):")
    for k in IMAGES:
        ws, n = words[k], EXTENT[k]
        sites = [pc for pc in range(n) if op(ws[pc] & 0x0fffffff) == 0x34 and ws[pc]]
        print(f"  {k}: {len(sites)} -> " + ", ".join(
            f"{pc:#x}(imm={disp(ws[pc]):+d},r={ws[pc]&0x1f})" for pc in sites))

    # MSP LOAD/STORE census: zero everywhere -> MSP only via op34
    for k in IMAGES:
        ws, n = words[k], EXTENT[k]
        hits = [pc for pc in range(n) if op(ws[pc] & 0x0fffffff) in (0x18, 0x19, 0x1a, 0x1e)
                and 0xc00 <= ((ws[pc] >> 9) & 0x1fff) <= 0xc03]
        print(f"  {k}: LOAD/STORE to MSP byte-window A=0xc00-0xc03: {len(hits)}")

    # guard-head skeleton
    print("\nguard heads (op20 [0x60] b7 r31):")
    for k in IMAGES:
        ws, n = words[k], EXTENT[k]
        gs = [pc for pc in range(n) if (ws[pc] & 0x0fffffff) == GUARD]
        print(f"  {k}: {len(gs)} sites; heads present: "
              + ", ".join(f"{h:#05x}:{'#' if h in gs else '-'}" for h in VEC_HEADS[k]))

    # corpus + model coverage (blob_12 only — corpus is blob_12-era)
    mpc = mine()
    obs = sorted(p for p in mpc if p < 4096)
    w12, n = words["blob_12"], EXTENT["blob_12"]
    models = [
        ("R16 spin only",              {0}, frozenset()),
        ("spin + vec67",               {0, 0x67}, set()),
        ("spin + vec67 + squash3e6",   {0, 0x67}, {0x3e6}),
        ("spin + vec67 + squash3e6,77f", {0, 0x67}, {0x3e6, 0x77f}),
        ("FINAL: vec67+vec111+squash3e6+77f", {0, 0x67, 0x111}, {0x3e6, 0x77f}),
        ("MINIMAL: vec111+squash3e6+77f",     {0, 0x111},        {0x3e6, 0x77f}),
    ]
    print(f"\nobserved mpc corpus: {sum(mpc.values())} samples, {len(obs)} distinct")
    for name, roots, sq in models:
        R = reach(w12, n, roots, sq)
        miss = [p for p in obs if p not in R]
        print(f"  {name:40s}: reach {len(R):4d}/4096  {len(obs)-len(miss)}/{len(obs)}"
              + (f" miss {[hex(m) for m in miss]}" if miss else "  ALL COVERED"))
    # ablation of the final model
    print("\nablation (final model):")
    for drop_r in (0x111,):
        R = reach(w12, n, {0, 0x67, 0x111} - {drop_r}, {0x3e6, 0x77f})
        m2 = [p for p in obs if p not in R]
        print(f"  drop vec head {drop_r:#x}: miss {[hex(x) for x in m2]}")
    for drop_s in (0x3e6, 0x77f):
        R = reach(w12, n, {0, 0x67, 0x111}, {0x3e6, 0x77f} - {drop_s})
        m2 = [p for p in obs if p not in R]
        print(f"  drop squash {drop_s:#x}: miss {[hex(x) for x in m2]}")
    fwd = [pc for pc in range(n) if op(w12[pc] & 0x0fffffff) == 0x31 and disp(w12[pc] & 0x0fffffff) > 0]
    print(f"\nselectivity: {len(fwd)} forward op31 sites exist; model squashes 2, vectors 2 heads.")

if __name__ == "__main__":
    main()
