# R35 — AMRISC IRQ id ↔ vector-slot ↔ source map + wall-park mask-state audit (RE entry 39)

Offline-only step (workstation; no board state touched). Script: `scripts/mc_r35_irqmap.py`.
Closes R14 §5(a) residual direction (id↔source naming), sharpens H15 into a
three-way park arbiter, and CORRECTS the H3 v0.4 park-window prediction.
ISA gate re-passed ×3 (top4==0 on all words, golden/blob_12/v0.4) before analysis.

Conventions: M1 masked-byte addressing (R22/R23), branch disp bits 18:6 (R10),
op1c=MASK/op1d=UNMASK/op38=WAITIRQ/op3c=ACKIRQ with imm=IRQ id (R30).

## 1. Vector table = slot-per-IRQ-id with NOP fall-through — CONFIRMED

Slot for IRQ id i = table_base + i (golden/blob_12 base 0x0b, v0.4 base 0x4b —
R25 block-index formula). Zero words = NOP (ISA.md "padding between handlers") and
execution FALLS THROUGH to the next non-zero slot — proven at instruction level:
slot 0x18 is `LD r8 <- [0xc484] PARSER_INT_STATUS` and slot 0x19 is `BR → V4`;
R14's own "+0x18/19 = LD pis → b→V4" description only works as sequential
execution. Effective entries (identical skeleton ×3 images, v0.4 +0x40 block shift):

| id(s) | effective entry | service |
|---|---|---|
| 0x00 | table+0: BRcc → 0x75f/0x738/0x72a | entry0 guarded parse dispatch (DEC_STATUS b31 guard; guard-fail falls to +0xa retest loop → re-branch entry0) |
| 0x01–0x09 | table+0xa: BR → entry0 | retest/dispatch wake |
| 0x0a | table+0xa (own) | retest/dispatch wake |
| 0x0b–0x14 | table+0x15: BR → V2 | V2 = DECODE_SIZE→CPU_TRACE telemetry + MEM shuttle (blob_12 0x3e1 / v0.4 0x431 — R21 §5) |
| 0x15 | table+0x15 (own) | V2 |
| 0x16–0x17 | table+0x17: BR → V3 | V3 = STREAM_RD_PTR 0xc414 ack (LD rd → LD INTR_MSK → RTI) |
| 0x18 | table+0x18: LD PARSER_INT_STATUS | side-effect status read, falls to 0x19 |
| 0x19 | table+0x19: BR → V4 | V4 = LD INTR_MSK shadow → RTI |
| 0x1a/0x1b | terminal WAIT+RTI (golden/blob_12); v0.4 0x1a/0x1b → BR → idle head 0x6a | idle park |

Slots for ids 1–0x14 are ZERO words ⇒ those IRQs vector to NOP+fall-through —
their wake value is the RTI-resume itself (R16 spin-exit / WAIT wake), not handler work.

## 2. IRQ-op census ×3 — CORRECTION to R30 §1

Per-id (MASK, UNMASK, WAITIRQ, ACKIRQ), ids = imm16:

| id | golden | blob_12 | v0.4 |
|---|---|---|---|
| 0x01 | (0,1,0,0) | (0,1,0,0) | (0,1,0,0) |
| 0x08 | (3,2,0,2) | (3,2,0,2) | (1,2,1,2) |
| 0x09 | (17,14,4,2) | (17,14,4,2) | (17,13,5,2) |
| 0x0a | (3,4,0,0) | (3,4,0,0) | (3,3,0,0) |
| 0x0b | (2,2,0,0) | (2,2,0,0) | (2,2,0,1) |
| 0x0c | (0,9,1,0) | (0,9,1,0) | (0,10,1,0) |
| 0x0d | (2,8,0,1) | (2,8,0,1) | (2,8,0,1) |
| 0x11 | (3,1,0,0) | (3,1,0,0) | (3,1,0,0) |
| 0x12 | (1,2,0,0) | (1,2,0,0) | (1,2,0,0) |

