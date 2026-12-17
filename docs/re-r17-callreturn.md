# R17 — call/return model: NO call/return — vector heads + branch-squash close R16's residue (entry 21, 2026-12-11)

Deepening step (R16-designated: "residue 7/40 = call/return via MSP emulation,
offline-open"). Script: `scripts/mc_r17_callreturn.py`. workstation-only; no board
state touched.

## 0. ISA gate (critical rule)

`top4==0` re-verified BEFORE any decode: golden 4096/4096, blob_12 4096/4096,
v0.4 9216/9216. PASS ×3.

## 1. op34 is MSP register save/restore — NOT control flow, NOT call/return

Census (9/9/11 sites ×3 images, identical vocabulary): boot site `d000001`
(imm=0, r=1) right after `LI r1,0x80` = **MSP init** (this is R14's "MSP
written 2–3× per image" — the A=0 sites 0x002/0x7aa/0x829). All other sites
carry a NEGATIVE immediate in the branch-displacement field (bits 18:6:
−1/−2/−3/−0xc) with a register operand, and the imm=−2 cluster sits
**immediately before WAIT instructions** (blob_12 0x3fa/0x405/0x410/0x480 →
WAITs at 0x3fc/0x407/0x416/0x482). Shape at 0x403–0x407: `ST[0x97]←r9; op34
r10; LD r9←[0x97]; WAIT` = save-across-park. ISA.md's "A=0x1ffe/0x1fff" was
the bits-18:6 field (=−2/−1) mislabeled into A[21:9] — same field-position
error class R10 fixed for branches. **MSP is never touched via LOAD/STORE:
0 hits in DM A=0xc00–0xc03 on all 3 images.**

## 2. The residual clusters have NO static entry — they are vector/squash entries

Reverse scan: ZERO branch sources to 0x170, 0x1ac, 0x3e7, 0x780, 0x111. The
dead run containing the cmd-poll cluster is exactly **0x067..0x265 = the R12
cascade**, whose head 0x067 is `op20 test LMEM[0x60] bit7, r31` — the same
guard word as vector entry0 @0x00a (R14 "cmd-echo snapshot guard"). The guard
skeleton is identical ×3 images: entry0/cascade/CMD_FETCH heads at
golden 0x00a/0x06e/0x11f, blob_12 0x00a/0x067/0x111, v0.4 0x04a/0x0e0/0x150.

**BRANCH-SQUASH rule** (the missing edge): a pending LEVEL interrupt re-fires
while a handler is executing; RTI resumes at pc+1 of the interrupted
instruction and the forward branch is SQUASHED. At 0x3e6 (`BR→0x3f1`, inside
the vector-0x020 STREAM_RD-ack handler entered at 0x3e1) the squash lets the
handler continue into 0x3e7–0x3f0 — which stages RPM to DM 0x1060 (0x3e9)
before parking via 0x3f3→0x26. Same at 0x77f (`BR→0x78a`, service region).

## 3. Final CFG model — 40/40 observed mpc, selective

roots {0x0 boot} + vector head {0x111 CMD_FETCH-parse-service} + squash edges
{0x3e6, 0x77f} on top of R16's edges (op30→{t,pc+1}, op31→{t}, spin op31 d≤0
also →pc+1, WAIT→pc+1, RTI→pc+1):

| model | reach | observed |
|---|---|---|
| R16 spin only | 2601/4096 | 33/40 |
| + vec head 0x67 (cascade) | 2625 | 33/40 |
| + squash 0x3e6, 0x77f | 2645 | 36/40 |
| **MINIMAL: vec 0x111 + squash 0x3e6,0x77f** | **2850** | **40/40** |
| + optional vec 0x67 | 2870 | 40/40 |

Ablation: every component load-bearing for the minimal set (drop 0x111 → lose
0x1db–0x1df; drop 0x3e6 → lose 0x3ef/0x3f0; drop 0x77f → lose 0x780).
Selectivity: 119 forward op31 sites exist; model squashes only 2 — NOT the
4096/4096 over-approx R16 rejected. The cascade head 0x67 is optional for
park-coverage (zero observed parks in the arms — consistent with R16: either
vector-live fast-transit or superseded; H13 cmd-echo capture remains the
positive test).

## 4. Runtime correlation — the two wall spins are now NAMED services

Mining the SILENT-window oscillations:
- `mpc 0x1dc↔0x1dd↔0x1df` with `st=04 intr=506 pcst=fc000000` (parser at END
  cmd, substate 0) = hot loop through the **CMD_FETCH parse-service** (head
  0x111, contains R8's CMD_FETCH site-1 @0x12f, chain 0x111→0x130→0x2e6).
- `mpc 0x3ef↔0x3f0↔0x3f1` with `st=04/05 intr=505 pcst=84100013` (idx 26 =
  the wall cmd) = hot loop in the **STREAM_RD-ack handler** (vector 0x020→
  0x3e1, squashed at 0x3e6) — the mcu re-arms its ack, stages RPM, parks at
  0x26, level IRQ re-fires, repeat. rd/lvl frozen throughout.
So at the wall the mcu is NOT stuck — it is faithfully re-serving two
interrupt classes whose upstream resource (parser core idx 34 / STREAM_RD
progress) never moves. Reinforces R8/R16 "mcu is the victim"; H12/P10
(parser-core reset) remains the mechanistically correct rung; H15's parser
window reads name the awaited resource.

## 5. Consequences & queue effect (R5 hygiene)

- **R16 §3 CLOSED**: no call/return mechanism exists; the 6 RTI words are
  pure interrupt returns. "op34 cluster = subroutine emulation" retracted.
- **H14 EXPECTED VALUES SHARPENED**: MINT_VEC_BASE readback must take values
  arming one of the guard heads {0x0b-table, 0x67, 0x111} (formula unknown).
  If the base never leaves the 0x0b family, the 0x111-entry theory is falsified
  and the 0x1db cluster parks go unexplained again → model reopens.
- **H3 note**: v0.4 heads 0x04a/0x0e0/0x150 — v0.4 park expectations must map
  through the relocated CMD_FETCH service, not blob_12 offsets.
- No new board hypothesis (residue was offline-resolvable, as predicted).
