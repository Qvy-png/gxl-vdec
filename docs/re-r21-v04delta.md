# R21 — v0.4 delta surface exact analysis: MAC/ACC usage + parser-init preamble (H3 pre-roll)

RE entry 25, 2026-12-11. Deepening step (checklist R0–R20 closed). Designated by
R19 §3/R20 §3: the "first-suspect delta surface" for the pending H3 v0.4 roll was
never exactly disassembled. Script: `scripts/mc_r21_v04delta.py` (sections A–G).
ISA gate re-passed first (critical rule): `file(1)` = data, top4==0 on all 3
images (golden 4096 / blob_12 4096 / v0.4 9216 words, extent 0x10d7).

## 1. MAC/ACC register block identity

amrisc_regs.h: MAC_CTRL1 0xc180, ACC0REG1 0xc184, ACC1REG1 0xc188,
MAC_CTRL2 0xc1c0, ACC0REG2 0xc1c4, ACC1REG2 0xc1c8 (mcu-view bytes).
HEVC_ASSIST SCRATCH band ends at 0xc35c (SCRATCH_N) — the MAC/ACC block is
AMRISC-core multiply-accumulate coprocessor registers, NOT mirrored in the DOS
SCRATCH window (consistent with R20 "MAC block mcu-private"). Read census:

| image | MAC/ACC reads |
|---|---|
| golden | MAC_CTRL2 ×1 (0x884) |
| blob_12 | MAC_CTRL2 ×1 (0x861) |
| v0.4 | MAC_CTRL1 ×1 (0xab) + ACC0REG1 ×7 (0xac/0x2c8/0x2ca/0x31d/0x878/0x94a/0x953) + MAC_CTRL2 ×1 (0x87b) |

Counterpart search (§C): all 9 v0.4 sites have NO byte-parallel window in
blob_12/golden even with the ACC word masked ⇒ genuine insertions, not
relocations of existing reads.

## 2. Per-site anatomy (the headline: telemetry + latch reads, NOT a new compute datapath)

- **0xab/0xac (boot preamble)** — inside the boot telemetry cluster (the
  discard-into-r0 reads of SCRATCH_G/SCRATCH_I/AMR2_INT5/6, blob_12 0x3b-0x3f
  parallel); MAC_CTRL1 + ACC0REG1 values discarded ⇒ boot snapshot reads.
- **0x2c6-0x2ca (vector +0x17 handler RTI continuation)** — v0.4 inserts 4
  words where blob_12 has 2 (0x286 ST SCRATCH_1 → b idle): `EXTR r9,A0x35,B12;
  ST PARSER_VERSION` (an H6-class alias-KICK at ack time) + ACC0REG1 double
  read (r0/r9 discarded; double-read = latch/clear pattern). Handler itself is
  COLD (0x282-0x287: zero corpus hits).
  CORRECTION to R20 §3: the SCRATCH_1 store @0x2cb writes live-in r8 (identical
  to blob_12 0x286) — **SCRATCH_1 is NOT the ACC host witness**.
- **0x31d/0x321** — the ONLY functional ACC consumer found:
  `LD ACC0REG1 → EXTR[12:8] → ST ×2 mcu-private → bif 0x878` (gate on
  ACC0REG1 bits 12:8 nonzero). Block statically UNREACHABLE under the R16/R17
  spin-exit model (window 0/9) ⇒ dead or vector/squash-only.
- **0x878 (shared park service, entry read)** — the service is NOT new: golden
  0x882 / blob_12 0x85f / v0.4 0x878 are byte-parallel ×3
  (`ST r10→0xc380 lane1; WAIT; LD MAC_CTRL2; WAIT; LD MBOX1_IRQ; AMR2 reads;
  STREAM_START_ADDR staging`). v0.4 prepends ONE word `LD ACC0REG1` at entry.
  0xc380 = unnamed mcu-private staging cell (R2-F5 band).
  RUNTIME: zero corpus hits in the service window across 2249 blob_12-era
  samples ⇒ the service NEVER runs under our host protocol today.
- **0x94a/0x953 (done-path telemetry)** — `LD ACC0REG1 B9 → ST DMEM 0x13869`
  (value consumed, mcu-private) `→ ST CPU_TRACE 0xc201 B3` — **the true host
  witness on a v0.4 roll = CPU_TRACE slot 1 (host 0xce01/word 0xce04)**, plus a
  second discarded read @0x953 before the WAIT.