**CORRECTION: R30's id set missed 0xc** — op1d(id 0xc) exists ×9-10 (never masked,
idempotent re-enable before the parse-service WAIT cluster blob_12 0x464-0x4d7 ≡
v0.4 0x4bc-0x53b ≡ golden 0x46d-0x4f1). Total sites 81/84/85 (R30 said 30/31/31
op1c — matches MASK column sums).

## 3. Bracket resource audit → IRQ source naming (blob_12; golden/v0.4 parallel)

MMIO touched inside op1c..op1d same-id pairs (≤80 words; 7 unpaired per image =
mask-to-RTI, R30 §1):

- **id 9 = HOST COMMAND DOORBELL (MBOX0 class)** — 17 MASK sites protect the
  MMIN/latch band 0xc048/0xc049/0xc04a + 0xc0b6-bf scratch; UNMASK 9 sits directly
  before the idle-head WAITs (blob_12 0x270/0x277 → WAIT@0x26f/0x276, dispatch
  head region 0x266) ⇒ the mcu arms the host line when going idle; WAITIRQ 9 ×4
  (parse-service preamble 0x1ad/0x1b7, done region 0x370, dispatch region 0x5b5).
- **id d = PARSER/SHIFT COMMAND-COMPLETION line** — brackets protect DEC_STATUS,
  LCU_START 0xc490, SHIFT_COMMAND staging, DMEM cmd cells 0x1204b/0x12052,
  INTR_MSK byte lane 0xc012; ACKIRQ d ×1 inside the parse-service preamble chain
  (WAITIRQ 9 → ACKIRQ 9, WAITIRQ 9 → **ACKIRQ d**, WAITIRQ c → ACKIRQ 9 @0x1ad-0x1c0);
  UNMASK d immediately before the wall-park WAITs (§4). Exact HW emitter
  (parser cmd_done vs shift-done) NOT statically decidable — §5 arbiter names it.
- **id 8 = ENGINE DONE-STATUS line (SAO/MPRED class)** — brackets protect
  SAO_INT_STATUS 0xd810, MPRED_INT_STATUS 0xc810, SCRATCH_F, LMEM_DMA_ADR/COUNT;
  ACKIRQ 8 follows WAITIRQ 9 at 0x370/0x374 + 0xb5b/0xb5f (host cmd ⇒ engine-done
  service pairs).
- **id a = LMEM dump staging** (LMEM_DMA triple + SCRATCH_5 + RESULT_2 byte).
- **id b = PARSER_INT_CONTROL bracket** (0xc48c + LMEM_DMA_ADR + 0xc10a; 1 pair).
- **id 11 = DEC_STATUS/SHIFTED_DATA RMW** (0xc351 latch + DMEM 0x1384a).
- **id 12 = SHIFT/VLD line** — brackets touch SHIFTED_DATA ×3, SHIFT_COMMAND ×2,
  PARSER_CORE_CONTROL byte 0xc44d, **MBOX0 0xc200**, DMEM 0xff10.
- **id c = always-live service line** — never masked (0 MASK), re-UNMASKed ×9
  before the parse-service WAIT cluster; WAITIRQ c ×1 in the preamble chain.

MCPU_INTR_MSK width note: boot value 0xfff9 covers ids 0-15; ids 16-19 (parser
vector lines) are absent from the mask census ⇒ gated instead by
PARSER_INT_CONTROL enables (0x69400091: b0 parser_int_enable, b7 dec_done_amrisc,
b24/b22 stream_empty_amrisc; **cmd_done_amrisc b5 = 0**) — consistent with T7's
stuck PARSER_INT_STATUS=0x2 (cmd_done) at the wall: the event fires but its
amrisc-enable is off, so it cannot be what the WAIT awaits; the awaited line is d.

## 4. WALL-PARK VERDICT: the mcu parks at WAIT with IRQ 0xd UNMASKED — ×3 images

Park window disassembly (byte-parallel shape: `LD SHIFTED_DATA → ST SHIFT_COMMAND
<small cmd 1-4> → UNMASK d → WAIT → LD SAO_INT_STATUS → ST DMEM 0xff01 → WAIT →
MASK 9 → …`):

