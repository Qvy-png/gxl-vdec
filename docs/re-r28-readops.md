# R28 — read-class opcode family (0x18–0x20) full census: LI/LUI found, IRQ-control ops, op18=ST/op19=LD flip

RE entry 32 (2026-12-11), offline deepening (checklist R0–R27 closed; R26 §6 designated
residue "op1a/1c/1d/1e read variants"). Completes the AMRISC opcode usage map: writes
0x24–0x2f (R22), lane ops 0x10–0x16 (R25/R26), branch/WAIT/MSP (R10/R12/R17) — this is
the read block. Scripts: `scripts/mc_r28_readops.py` (census A–J), `scripts/mc_r28b_readops.py`
(context/IRQ-id/LI probes), `scripts/mc_r28c_disc.py` (CMP-vs-ST discriminators). ISA gate
re-passed ×3 first (file(1)=data, top4==0; golden 3a18630b / blob_12 7add9348 / v0.4 e6d0e1ae).

## 1. Final read-family verdict table

| op | verdict | primary evidence |
|----|---------|------------------|
| 0x18 | **ST word** — `[M1] ← r` (NOT a read) | direction: r live-in 131/194, dead-after 116, ST-consume only 8/194; boot `LI r0,0xfff9 → ST INTR_MSK(0xcc10)`; DEC_STATUS status echoes 0x24/0xf0; MANUAL_CMD injection (§4) |
| 0x19 | **LD word** — `r ← [M1]` | ST-consume 177/282 within 3 words; SHIFTED_DATA 0xc430 ×120 = VLD pop loop (entry-46 map ✓); DEC_STATUS dispatch reads (R12 phase-2 @0x62); next-op = op20 test ×103 |
| 0x1a | **LI r, imm16** — immediate, NOT memory | boot `LI r1,0x400 → op34 MSP←r1` (MSP init anchor); `imm=0` zeroing ×~90 ("MSP cell" artifact); feeds ST sites ×105–112; INT_CONTROL low half; wall-cmd immediate 0xa41f (§4) |
| 0x1b | **OR r, imm16<<16** — LUI upper-half (6/7/9 sites) | v0.4 `LI r8,0x91 + op1b 0x6940` = **0x69400091 = INT_CONTROL** (R4's exact value); pairs 0xc000/0x4000, 0xb800/0xa800 = mask build; `0xfeee + op1b 0xfeff` = 0xFEFFFEEE → SCALELUT |
| 0x1c | **IRQ-control A** (imm = IRQ id, NOT address) | imm set {8,9×17,a,b,c,d,11,17,18} identical ×3; r fed by LI; precedes CPU_TRACE breadcrumb ST (0x69d→0x69e op26[0xc210]) |
| 0x1d | **IRQ-control B** | same id set + boot id=1; prev-op = op1c ×10 (pair brackets); concentrated on INTR_GRP/MSK word ids |
| 0x1e | **LD byte-lane** (mcu-dbg + assist mirror) | feeds ST 0x25/0x2a ×126; op15@0xc1cc feeder ✓ (R20/R26); AMR1/AMR2 INT mirror bytes |
| 0x1f | **bit-test byte-lane** (B = bit index, R20 ✓) | branch-next 44/287 = highest of family; MPSR/MPC_E pre-branch reads |
| 0x20 | **bit-test** (word/lane) — established | guard family 0xc43a ×132 (R23/R25) |
| 0x32 | unknown singleton (imm=0xe000 B=1 r=0, 1 site/image) | residue |
| 0x38/0x3c | **IRQ wait/ack pair** (imm = IRQ id 8–0xd) | strict ×5 pairing (0x1ad/0x1b0, 0x1b7/0x1ba, 0x1bc/0x1c0, …), ids match op1c/1d vocabulary; sits between LD clusters in service band |

Full opcode usage map is now coherent: used = {00 nop, 01 RTI, 02 idle-marker, 08/09 ALU,
0b/0d/0e ALU, 10 LD-lane, 11/15/16 ST-lane, 12/13 rare ST variants, 18 ST, 19 LD, 1a LI,
1b LUI, 1c/1d IRQ-ctl, 1e LD-lane, 1f bit-test, 20 bit-test, 24–2f ST-class+staging,
30/31 branch, 32 singleton, 33 WAIT, 34 MSP, 38/3c IRQ wait/ack}. Unused: 03–07, 0a
(v0.4 only ×1), 0c, 14, 17, 21–23, 35–37, 3d–3f.

## 2. op18-vs-op19 adjudication (the flip)

Three independent discriminators, all consistent:
1. **Direction test** (§E): op18 r is defined *before* (131/194) and overwritten *after*
   (116/194) → r is an operand consumed once = store. op19 r is consumed by ST-class
   within 3 words 177/282 → r is a produced value = load.
2. **Next-op profile**: op19→op20 (test the loaded value) ×103; op18→op1a (start next
   LI/ST pair) ×48–54.
3. **Semantic anchors**: boot INTR_MSK←0xfff9 (mask write before RTI), DEC_STATUS echoes
   0x24/0xf0 (mcu posts status — R3's answer mechanism, now with a named instruction),
   LMEM_DMA programming (§3), MANUAL_CMD injection (§4).

Consequence: R14's "direction = opcode class (0x18/19/1f/20 read)" is half wrong —
reads = 19/1e/1f/20, writes = 18 (+24–2f). ISA.md's original "op18=LOAD op19=STORE"
was exactly inverted. R14's 264-store census (ops 0x24–2f) is UNAFFECTED; but any
earlier "reads of X" census that counted op18 sites was counting stores — re-checked
the load-bearing ones: R12 DEC_STATUS "word-loads 21/21/27" = op19 sites ✓ (op18
0xc300 sites are only ×3/image, the §1 status echoes); R24 DECODE_SIZE "reads 5/5/6,
writes ZERO ×3" — DECODE_SIZE 0xc35c op18 sites: 0 (verified in census C: 0xc35c
absent from op18 top lists; full check in residue).

## 3. Correction: LMEM_DMA triple is mcu-PROGRAMMED (R11/H5)

op18 ST sites: LMEM_DMA_ADR 0xcd44 ×14–16, LMEM_DMA_COUNT 0xcd48 ×14–16,
LMEM_DMA_CTRL 0xcd40 ×8–10; op19 LD CTRL poll pairs (0x4d7/0x4d8-style adjacency ×3
images). R11's "LMEM_DMA ADR/COUNT read-only confirms" was a 0x24–2f-census artifact —
the dump handler **programs its own DMA** (ST ADR, ST COUNT, ST CTRL start, LD CTRL
poll) in the 0x270/0x69d preamble and the dump preamble 0x10a0-0x10ab. H5's observable
(ADR readback == wkaddr+LMEM_OFFSET at park) STANDS but the mechanism renames: not
"HW auto-arm from SCRATCH_F" — mcu copies SCRATCH_F→ADR via op19 LD + op18 ST. H5
rewritten in queue.

## 4. MANUAL_CMD injection — the wall command is mcu-injected (wall-class refinement)

Byte-parallel ×3 images (golden 0x2a6/0x2b6, blob_12 0x299/0x2a9, v0.4 0x2de/0x2ee),
just after the dispatch-head region:
```
LI  r9, 0xa41f          ; = wall parser-cmd word (idx 34 opA-sm1, arg saturated 0x1F)
ST  [0xc4ac] r9         ; PARSER_MANUAL_CMD ← cmd16  (injection)
LD  r9, [0xc4ac]        ; read back (consumption poll)
op30 <branch>           ; act on readback
```
R15 found the LI 0x1483 site; this is the SECOND injected command — and it is EXACTLY
the pcst upper word observed frozen at the wall (0xa41f03e0, R8/R16). Sharpened wall
story: the mcu's parse service manually injects cmd 0xa41f via MANUAL_CMD, the parser
core freezes executing it (substate 0x3e0 constant ×1633), and the mcu's readback poll
never sees consumption → the known spin. **H15 += expected value: at a p9-class park,
PARSER_MANUAL_CMD 0xc4ac readback == 0xa41f (or its low-16 cmd shape) = injection
pending = parser-core freeze confirmed at the manual-command interface; 0x0000/cleared
= injection was consumed and the freeze is downstream.** H12/P10 unchanged (recovery
must reset the block holding the injected cmd).

## 5. SHIFT_COMMAND re-audit — H16 STANDS (with a new fact)

R23's "zero fw writes to 0xc438-3b ×3" was a 0x24–2f-census artifact: op18 STs 0xc438
×20/image. Value audit (LI-composed, §probe): 0x90 ×3, 0x88 ×3, 0x84, 0x4, 0x10, 0x180
×2, 0x380, 0x480, LD-fed ×5, unresolvable ×2 — **bit 20 never set in any LI-composable
value** ⇒ guard bit (element_read_data[24]) remains parser-hardware-driven, H16
observable unchanged. NEW FACT: the mcu itself issues the 0x90/0x88 SEI shuttle
commands (R23 attributed them to the vendor host via h265ko.dis @0x116ec — both sides
do it). Implication: on vendor-mc runs the SEI element-read path is firmware-driven
without host help — the wall clip's head SEI NAL exercises it; strengthens the
plausibility that bit 20 CAN fire in-session on vendor fw (H16 positive case).

## 6. IRQ-control ops — vector machinery gets instructions

op1c/op1d/op38/op3c imm values are NOT addresses (small ids 1,8–0x18) — they are the
mcu's interrupt enable/disable + wait/ack instructions over the MCPU_INTR_GRP/MSK
words. This closes the awkward "reads of 0xc010/14/18" entries in every earlier census
(they were LI immediates 0x10/0x14/0x18 = the same numbers as byte offsets — pure
coincidence trap). Boot: `op1d imm=1` before first WAIT = global IRQ init. The
op1c→CPU_TRACE-breadcrumb adjacency (0x69d→0x69e) shows IRQ state is part of the
per-dispatch telemetry. H14/H13 unchanged; tracer note: 0xcc10/0xcc14 transitions may
come from these instructions, not only the mirror-band shadow stores (R25).

## 7. Residues (offline-open, low priority)
- op32 singleton (imm=0xe000 B=1) — one site/image, near 0x32c-0x37c; class unknown.
- op1f@0xc000 B=0 at boot (bit-test of MSP?) — flag discarded at RTI? semantics open.
- op18 LD-fed ×5 SHIFT_COMMAND stores: value provenance = register copies, bit-20
  check incomplete for those 5 (window-limited trace).
- op1c vs op1d direction (enable vs disable / save vs restore) — bracket pairing
  suggests enable-before/disable-after critical sections; per-op polarity unproven.
- DECODE_SIZE op18 full-image check done at census level only (0xc35c absent from
  op18 top cells; exhaustive per-site scan not re-run under the flip).

## 8. Queue hygiene
No new board hypothesis (R5): H15 gained a sharper expected-value rule (§4), H5
mechanism renamed (§3), H16 re-confirmed with new SEI fact (§5). No board state
touched; workstation-only analysis.
