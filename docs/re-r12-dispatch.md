# R12 — DEC_STATUS dispatch model: linear compare chain, branch cc field pinned, empirical (st,mpc) correlation (RE entry 16)

R10/R11-designated next CFG step: "model the indirect DEC_STATUS dispatch to complete
the CFG". Script: `scripts/mc_r12_dispatch.py`. workstation-only; no board state touched.

## 0. ISA gate (critical rule)

`file(1)` = raw data (no ELF); top4==0 invariant re-verified BEFORE any decode:
golden 4096/4096, blob_12 4096/4096, v0.4 9216/9216 words. PASS ×3.
Models consumed: R2 imm16 address model, R10 branch displacement model.

## 1. Branch encoding FULLY pinned — closes R10/R11 residue

Branch word layout: `op[27:22] cc[21:19] disp[18:6] [bit5==0] [r[4:0]==0]`
— verified across **1270 branch sites in 3 images** (golden 417, blob_12 405,
v0.4 448); bit5 and r are zero at every site.

| cc (bits 21:19) | opcode | sites | meaning |
|--:|--|--:|---|
| 7 | op31 | 585 | unconditional branch |
| 0 | op30 | 684 | conditional on flag set by preceding ALU op |
| 2 | op31 | **1 (v0.4 only, 0x73)** | third class — see §5 |

R10's "op30 condition-selector B[8:6] semantics OPEN" is RESOLVED as a misnomer:
bits 8:6 are the low bits of disp; the real selector is cc=bits 21:19, and it is
CONSTANT per opcode — i.e. there is no per-site condition encoding to decode. The
condition operand is the flag written by the immediately-preceding ALU/bitfield op
(op08-0x1f/0x2x family). Which flag each ALU op sets (zero vs carry vs bit-test)
remains runtime-only — statically undecidable, and NOT needed for the CFG: for
reachability both arms exist.

## 2. The dispatch is a LINEAR COMPARE CHAIN, not a jump table

blob_12 (deployed fw) control flow after an IRQ:

```
WAIT@0x26 → rti@0x27 → setup block → LD DEC_STATUS @0x2f (phase-1 gate)
  bif→0x906 / bif→0x8e5 / bif→0x864          (early exits)
  → WAIT@0x5d → rti@0x61 → LD DEC_STATUS @0x62 (phase-2 router head)
  → bif→0x699                                  (first arm)
  → ARM CHAIN 0x67–0xf6: each arm =
       LD SCRATCH_3(0xc303)/SHIFTED_DATA(0xc430)/SCRATCH_1(0xc304)
     → ST step-code → DEC_STATUS byte-1 (0xc301)   [H13 channel — see §6]
     → b→ service handler (0xa56/0xaca/0xc92/0xd58/0x20d/0x85f/0x884/0x89a)
       or b→ 0x266 idle head
0x266 = op2-zero → bif→0x26 (back to WAIT)     [idle-return head]
```

- **`op2-zero` is the idle-return marker**, not an indirect jump: golden 0x273,
  blob_12 0x266, v0.4 0x6a — always immediately before the branch back to the
  WAIT vector. The 28-branch in-degree R10 measured at 0x273 = "service done →
  go idle" convergence, correctly read as dispatch-head only in the sense of
  "head of the idle path".
- The "indirect DEC_STATUS dispatch" hypothesized by R10 (to explain the
  391/3992 static-reach gap) is therefore the **compare chain + WAIT-resume
  fall-through** architecture: every handler is a static branch target; the
  dynamic part is which bif arm the DEC_STATUS value satisfies. CFG gap
  shrinks to: arms entered only via WAIT-resume (live hot regions, R10 finding
  "zero branch in-degree ⇒ entered by WAIT-resume fall-through" — re-confirmed:
  VLD loop entered after WAIT@0x6ee/0x6f3, done region after WAIT@0x710).
- Phase-1 vs phase-2 split explains the two-phase echo hub R2 saw at seg 0x2ce.

## 3. Empirical (st, mpc) dispatch correlation — 670 runtime samples

Mined every `st=`/`mpc=` pair from all board logs (testdata/ + hevc-runs/ +
hevc-unattended/, 19 files; blob_12-era vendor-mc runs). Joint table:

| DEC_STATUS at park | n | mcu residence |
|---|--:|---|
| st=0x04 (CODED_SLICE_SEGMENT) | 646 | **VLD shift-refill WAIT window 0x6f0–0x6f3 ×598**; idle-poll 0x1dc/0x1dd ×25; done region 0xf2f–0xf31 ×18 |
| st=0x05 (SEGMENT_DAT) | 22 | handler D 0x716–0x728 (DEC_STATUS re-poll after decode service, WAIT@0x728) |
| st=0xfe (ACTION_ERROR) | 2 | 0x73e |

