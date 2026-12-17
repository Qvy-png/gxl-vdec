# R25 — op11 A=9 family semantics: byte-lane latch STORE bank, guard predicate CONFIRMED (entry 29, 2026-12-11)

Deepening step closing the residue carried R18 §7 → R23 §7 → R24 §7: "op11 A=9 B=0
predicate semantics (SUB? CMP?) — decides whether dump arms on bit20==1 or on a 4-bit
field == 9". Inputs: golden (3a18630b), blob_12 (7add9348), v0.4 (e6d0e1ae) fw images;
vendor `amrisc_regs.h`/`hevc_regs.h`; R22/R23 address model. Artifact:
`scripts/mc_r25_op11.py`. ISA gate re-passed first (file(1)=data, top4==0 ×3).

## 1. Verdict: op11 is NOT an ALU op — A13=9 is the byte ADDRESS 0xc048

Under the final M1 model (R22/R23: byte = 0xc000 + (imm16 & 0x7fff), imm16 = bits 21:6),
`op11 A13=9 B=0 r=8` = **store r8 → byte 0xc048**, lane via B (B=2k → byte 0xc048+k).
The "immediate 9 / CMP r8,#9" reading is DEAD — A13 values {9,a,c,11,201,1001} all
resolve onto named or adjacent control-block bytes (0xc048 bank, 0xc050 bank,
0xc063, CINT_VEC_BASE 0xc088, 0xd00c, MINT_VEC_BASE 0xc008), and the (B,r) census at
A13=9 shows a strict lane↔register convention (byte 0xc048+k ↔ r8+k) in golden/blob_12
— a spill/relay bank, not an operand.

**Family class assignment (ops 0x10-0x16)**: byte-lane MMIO access to the same space as
the word ops 0x18-0x2f, with **op10 = LOAD, op11 = STORE** (op15/op16 = store variants
per dataflow: r arrives defined 21/54 & 24/47, leaves consumed by stores only 2/54;
op12/op13 = rare variants, class unresolved). Census skeleton identical ×3 images
(74/69/69 distinct cells; top cells 0xc04a n=40, 0xc048 n=33, 0xc049 n=26, 0xc1cc n=17).

## 2. Direction anchors (three independent)

| # | site | shape | reading |
|---|------|-------|---------|
| C1 | blob_12 0x09fd→0x0a01 | `op10 [0xc04a] r10` … `op24 [0xc348] r10` | latch → r10 → SCRATCH_I replay ⇒ op10 = LOAD |
| C2 | v0.4 0x006f→0x0072 | `op19 [0xc348] r8` (LD SCRATCH_I, proven read) → `op11 [0xc008] r8` | SCRATCH_I value must REACH MINT_VEC_BASE ⇒ op11 = STORE (§4) |
| C3 | blob_12 0x0f20/0x0f21 + 0x00a9/0x00aa | `op2b [0xfc01] r11` + `op11 [0xc04b] r11`; `op11 [0xc04a] r10` + `op25 [0xc409] r10` | co-stores with proven write-class ops on the same r ⇒ op11 = STORE |

C3b is the R2-F2 mechanism itself: at the spin exit the mcu computes the resume position
in r10, STORES it to latch 0xc04a AND replays it into STREAM_START_ADDR byte 1 (0xc409).
Under an "op11 = load" reading the replay source would be a latch nobody writes (bit15
census: zero store-mode sites at 0xc04a in any image) — incoherent. Model S (op10=LD,
op11=ST) is the only assignment consistent with all three anchors.

## 3. Dump guard: predicate = op20 bit-20 test flag DIRECTLY — H16 observable STANDS

Guard-shape census (op20 [0xc43a] B4 … op30 within 4 words): ~132 bit-20 tests per
image feed general service branches (r-field ∈ {1×52, 16×37, 4×6, 8×17, …}). The MAIN
dump guard is unique in all 3 images — r=8 capture + `op11 [0xc048] r8` between test and
branch, and its op30 lands EXACTLY on the R11 dump window head:

```
blob_12: test@0xf28 → spin 0xf29 → op11 ST [0xc048] r8 @0xf2a → op30@0xf2b → 0x5e2  (R11 head ✓)
golden:  test@0xf5f → …            → op11 ST [0xc048] r8       → op30      → 0x5ef  (golden head ✓)
v0.4:    test@0xfce → …            → op11 ST [0xc048] r8       → op30      → 0x1004 (overflow head ✓)
```