| image | UNMASK d | WAIT pair | post-park MASK 9 |
|---|---|---|---|
| golden | 0x6f8 | 0x6fc, **0x701** | 0x706/0x70a |
| blob_12 | 0x6ea | 0x6ee, **0x6f3** | 0x6f8/0x6fc |
| v0.4 | 0x6ca | 0x6ce, **0x6d3** | 0x6d8/0x6dc |

Runtime corpus (1252 mpc samples): 1180 inside the window, mpc=0x6f2 ×941 /
0x6f3 ×71, ALL co-samples intr=504 st=04 pcst=a41f03e0 ⇒ the wall park = sleep at
**WAIT@0x6f3** (blob_12), entered 5 words after UNMASK d and after the R34
manual-bin-decode inject ⇒ **the awaited event is IRQ 0xd = parser command
completion for the injected 0xa41f**. H12's "host re-kicks provably dead" gets a
mechanistic candidate: if id 9 (doorbell) is masked at the park (MASK 9 sites sit
just after the WAIT — history-dependent), a host MBOX0 pulse cannot wake the WAIT.

**H3 PREDICTION CORRECTION: v0.4's VLD-refill wall window is 0x6ca-0x6d3, NOT
0x43f-0x441** (R21 §4 mislabeled: the 0x431 region is the V2 DECODE_SIZE→CPU_TRACE
telemetry service reached by vector fall-through, not the VLD park). Expected v0.4
wall park = mpc 0x6d2/0x6d3-class; 0x10ac/0x10d6 dump + 0x87a/0x87c ACC predictions
unchanged.

## 5. Board arbiter (folded into H15; all registers already in H13/H14/H15 poll sets)

At a p9-class park on board-D-wifi (in-session, reads only), sample
**0xcc10 (MSK) + 0xcc14 (REQ) + 0xc484 (PARSER_INT_STATUS) + 0xd810 (SAO_INT_STATUS)**:

1. 0xc484/0xd810 completion bit SET + 0xcc14 bit 13 CLEAR ⇒ **completion IRQ pulse
   LOST** (PULSE mode: PARSER_INT_CONTROL b1 level=0; event fired while d masked,
   never re-presented) ⇒ new fixable class (host-side re-notify candidate).
2. all status bits CLEAR ⇒ parser never finished the manual bin decode ⇒
   **H12/P10 class CONFIRMED** (parser-core frozen mid-cmd, recovery = reset path).
3. 0xcc14 bit 13 SET while still parked ⇒ wake path broken downstream (model reopen).

Side-reads: 0xcc10 bit 13 value at park empirically fixes the MSK polarity
(set=unmasked vs set=masked — the observed value IS the "unmasked" encoding);
0xcc10 bit 9 CLEAR at park = direct proof the doorbell cannot wake the park
(H12 why-mechanism); nonzero/moving 0xcc10 during a run = live per-bracket IRQ
mask ops on ids {1,8,9,a,b,c,d,11,12} (H14 amendment).

## 6. v0.4 deltas (H3 witnesses)

Parse-service preamble chain gained: WAITIRQ 8 @0x509 + **ACKIRQ f @0x50c** +
**ACKIRQ b @0x511** (blob_12 chain acks only {9,d,9}) ⇒ v0.4 services two NEW
event sources (ids b, f) — on an H3 roll, 0xcc14/0xcc10 activity on bits 11/15 =
v0.4-specific vocabulary present; absence = cold path (same class as dump handler).

## 7. Residues

- Exact HW emitter of IRQ d (parser cmd_done vs shift-engine done vs composite):
  §5 arbiter decides on-board; statically undecidable (no status-register read
  inside d's brackets names it).
- Whether op1c/op1d write MCPU_INTR_MSK (0xcc10) or a shadow: assumed same
  register (R30 corollary); §5 park readback cross-checks (bit 13 must show
  "unmasked" state if the assumption holds).
- WAITIRQ/ACKIRQ cross-pair semantics (WAIT 9 → ACK d) = service consumes
  multiple lines per wake; per-line consumption order not modeled.
- ids e, 10, 13-15, 16: zero census sites — unused lines (slot fall-throughs exist
  but nothing raises them under our protocol).