Top raw pairs: `st=04 mpc=0x6f2 ×473`, `0x6f1 ×53`, `0x6f0 ×41`, `0x6f3 ×31`.

Static decode of the dominant park (blob_12 0x6e7–0x6f3):
```
0x6e7 LD SHIFTED_DATA(0xc430)   ← VLD word pull
0x6ee WAIT
0x6f0 LD 0x1810 (=SAO_INT_STATUS global, R9 staging)
0x6f1 ST 0xbf01 (PRIV window)
0x6f3 WAIT                       ← park point (mpc 0x6f0-0x6f3 = this window)
```
⇒ **R8's victim model is now runtime-confirmed**: at the wall the mcu has echoed
the parse command (st=04) and sits in WAIT inside the VLD-refill/done-poll
window while the parser core is frozen (pcst=a41f03e0) — host commands land
nowhere because the mcu is not polling DEC_STATUS there, it is waiting on
engine events. No host-side DEC_STATUS re-kick can wake it (H12/P10 parser-core
reset remains the only mechanistically correct rung).
st=05 parks at 0x716–0x728 = the decode-service re-poll block
(`0x71d LD DEC_STATUS; 0x724/0x725 LD DEC_STATUS; 0x726 ST 0xbfff; WAIT@0x728`).

## 4. DEC_STATUS access inventory (imm16 model, all 3 images)

| image | word-loads (0xc300) | word-stores | byte-1 stores (0xc301) |
|---|--:|--:|--:|
| golden | 21 | 44 | 29 |
| blob_12 | 21 | 45 | 35 |
| v0.4 | **27** | 45 | 38 |

- Byte-1 counts re-confirm R11 (35/38) under the independent imm16 model.
- v0.4 +6 DEC_STATUS word-loads: new sites 0x6c (dispatcher head), 0x98, 0xdb,
  0xb8c, 0xc55, 0xd41, 0xd51, 0x1001 (overflow dispatch tail) — v0.4 re-polls
  DEC_STATUS inside more service regions than blob_12.
- v0.4 `op2-zero` appears ×5 (vs ×1): multiple idle-return heads.

## 5. v0.4 deltas relevant to H3

1. Dispatcher relocated to the very head: `WAIT@0x68 → rti@0x69 → op2-zero@0x6a
   → bif→0x878 → LD DEC_STATUS@0x6c → self-spin@0x6d` (the self-spin is the
   golden 0x770–0x771 halt-poll shape, relocated into the dispatcher).
2. **cc=2 branch anomaly @0x73** (`op31 cc=2 → 0x91`): sits in the parser-init
   block — 0x75 LI 0x100 + 0x79 LI 0xffff + 0x7a 0x3ff + 0x7e LI 0x91 + 0x7f
   0x69400091 (INT_CONTROL pair = vh265_prot_init twin, R4). Either a third
   condition class or a mis-assembled displacement (disp field would collide with
   cc bits). H3 roll note: if v0.4 misbehaves in parser-init, this site is the
   first suspect; offline we cannot resolve cc=2 semantics.
3. Park-signature guidance unchanged from R11 (dump handler 0x10ac/0x10d6 =
   newly-fired dump path), but ADD: blob_12 mpc→arm mapping from §3 does NOT
   port 1:1 to v0.4 (dispatcher + arms relocated; v0.4 WAIT census 70 vs 64).

## 6. H13 strengthened (no new board hypothesis; queue hygiene R5)

Step-code stores to DEC_STATUS byte-1 sit INSIDE the dispatch arms (blob_12
0x68/0x73/0x78/0x7e/0xbf/0xcd/0xde/0xe6/0xea + the 0x652–0x670 dump-handler
cluster) ⇒ the ≤5 ms read-only poll proposed in H13 captures WHICH DISPATCH ARM
was taken, not just service progress. Premise unchanged, value up; board
preference unchanged (board-D-wifi when back, board-A acceptable — pure reads).

## 7. Residue / open

- Which ALU op sets which flag (cc=0 arm polarity) — runtime-only, low value now
  that the chain structure is known.
- v0.4 cc=2 semantics (see §5.2).
- The 0x1810/0x810 staging loads at 0x6f0/0x2f0 confirm R9's SAO/MPRED poll
  addressing; H9 tracer targets unchanged.
