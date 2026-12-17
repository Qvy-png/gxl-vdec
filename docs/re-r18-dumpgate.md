# R18 — dump-handler entry condition + op30 polarity audit

Entry 22 (2026-12-11), hevc-re work log. Deepening step (checklist R0–R17 closed),
designated by R11 §7 ("bif polarity open") + R16 ("dump window entry-CONDITION-gated
(0xfd1), not reach-gated — chase it"). ISA gate re-passed (top4==0 ×3) before disasm.
Script: scripts/mc_r18_dumpgate.py. No board state touched.

## 1. Dump entry-arm census (windows: golden 0x5ef–0x6bd, blob_12 0x5e2–0x6b0, v0.4 0x1004–0x10d2)

| image  | arms into dump window |
|--------|------------------------|
| golden | 0x06b→0x6a7, 0x2d4→0x696, 0xe7f→0x6b6, **0xf62→0x5ef** |
| blob_12| 0x064→0x699, 0x2cc→0x689, 0xe48→0x6a8, **0xf2b→0x5e2** |
| v0.4   | 0xe33→0x10ae (resume), **0xfd1→0x1004** (main) |

Golden geometry = blob_12 +0xd (preamble fingerprint `LI 0x1000; WAIT` at
0x693/0x6cd/0xa3d vs 0x686/0x6bf/0xa0a). R11's single-entry picture was for the
overflow window only — blob_12/golden actually have FOUR arms (main + 3 secondary
sub-entries), v0.4 has TWO: the secondary arms (parallel of 0x64/0x2cc/0xe48) are
GONE in v0.4, folded into the reorganized preamble.

## 2. The main guard is byte-parallel in ALL THREE images

```
golden  0xf5f op20 [0x87] b4 → r8 | 0xf60 op31 spin-back | 0xf61 op11 A=9 B=0 r=8 | 0xf62 op30 → dump
blob_12 0xf28 op20 [0x87] b4 → r8 | 0xf29 op31 spin-back | 0xf2a op11 A=9 B=0 r=8 | 0xf2b op30 → dump
v0.4    0xfce op20 [0x87] b4 → r8 | 0xfcf op31 spin-back | 0xfd0 op11 A=9 B=0 r=8 | 0xfd1 op30 → dump
```

The guard sits on the per-frame done path (fall-through 0xf2c-0xf33 is a live hot
region; mpc 0xf30 parks in corpus), is evaluated every frame, and NEVER fires
(0 hits in the window across the 2249-sample corpus — re-confirmed).

**Gate variable = LMEM cell 0x87 bit 4.** Census: [0x87] has LOAD×20, TEST×133,
STORE×3 per image — and all 3 stores are the SAME idiom `op18 [0x87] B=0; op19
[0x87] B=8` (bit0→bit8 latch copy) at blob_12 0x26b/c, 0x272/3, 0xaac/d (idle-head +
DEC_IDLE regions). **No op carrying A=0x87 ever writes bit 4.** The only remaining
writers are block-staging ops (op24/25, A=0x8c1/0x1f09-class encodings — cell-level
attribution unresolved) or the DMEM image loaded at session start.

### CONSEQUENCE — R11 §4 claim CORRECTED
"vendor diagnostic dump the vendor host arms via discipline we don't replicate" is
WRONG in its literal form: **no host DEC_STATUS command reaches the guard cell** —
the dump is armed by mcu-INTERNAL staging state (bit4 of a local flag cell). The
vendor host can only influence it indirectly (workspace/DMEM content, or a service
path that leaves the flag set — error/abort class). The dump is an mcu self-recovery
latch, not a host command.

### Arming latch inside the dump path (all 3 images)
Preamble (blob_12 0x680-0x687 / golden 0x68d-0x694 / v0.4 0x10a2-0x10ac):
reads staging cells [0x1a8]/[0x1a9] (written only in the DEC_IDLE/starve region —
idle-side handoff), **sets [0x67] bit 8** (op19 A=0x67 B=8 — [0x67] = cached
WAIT_FLAG per R6; bit8 of the CACHE = "dump armed" latch), LI 0x1000 (full-LMEM
size), then WAIT (park for LMEM-DMA completion). Sub-entry 0x699/0x6a7 tests
[0x67] b8 back — the latch is self-checked on the resume path. v0.4 delta: its two
preamble cond-exits redirect to the DMA-poll service 0x971 (blob_12: idle region
0x906) and it adds staging `op28 [0x1060] r=21` + `LI 0x1620` — v0.4's dump path is
more tightly integrated with the actual LMEM-DMA wait.

## 3. Secondary-arm guards (blob_12)
- 0x64 (dispatch head): `op19 ST [0x60]←r8 (cache DEC_STATUS); op29 A=0x10a6 r=8;
  op30 → 0x699` — a pattern-match on the cached DEC_STATUS word (op29 operand class
  DRAM-cell vs immediate unresolved offline; if DRAM, the host COULD arm via workspace).
- 0x2cc: after WAIT_FLAG snapshot 0x2c9 ST[0x67] + staging 0x2ca → sub-entry 0x689.
- 0xe48: after `LI r17,0x1000; op1d r17` (dump-size staging!) → sub-entry 0x6a8.

## 4. op30 polarity — still not statically decidable; narrowed + made irrelevant-for-H3
Candidate anchors examined:
- entry0 guard `op20 [0x60] b7 r31; op30 → svc 0x738` (svc LIVE: 9 mpc hits, incl.
  st=05×7 and st=ff×2 co-occurrences) — but [0x60] is a multi-bit status cell
  (bits 0,1,7,8 tested at different sites), NOT the raw command byte, so "bit7 =
  command bit7" was an over-claim; both st classes reach the svc ⇒ no class split.
- boot preamble `op1d r0(=0); op30 → phase-1` — consistent with either polarity.
- backward-op30 poll inventory: 133/139/148 sites; observed-on-branch only
  blob_12 0x74e→0x712 (handler D re-poll), golden 0xf31/0xf33→0x27e — too few to
  discriminate.
Verdict: polarity of op30 (branch-if-set vs branch-if-clear) CANNOT be pinned
offline from shipped images + logs. **It does not block H3**: a v0.4 park at
0x10ac/0x10d6 means the dump path executed regardless of polarity (the park is
INSIDE the dump handler) — the park itself is the signal. H3 note updated.

## 5. H3 / board-queue consequences
1. H3 park-signature logic UNCHANGED but sharpened: mpc 0x10ac/0x10d6 = dump fired =
   v0.4 left [0x87] bit4 set (or cleared, polarity-open) where blob_12 never does =
   genuine staging-state delta, NOT a host-command delta. If it fires, chase v0.4's
   NEW staging ops (0x10a1 op28 r=21, 0x10a3 LI 0x1620), not our DEC_STATUS writes.
2. No new board hypothesis (R5 hygiene): the guard cell is LMEM — host-unreadable,
   so no tracer can observe it directly; the observable remains the mpc park value.
3. R11 §4 sentence superseded (see §2 correction above).

## 6. Residue (offline-open, low priority)
- op29 operand class at arm 0x64 (DRAM cell vs immediate) — decides whether the
  workspace DMEM image can arm the secondary dump entry.
- op24/25 staging address encoding → which block writes [0x87] bit4.
- op11 A=9 B=lane r=X family semantics (byte-lane test? multi-precision compare?).