Gates into the service: blob_12 {0x85b SCRATCH_J-test, 0x3ec}; v0.4 {0x874
SCRATCH_J-test (parallel), 0x43c, 0x321, 0x94c, + idle-head bif 0x6b}. The
v0.4 idle/dispatch head (0x6a: MSP bit-test → bif 0x878 → LD SCRATCH_0 →
self-spin 0x6d) adds a conditional exit into the service on the dispatch path —
entered only via the v0.4-ONLY vector entry +0x1b (0x66→0x6a).

## 3. Parser-init preamble block = gated inspection snapshot, observation-only

v0.4 boot 0x40-0x49 == blob_12 0x00-0x09 byte-identical; vector table skeleton
parallel (entry0 bif→0x72a/0x738; +0x15→0x431/0x3e1; +0x17→0x2c2/0x282;
PARSER-IRQ→0xd8/0x5f; v0.4-only +0x1b→0x66). The new block 0x6f-0x8f:
`LD SCRATCH_I; ALU ×2 (mcu-private cells); op11 test vs MINT_VEC_BASE;
b cc2 → 0x91` where **target 0x91 = the normal boot snapshot cluster
(byte-parallel blob_12 0x28)** and the FALL-THROUGH runs the inspection: reads
SHIFT_STARTCODE / SHIFT_EMULATECODE / PARSER_INT_CONTROL ×2 / SHIFT_STATUS ×2 /
SHIFT_CONTROL / CABAC_CONTROL / PARSER_IF_CONTROL / IQIT_SCALELUT_WR_ADDR+DATA,
stages r21 to mcu-private ?c602, MSP re-init (LI 0x7f; MSP). ZERO host-visible
register writes in the block ⇒ **inspection-only, not a parser re-init**
(R19's "parser-init preamble" name refined). cc=2 direction unresolved (per-cc
semantics unknown); plausible reading = cold-boot-vs-uCode-reload test on
MINT_VEC_BASE — harmless either way.

BONUS (vector +0x15 service, the WALL-HOT block): v0.4 0x431-0x452 is
byte-parallel to blob_12 0x3e1-0x402 at delta +0x50 — same SCRATCH_N(DECODE_SIZE)
→CPU_TRACE 0xce00 stamp, same MEM-shuttle tail (MEM_WR_ADDR 0x20 → RW_DATA →
WAIT → RD_ADDR 0x20 → WR_ADDR 0x48 = the RPM path, R15). The ONLY diffs: the
two mid-block gates redirect 0x874/0x85f → **0x88e/0x878** (the ACC service).

## 4. Consequences for H3 (v0.4 roll at IMEM_DMA_COUNT=0x1100)

1. **Risk re-assessment: DOWNGRADED.** The MAC/ACC delta is cold telemetry +
   latch reads + one gate redirection; no new compute datapath on the decode
   critical path, and the preamble block writes nothing host-visible.
2. **Wall-spin relocation prediction:** blob_12 wall spins 0x3ef-0x3f1 (12
   corpus hits) map to v0.4 **0x43f-0x441** (+0x50). Expect the same stall class
   there if v0.4 does not change the wall.
3. **NEW park signature = the discriminator:** mpc **0x87a or 0x87c** (the ACC
   service WAITs) = the ACC-gated path fired = genuine behavior delta (blob_12
   never reaches its parallel 0x860/0x862 — 0/2249). Park at 0x441-class =
   same wall, relocated. Park at 0x10ac/0x10d6 = dump path (R11/R18, unchanged).
4. **Host witness update:** on a v0.4 roll, CPU_TRACE slot 1 (0xce04 word /
   0xce01 byte) carries ACC0REG1 byte-9 per done-picture — add to the H13 poll
   set alongside 0xce00/0xce14/0xce16. SCRATCH_1 is NOT the ACC witness (R20
   correction §2).
5. H14 vector-base re-arm: v0.4 re-arm site = 0x0fef (R14) — unchanged; the new
   +0x1b idle-head vector is v0.4-only, so MINT_VEC_BASE behavior may differ —
   H14 preflight stays GATING.

## 5. Residue (offline-open, low priority)

- cc=2 per-value condition semantics (only cc7=uncond / cc0=flag-conditional
  pinned so far, R12).
- op0202 (MSP bit-test at idle head 0x6a) operand class — same op seen @0x2a6.
- Whether ACC0REG1 reads have HW side effects (latch-on-read) — unresolvable
  offline; the double-read pattern at 0x2c8/0x2ca suggests yes.
- 0x88e exact anatomy (v0.4 gate target parallel to blob_12 0x874) — assumed
  parallel, not dumped.

No board state touched. No new board hypothesis (queue hygiene R5) — H3 notes
updated in place with §4 predictions.
