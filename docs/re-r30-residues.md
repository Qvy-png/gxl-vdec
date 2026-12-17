# R30 — ISA micro-residue sweep #2 (RE entry 34, deepening)

Checklist R0–R29 closed → bounded deepening per loop rule. Targets the carried
residues: R28 §7 (op1c-vs-op1d polarity, op32 singleton, op1f@MSP boot),
R18 §7 (op29 operand class @ blob_12 arm 0x64), R22 §6 (op24/25 bit15 mode),
R26 §6 (op12@0x71 r21 direction), R29 §6 (op1e/op10 B-lane encoding).
Scripts: `scripts/mc_r30_residues.py` + `scripts/mc_r30b_followups.py`.
ISA gate re-passed ×3 before any decode: file(1)=data, top4!=0 words = 0,
md5 golden 3a18630b… / blob_12 7add9348… / v0.4 e6d0e1ae… (match pins).
workstation-only; no board state touched.

## 0. METHOD FIX — WAIT predicate bug (caught same entry)

First-pass bracket test used `(w & 0x03ffffff) == 0` for "op33 all-zero" — wrong:
op33 = 0b110011 sets bits 23/22 inside that mask, so ZERO WAITs matched and the
first bracket run reported WAITs_inside=0 everywhere. Correct predicate: op==0x33
with imm==B==r==0. Re-census: 65/64/70 WAITs (golden/blob_12/v0.4) — EXACTLY the
R1' WAIT census, cross-validating both. All followup numbers below use the fixed
predicate. Lesson: field-zero tests must exclude the opcode field itself.

## 1. op1c vs op1d polarity — RESOLVED: op1c = MASK (disable), op1d = UNMASK (enable)

IRQ-id vocabulary ×3 images (byte-parallel): op1c ids {8,9,a,b,d,11,12} (n=30/31/31),
op1d same set + **id 1 exactly once** (n=41/43/44); op38/op3c ids ⊂ same set.

Four independent discriminators, all pointing one way:

1. **Boot order**: `op1d(id=1)` @0x3 (golden/blob_12) precedes the first WAIT @0x26.
   The mcu must globally ENABLE interrupts before parking, or no doorbell ever wakes
   it. id=1 NEVER appears as op1c (no global disable anywhere in any image) — a
   one-way boot enable. Under the flipped polarity the boot would globally disable
   and then WAIT = provably dead firmware.
2. **Bracket direction**: same-id op1c→op1d pairs ≤80 words: 23/24/22 (of 30/31/31
   op1c sites); the "op1d→op1c" count (10/10/9) is an artifact of chained adjacent
   brackets (e.g. blob_12 0x385→0x391→0x39a: one bracket's 1d is the next's 1c).
3. **Spin-body membership (decisive)**: with the corrected WAIT model, backward/self
   op31 spin bodies contain **30/30 op1c and 40/41 op1d sites (golden), 31/31 + 42/43
   (blob_12), 29/31 + 41/44 (v0.4)** — the IRQ ops live INSIDE the spin loops:
   `op1c(mask) → poll/RMW shared state → op1d(unmask) → spin-branch`. Classic
   interrupt-protected read-modify-write per iteration; matches R16 spin-exit model
   (the per-iteration unmask is what lets the wake IRQ land between RMWs).
4. **Enclosed content**: brackets with a DEC_STATUS full-word write inside exist
   (e.g. blob_12 0x3aa→0x3c9, 0x3bd→0x3c9) — exactly the host↔mcu shared cell the
   mask must protect from vector re-entry. 7/23 pairs enclose a WAIT: masking one
   IRQ id while WAITing on a different source (doorbell) — legal, not a deadlock.

7–9 unpaired op1c per image (e.g. blob_12 0x69d, 0xdfc): mask with no local unmask —
consistent with RTI restoring the mask across interrupt exit (same contract R25 used
for flags), i.e. handler-entry masks that persist to RTI.

