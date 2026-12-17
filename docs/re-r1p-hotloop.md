# R1' — hot-loop / WAIT-site diff (golden vs blob_12 vs v0.4)

RE entry 13 (2026-12-10), **bounded deepening step**. Checklist R0–R4/R8/R9 are closed and
R0b-3/H12 are board-loop items, so this entry executed the deepening the roadmap already
designated under H3: *"Prereq: R1' hot-loop diff … to predict which wait sites moved —
cheap, do first."* Tooling: `scripts/mc_r1p_hotloop.py` (branch-model-independent).

## Scope & method

- **ISA re-verified before disasm (critical rule).** All three images pass the top4==0
  AMRISC invariant over every word (golden 4096, blob_12 4096, v0.4 9216). MIPS was NOT
  assumed; R1's capstone garbage-rate proof stands and the structural invariant is
  re-checked here. The script aborts on any violation.
- **Address model** = R2/R9-validated: mem-op `imm16` = byte offset from 0xc000 (global
  word = 0x3000 + imm/4). For the 0x18/0x19/0x1f/0x20 family the direction is **bit15 of
  imm** (clear=READ, set=WRITE) per R7; the 0x24–0x2f family carries the MMIO-write flag
  per R9. DEC_STATUS echoes are op 0x28–0x2f with imm=0x8300.
- **Scope limit (honest):** the AMRISC **branch-displacement model is unverified** —
  ISA.md's known pairs (0x3e7→0x273, 0x3fe→0x26) fail under both `pc+disp` and `pc+1+disp`
  conventions. A first attempt's back-edge / loop-membership output was therefore **discarded
  as noise** and is not part of this result. The WAIT-site census and key-register-site diff
  below do not depend on the branch model. Resolving the branch model (which would unlock a
  full CFG-level hot-loop diff) is a candidate future deepening.

Images: golden `~/Code/amrisc-re/gxl_hevc.bin` (3a18630b), vendor blob_12
`~/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin` (7add9348), vendor v0.4
`fw/gxl_hevc_v0.4_2025.bin` (e6d0e1ae).

## 1. Code extent / 16 KiB-window overflow (confirms R1, refines the byte count)

| image | code extent | vs 16 KiB window (0x1000 words) |
|---|---|---|
| golden  | 0xf97  | within |
| blob_12 | 0xf5e  | within |
| v0.4    | **0x10d6** | **OVERFLOWS by 0xd6 words** |

- v0.4 last-nonzero word = 0x10d6 → image = **0x10d7 words** → overflow **0x358 B** past the
  window (R1 recorded 0x35c; the 4-byte delta = R1 counting the trailing word / size field —
  both agree the overflow is ≈214–215 words).
- Overflow region 0x1000..0x10d6 = 215 words, 209 nonzero (real code, not padding).
- The v0.4 **file** is 9216 words (36864 B); everything past 0x10d7 is **zero padding**
  (4905 zero words). → H3 must size IMEM_DMA_COUNT from the **image extent (0x10d7 words)**,
  not the file word count (9216 > the 8192-word hw cap would clip; harmless here since all
  code is < 0x10d7, but wrong in principle and wastes IMEM DMA time).

## 2. WAIT census

| image | WAIT sites | in-window | overflow |
|---|---|---|---|
| golden  | 65 | 65 | 0 |
| blob_12 | 64 | 64 | 0 |
| v0.4    | **70** | 68 | **2** |

**The two v0.4 overflow WAITs are at 0x10ac and 0x10d6** (0x10d6 = last word of code).
blob_12/golden code ends inside the window (0xf5e/0xf97) and **physically cannot park there**.
These are genuinely new wait/park points that only exist once the overflow code is loaded.

- **0x10ac** sits in a grown **done/ff LMEM-dump-style handler**: preceded by a SCRATCH_F
  (0x33c) read at 0x10a6 and LMEM_DMA ADR/COUNT-region reads (0xd44/0xd48 at 0x10a7/0x10a9) —
  the same register family R7/R9 pinned to the done/ff region. v0.4 has grown a *second*
  done/ff-style wait handler into the overflow region.
