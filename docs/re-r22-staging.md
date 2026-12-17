# R22 — op24/25 staging encoding + DMEM cell map (entry 26, 2026-12-11)

Deepening step closing the R18 §7 residue ("op24/25 staging encoding") and the
R9 §2 "local cell" hand-wave + its bit15-set-load anomaly class. Inputs: golden
(3a18630b), blob_12 (7add9348), v0.4 fw; vendor amrisc/hevc headers; mainline
codec_hevc.c workspace layout. Artifact: `scripts/mc_r22_staging.py`.
ISA gate re-passed first (critical rule): file(1)=data, top4==0 ×3 images.

## 1. Address model RESOLVED: masked byte, bit15 = per-op mode flag

**byte = 0xc000 + (imm16 & 0x7fff)** for the whole 0x24-0x2f write family AND the
0x18/19/1f/20 read family. Three independent anchors pin it:

1. DEC_STATUS pair: golden 0x770 poll = `op20 r3 [0x0300]` (read 0xc300) ↔
   blob_12 0xb40 echo = `op29 r9 [0x8300]` with r9=LI 0x4 (0xb3b) — masked both
   land on 0xc300; runtime confirms host sees st=04. The FULL-16-bit reading
   (0x8300→0x14300) is DEAD for the register band.
2. H13 byte-1 channel: step stores `imm 0x8301` → 0xc301 = SCRATCH_0 byte 1 ✓
   (R13 census 29/35/38 unchanged under masked model — re-confirms R14).
3. Engine programming: `op2a [0x9000]` → 0xd000 = HEVC_IPP_TOP_CNTL ✓ (R9 name),
   `op24 [0x8408]` → 0xc408 = HEVC_STREAM_START_ADDR — and the source cells
   0xc3fa-0xc3ff (walked `LD1f [0x3fa..0x3ff] B4..B14`) are exactly R15's
   SKIP_CFG resume-index bytes ⇒ **R2-F2 runtime mechanism found: mcu replays
   staged resume indices into STREAM_START_ADDR one byte-cell at a time.**

bit15 is NOT address and NOT direction (dataflow proof: idle region
`LD19 r9 [CABAC_CONTROL] → ST24 r9 [0x7849] → ST29 r9 [0xbe00]` — same r9 stored
twice, one site bit15-clear one set). It is a per-op MODE flag with hard
invariants: **op26/27 never set (LMEM latch stores, B=14), op28/2f always set,
op24/25 mixed** (op24: 156 set/47 clear blob_12; B=2 dominates the set form ×118).
Exact mode semantics (byte-lane vs word? strobe? DMEM upper-window select for the
0x24/25 family only?) = OPEN residue §6. Note the one collision it leaves under
pure-masked: SHIFTED_DATA pops (services, set form 0xf849) and CABAC_CONTROL
polls (idle, clear form 0x7849) both map to 0x13849 — benign IF write-only
mirrors (phase-disjoint), or evidence of a window-select reading for op24/25.

## 2. The mcu DM 32-KiB window — final band map

| mcu byte band | via imm | content |
|---|---|---|
| 0xc000-0xc214 | 0x000-0x214 | AMRISC control block (host mirror 0xcc00-0xce14, R19) |
| 0xc218-0xc2ff | 0x218-0x2ff | **LMEM latch cells** 0x21f/0x240/0x241/0x247/0x24f/0x289 — op26/27 B14 stores of engine status (CABAC_CONTROL→0x24f etc.) |
| 0xc300-0xc4ff | 0x300-0x4ff | shared regs: DEC_STATUS 0x300 (+byte lanes 301-303), SCRATCH_*, parser window 0x430 SHIFTED_DATA / 0x440 CABAC_CONTROL / 0x458 LCU_INFO / 0x484 PARSER_INT_STATUS / 0x408 STREAM_START_ADDR |
| 0xc3fa-0xc3ff | 0x3fa-0x3ff | **SKIP_CFG resume-index byte cells** (R15 lists live here, replayed to STREAM_START_ADDR) |
| 0xc500-0xcfff | 0x500-0xfff | **mcu-private context latches**: wf-cache 0x702/0xf02 (R6 ✓), context cells 0x500/0x501/0x600/0x601/0x700/0xa00 written by op29/2a B0-B1 — this IS the R2-F5 "undefined window": mcu scratch registers, host-poke futility explained |
| 0xd000-0xdfff | 0x1000-0x1fff | VDEC_HEVC engine block (R9 named reads) + LMEM_DMA triple at 0xd40/44/48 (shared, no +0xc00 shift) |
| 0xe000-0x13fff | 0x2000-0x7fff | **DMEM staging band**: VLD/CABAC mirror cells 0x13049/0x13849 (0x800-spaced context blocks), progress 0xfe00/0xfe01, event snapshots 0xff01 (SAO_INT_STATUS stash, R9 §1) / 0xfd01 (PARSER_INT_STATUS stash), readback 0x13c90/0x13cbc |