Corollary — **boot IRQ state**: golden/blob_12 stub @0x5-0x9 = `LI r0,0xfff9 →
test[MSP]b0 → ST [0xcc10]←r0 → RTI`: the mcu writes MCPU_INTR_MSK = **0xfff9**
(all sources enabled except bits 1,2) via the HOST-VIEW address at boot, right
after the global enable. Free witness for the tracers: see §7.

op38/op3c = wait-for-IRQ / ack-IRQ pair confirmed shape (golden/blob_12 5/5, v0.4
7/7; local pairs 2-8 words apart with LD clusters between, e.g. blob_12 0x1ad→0x1b0,
0x1b7→0x1c0). v0.4 gained op38 id=8 + op3c ids {b,f} sites (new IRQ sources in the
reorganized preamble) — H3 note, no action.

## 2. op29 operand class @ blob_12 arm 0x64 — RESOLVED: LD-fed snapshot store

Cascade head region word-by-word (blob_12): `0x60 LD [0xcc10 INTR_MSK]→r8 |
0x61 RTI | 0x62 LD [0xc300 DEC_STATUS]→r8 | 0x63 ST r8→[0xc530] (op29, bit15-set)
| 0x64 op30 cond → 0x699`. So 0x60/0x61 = tail of the preceding vector stub; the
cascade phase-2 head is 0x62. **op29@0x63 operand = live-in r8 from the DEC_STATUS
LD one word earlier** (not an immediate, not a computed value): the dispatch head
snapshots the incoming host command word into mcu-private latch 0xc530 (R22's
0xc500-0xcfff private-context band) BEFORE routing. The op30@0x64 lands exactly on
dump sub-entry 0x699 (R18's secondary arm) — first direct proof that arm 0x64 is a
dump entry gated on the RTI-restored flag state. R18 §7 residue CLOSED; R12 cascade
description gains "head snapshots DEC_STATUS→0xc530".

## 3. op32 singleton — class narrowed: NOT branch/WAIT/RTI; DMEM-commit candidate

Identical word 0x0cb80020 (imm=0xe000, B=1, r=0) at golden 0x338 / blob_12 0x32c /
v0.4 0x37c — byte-parallel ×3, immediately after a pair of op25 DMEM staging stores
(0x631e clear + 0xe11e set → cells 0x1231e/0x1211e) and before `nop | LI r8,1 |
test…`. Branch-family reading DEAD: bits21:19=7 (uncond class) but disp(bits18:6)=
+0xE00 → target 0x1138/0x115c/0x117c — beyond golden/blob_12 extent (0x1000); an
out-of-IMEM jump would be fatal and is not observed (R10 wrap-mod artifacts already
retracted). WAIT/RTI/NOP classes excluded by census. Verdict: reserved/singleton op
at a DMEM staging commit point (imm 0xe000 = DMEM band base under M1); semantics =
RTL-only. Corpus: 0 mpc parks in the window — NOTE that parks ≠ execution (R19
lesson): fast pass-through is not excluded; no falsification, no board consequence.
R28 §7 residue CLOSED as far as offline allows.

## 4. op1f@MSP boot anomaly — RESOLVED: MSP cell identity confirmed, part of boot IRQ stub

amrisc_regs.h: MSP = word 0x0300 → mcu-view 0xc000 (host mirror 0xcc00 = HEVC_MSP
per hevc_regs.h 0x3300 — dual-window re-confirmed at word 0). The site is golden/
blob_12 @0x7: `op1f [0xc000] bit0` inside the 0x5-0x9 IRQ-init stub (§1 corollary),
flag unconsumed locally (ST follows, then RTI). Not a stack access in the push/pop
sense (R17's op34 = MSP movement is separate) — a bit-0 probe of the MSP cell whose
consumer is the RTI-restored flag state or nothing. Semantics of MSP bit0 = RTL-only;
anomaly CLOSED with identity pinned. (v0.4: stub relocated, same shape @0x47-0x4b.)

## 5. op12@0x71 r21 direction (v0.4) — RESOLVED: ST of never-defined (reset-zero) register

v0.4 preamble: `0x6f LD [SCRATCH_I 0xc348]→r8 | 0x70 op16 snapshot | 0x71 op12
ST r21→[0xc048 MMIN_REG] | 0x72 op11 ST r8→[0xc008 MINT_VEC_BASE] | 0x73 cc=2 gate`.
r21 has ZERO def-class sites before 0x71 anywhere in the image (all r21 uses:
0x71 op12, 0x8b/0xba/0x10a1 op28 ST-class, 0x99 op20 test — all consumers, no
producer) ⇒ op12 = STORE (consistent R26 "rare ST variants"), operand = reset-zero
register ⇒ the preamble **clears MMIN_REG at boot** while arming the vector base.
Direction residue CLOSED; op12 class = ST confirmed on a 4th site.

## 6. op24/25 bit15 mode — candidates narrowed; window-select and strobe REFUTED

- **Strobe refuted**: readback of the same cell within 6 words after a bit15-set
  site = 0/157, 0/56, 0/164, 0/56, 0/164, 0/56 (op24/25 ×3 images).
- **Window-select refuted**: bit15-set and bit15-clear sites target OVERLAPPING
  cells (8-11 shared per image incl. the hot VLD/CABAC mirrors 0x13849/0x13049 and
  0xc408/0xc409) — a bank/window bit would be disjoint.
- What bit15-set DOES correlate with: op24 bit15-set concentrates on **B=2 (lane 1)**
  — 119/157, 118/156, 122/164 sites (vs mixed B for clear) — i.e. the lane-1 staging
  writes into the odd DMEM mirror cells (0x13849 = lane 1). r live-in ratio identical
  both modes (~95%) — no datapath difference.
Verdict: bit15 = per-store mode qualifier on the staging write port (candidate:
byte-lane strobe vs full-word commit of the VLD mirror), RTL-visible only. DMEM is
host-unreadable ⇒ no board observable, no hypothesis queued. R22 §6 residue CLOSED
to offline reach; the two named candidates are now formally dead.

## 7. op1e/op10 B-lane encoding — RESOLVED: B = lane<<1 (+ optional bit3 mode)

Strongest correlation ×3 images, both ops: (B, cell&3) ∈ {(0,0),(2,1),(4,2),(6,3),
(8,0),(a,1),(c,2),(e,3)} — ~94% of op1e sites. **B[2:1] = byte lane = cell&3** (B
mirrors the lane already encoded in imm low bits), **B[3] = secondary mode** (both
halves common: e.g. golden op1e B=0 ×36 vs B=8 ×58), B[0] = don't-care (R26 holds).
op10 (lane LD) same map with B=0/2/4/6 dominant. Residue CLOSED at primary level;
B[3] mode semantics = RTL-only (no board consequence — same cells either way).

## 8. Queue effects

- **H14/H13 amendment (free witness, no new hypothesis)**: on a vendor-mc run the
  mcu boot stub writes MCPU_INTR_MSK (host 0xcc10) = **0xfff9** via host view.
  Expected: 0xcc10 == 0xfff9 after fw load = boot stub executed + global enable
  live; reset-default there ⇒ boot preamble never ran (poisoned load — cross-check
  H3 IMEM readback). Add to the h13-session expected-values block.
- H3 note: v0.4 preamble gained op38 id=8/op3c {b,f} IRQ sites (new sources) —
  cold-region class, no park-prediction change.
- R12 cascade description += head snapshot DEC_STATUS→0xc530 (private latch).
- No new board hypothesis (R5 hygiene: nothing board-testable beyond the H14 note);
  no board state touched.

## Residues remaining (all RTL-only or board-side)

MSP bit0 consumer, op32 exact semantics, op24/25 bit15 mode, B[3] mode — all named
as RTL-visible-only this entry. Board-side carried: class-5 arming command (R24),
0x13c90/cbc populators (R22), TXHD→GXL field transfer audit (R23) — next offline
candidates if the board loop stays blocked on the board-D-wifi power cycle.