- **0x10d6** is a terminal wait (the last word of code — the MCU's final idle/park state).

## 3. Word identity (rebuild distance)

| pair | identical words /4096 |
|---|---|
| golden vs blob_12 | 210 (matches dec8-state "only 210/4096") |
| golden vs v0.4    | 71  |
| blob_12 vs v0.4   | 88  |

v0.4 is a **substantially re-laid-out rebuild**, not a minor patch (consistent with R1's
"4025/4096 words differ vs golden").

## 4. Key-register sites (direction per R7/R9 bit15 model)

| register | golden | blob_12 | v0.4 |
|---|---|---|---|
| CMD_FETCH (parse-echo, R8) | 0x13d, 0x2f1 | 0x12f, 0x2e5 | **0x16e, 0x335** |
| SCRATCH_E / WAIT_FLAG (H10) | 0x7e8, 0xf64 | 0x7c6, 0xf2d | **0xb0, 0xb5, 0x7df, 0xfd3** |
| SCRATCH_F / LMEM_DUMP_ADR (R7) | 0x68e,0x6a7,0x6ad,0x6af,0x915 | 0x681,0x699,0x69f,0x6a1 | 0x679,0x67f,0x681,**0x10a6** |
| SHIFTED_DATA (VLD) | n=120 | n=120 | n=122 |
| SHIFT_CMD-hi (VLD) | n=132 | n=132 | n=134 |
| DEC_STATUS | n=65 | n=66 | n=72 |

Findings:
- **CMD_FETCH preserved but relocated.** All three keep exactly 2 parse-echo poll sites with
  the same shape (LI mask → LOAD 0x450 → decode → DEC_STATUS echo; verified at v0.4 0x335 the
  next word is op2a imm=0x8300 = the DEC_STATUS echo). blob_12 0x12f/0x2e5 → v0.4 0x16e/0x335
  (**+63 / +80 words**). R1's "both CMD_FETCH poll sites preserved" confirmed; positions moved.
- **WAIT_FLAG/SCRATCH_E sampling surface GROWS (H10-relevant).** blob_12's 2 decode-service
  reads (0x7c6/0xf2d — exactly R6's recorded sites) map to v0.4 0x7df/0xfd3; v0.4 **adds 2
  early reads at 0xb0/0xb5** inside a debug/trace scratch-sampling region (they sit with
  SCRATCH_G/H 0x340/0x348 = DEBUG_REG1/2 trace tags and SHIFT-region accesses). v0.4 samples
  WAIT_FLAG earlier and more often than the 2-site blob_12 model.
- **SCRATCH_F stays READ-ONLY.** v0.4's 4th site (0x10a6, overflow) is a bit15-clear op19 =
  a **read** under both the R7 and R9 models. R7's "mcu never writes SCRATCH_F" invariant
  **holds** (0 writes across all three). The in-window done/ff SCRATCH_F cluster shifts down
  ~8 words (blob_12 0x681–0x6a1 → v0.4 0x679–0x681).

## 5. In-window WAIT alignment (indicative only)

blob_12 64 in-window WAITs vs v0.4 68 (**+4 new in-window**). Order-aligned per-index deltas:
early cluster is a clean **~+64-word shift** (first deltas 66,121,64,64,64,64,64,64,64), then
they scatter (mean −25.6, median +9.5, stdev 135.4). So v0.4's in-window wait sites are
**re-laid-out, not rigidly translated** — park-mpc values will drift even ignoring the overflow
code. (Order alignment desyncs once v0.4's 4 extra in-window WAITs are inserted, so treat the
scatter as indicative, not exact.)

## 6. H3 predictions (the deliverable — interpret the board-D-wifi roll against these)

1. **IMEM_DMA_COUNT** must cover the v0.4 **image = 0x10d7 words** (< the 8192 cap). Size from
   the image extent, not the 9216-word file count.
2. **New park points unlock.** v0.4 WAITs at **0x10ac / 0x10d6** are in the overflow region;
   blob_12/golden cannot park there. A roll parking at **mpc≈0x10ac or 0x10d6 = a NEW stall
   class = direct evidence the v0.4 overflow code executed.**
3. **0x10ac is a done/ff LMEM-dump handler** (SCRATCH_F + LMEM_DMA ADR/COUNT reads) — interacts
   with H11 (SCRATCH_F/LMEM_DUMP_ADR) and H5 (LMEM_DMA auto-arm); v0.4 reads SCRATCH_F in its
   overflow done region, consistent with R7/R9.
4. **Parse-handoff mpc drifts.** CMD_FETCH moved +63/+80 words → the parse-side park signature
   differs from blob_12 even without overflow code. H3's "different park signature" prediction
   is expected on the parse side.
5. **Revisit H10 if v0.4 is the loaded fw.** v0.4 samples WAIT_FLAG at 4 sites (2 decode-service
   + 2 early debug/trace) vs blob_12's 2 — H10's sticky-bit1 discipline was derived from the
   2-site model and may not transfer wholesale.
6. **Do not map blob_12 mpc values 1:1 onto a v0.4 roll** — in-window sites are re-laid-out
   (early +64 cluster, then scattered, +4 new in-window WAITs).

## 7. Residue / next candidates (non-blocking)

- **Branch-displacement model** is unverified; resolving it unlocks a full CFG-level hot-loop
  diff (which WAIT is reachable from which handler, true loop nesting). Highest-value open
  RE item now that the site census is done.
- v0.4's 4 extra in-window WAITs and the 0xb0/0xb5 debug/trace SCRATCH_E region are not yet
  attributed to specific handlers — a CFG pass would name them.
- No board state was touched (offline loop); all findings are predictions for hevc work log's
  H3 roll on board-D-wifi.