Reading: spin body samples bit20 → r8 each iteration (also latched to 0xc500 via op2a);
WAIT/spin-exit resumes past the branch with the test flags intact (RTI restores PSR —
required for R16 spin-exit model coherence anyway); op11 stores the final sample to
latch 0xc048 as a SIDE EFFECT; op30 branches on the bit-20 flag ⇒ **dump arms on
SHIFT_COMMAND bit 20 == 1**, exactly as R23 rewrote H16. The "field == 9" alternative
is dead. R18/R23 conclusion stands with the op11 side-effect now explained.

**NEW WITNESS**: 0xc048 byte 0 = last per-frame bit-20 sample (mcu view) ⇒ host mirror
**0xcc48** is a free secondary H16 witness (in-session reads only, H13 hazard rule).

## 4. v0.4 boot-time MINT_VEC_BASE arm + block-index formula RESOLVED offline

v0.4 preamble 0x6f-0x72 is byte-parallel with the proven per-frame re-arm
(golden 0xf83/84, blob_12 0xf48/49, v0.4 0xfee/fef): `LD SCRATCH_I → ST vec`. But the
TARGETS differ in view:

- preamble 0x72: op11 → imm16 0x8008 → masked **0xc008 = MINT_VEC_BASE (mcu view)** —
  the ONLY mcu-view core-block write in the entire 0x10-0x16 census ×3 images (and the
  only bit15-set site in the family).
- per-frame re-arm: op28 → 0x8c08 → **0xcc08 = mirror-band** — under R19's dual-window
  model (mcu block 0xc000-0xc214, host mirror 0xcc00-0xce14) this is the SHADOW latch
  the host reads, NOT the real base.

Consequence — R14's open formula question resolves: **vector address = MINT_VEC_BASE<<4
words (block index)**:
- golden/blob_12: real base never written → reset 0 → block 0 → table entry0 at 0x0b ✓
  (dissolves R14's "golden works with SCRATCH_I=4 at block 0" counter-evidence — the
  value 4 goes to the shadow only).
- v0.4: boot arms base ← SCRATCH_I; host auto value 4 → block 4 → boot code at 0x40,
  table at 0x4b ✓ (R14's suggestive theory CONFIRMED by exact fit).

**H3 PREFLIGHT ADDITION**: v0.4's real vector base depends on SCRATCH_I's value AT MCU
BOOT (parser/host-written NAL_SEARCH_CTL). If SCRATCH_I ≠ 4 when the preamble runs,
v0.4 vectors into the nop field (0x00-0x3f) = dead on first IRQ. Board recipe: ensure
NAL_SEARCH_CTL=4 is written before fw release, and read host 0xcc08 (shadow) + 0xc008
unreachable — the shadow transitions per frame regardless.

## 5. Corrections & queue updates

- R23 §7 "op11 A=9 predicate (SUB? CMP?)": CLOSED — neither; byte-lane store to latch
  bank 0xc048-0xc053 (unnamed AMRISC core-block scratch window, words 0x312-0x314).
- H16: predicate-direct CONFIRMED offline; observable unchanged (0xc438 bit 20 at park);
  += secondary witness 0xcc48 byte 0 (in-session read only).
- H14: REINTERPRETED — host 0xcc08 reads the per-frame SHADOW (done-service telemetry);
  the real base is armed only by v0.4 at boot. Expected observable on blob_12 p4off run:
  0xcc08 transitions per frame = shadow writes (re-arm region witness unchanged);
  real-base formula no longer needs board discrimination (block-index, §4).
- H3: += §4 preflight (SCRATCH_I-at-boot gate for v0.4 rolls); guard branch target
  0x1004 = dump head re-confirmed via v0.4 guard census.
- H13: poll set += 0xcc48 (bit-20 sample latch); 0xcc08 note = shadow.
- R14 "SCRATCH_I writes 0x9ed/0xa01": those are op24 stores fed by op10 latch loads
  (C1) — direction model consistent.

## 6. Residues (offline, low priority)

- op15/op16 exact variants (width? post-increment? both store-class); op12/op13 class.
- v0.4 (B,r) outlier at (10,14) — one site breaks the lane↔reg convention.
- 0xc1cc (word 0x373, 17 op15 sites, next to ACC1REG2) unnamed — ACC write-port alias?
- Whether bit15 on v0.4 0x72 is mode or address-high (masked reading adopted; both
  land on MINT_VEC_BASE only under masked).
- RTI flag-restoration assumed (coherence requirement, not directly observed).

No new board hypothesis (queue hygiene R5 — H13/H14/H16 notes updated in place);
no board state touched.