Per-picture producer census (stash pairs LD reg→ST cell within +3): golden 199 /
blob_12 189 / v0.4 196 — hot cells identical ×3 images.
**The band is write-mostly: only 4 readback sites exist in any image**
(op24/25 bit15-set reads of 0xfc90 ×3 + 0xfcbc ×1 — cells with NO fw writer ⇒
hardware-populated or stale). The DMEM band is NOT host-mapped by any known DOS
register ⇒ no new tracer addresses; H13 poll set stands.

## 3. What the staging IS: a flight recorder, not a datapath

The cells mirror engine state continuously: SHIFTED_DATA pops, CABAC_CONTROL
polls, LCU_INFO reads, SAO/PARSER INT_STATUS snapshots, LMEM_DMA address
bookkeeping (0x4d6-0x4da: LD LMEM_DMA_ADR 0xd40 → EXTR → ST 0xfe01 — R11's
"progress staging" now decoded). The dump handler (R11/R18, never fires) is the
ONLY export path for this data (LMEM_DMA → workspace). Under our host protocol
the mirrors accumulate invisibly — this closes R9 §2 and R18 §7: the "staging
encoding" is plain masked-byte stores of popped register values; there is no
hidden handshake encoded in cell values.

## 4. Corrections & cross-checks

- R6 "snapshot-to-local-cell 0x702/0xf02": blob_12 ✓ both; **golden's second wf
  cache is 0x9002 → 0xd002** (engine-band byte 2 of IPP_TOP_CNTL region), NOT
  0xf02 — per-fw cell assignment confirmed (H10 "discipline per-fw" note holds).
- R9 §2 "data family ops 0x24/0x25 ... imm is a LOCAL-MEMORY word index":
  direction right, granularity wrong — it is the same masked BYTE model, just
  landing in the 0xe000-0x13fff DMEM band (0xf849 → 0x13849).
- R14 "direction = opcode class (0x24-0x2f writes)": holds for the register band;
  the 4 DMEM-band bit15-set op24/25 sites are the only load-shaped anomalies and
  they read cells no fw write — treat as anomaly class (R9 §2 residue CLOSED).
- LMEM_BUF_SIZE vendor 0xA00 == mainline LMEM_SIZE 0xA00 ✓ (vh265.c:832).
- Workspace RPM_OFFSET chain is multi-MB ⇒ the mcu DRAM window is NOT the
  workspace; DMEM band = VDEC-internal mcu scratch. Dec-10 "A>=0x1000 = DRAM
  window 0xd000+" was right about the engine block, wrong about DRAM.

## 5. Runtime cross-check (2249-sample mpc corpus)

VLD-refill window 0x6e8-0x701: 2083 hits (wall parks, R12 ✓); done-stash
0xf2d-0xf36: 18; dump-handler 0x5e2-0x6b0: 0 (R11 re-confirmed); DMA-poll
0x969-0x979: 0. Stash site 0x7c6-0x7cc: 0 (sub-ms transit — expected).

## 6. v0.4 delta + consequences

v0.4 cell vocabulary SAME (no new hot cells); new cells are single-site stagings
in the ACC/park block (0x8a7-0x8ce region: 0x523/0x589/0x604/0x7ff/0x3dff/0x420b/
0x420c) and preamble 0x4040 @0xae — consistent with R21 (cold-region telemetry).
H3 park predictions unchanged. Queue hygiene R5: no new board hypothesis — the
DMEM band is host-unreadable, so the observable surface stays mpc/pcst/SCRATCH/
CPU_TRACE as already armed in H13/H14/H15.

OPEN residues (low priority, offline): (a) bit15 mode semantics for op24/25
(window-select vs strobe — needs a v0.4-roll mpc/behavior discriminator or
amrisc RTL, unreachable offline); (b) who populates 0x13c90/0x13cbc (parser DMA
candidate); (c) op2c/2d/2e lane-B encoding inside the private window.
