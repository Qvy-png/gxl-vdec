# R10 — AMRISC branch-displacement model RESOLVED (RE entry 14, offline)

R1' (entry 13) scope-limit designated this: "branch-displacement model UNVERIFIED
(ISA.md known pairs fail both conventions) — resolving it = next deepening candidate."
With the model in hand, control-flow analysis (loop membership, handler boundaries,
v0.4 overflow-region decode for H3) is unblocked.

## Method (scripts/mc_r10_branchmodel.py)

No guessing: brute-force EVERY contiguous bitfield (lo 0..9, width 10..19) x
signed/unsigned x base {pc, pc+1} x scale {1,2,4} against **all 417 branch sites**
in the golden image, scoring by targets that land in-range on a non-zero word.
Then confirm against three independent runtime anchors and cross-validate on
blob_12 + v0.4 + 1252 board-log mpc samples.

## Result — UNIQUE winner, zero anomalies

```
disp field = bits 18:6  (13-bit SIGNED), WORD UNITS, target = pc + disp
op31 = unconditional branch   op30 = conditional branch
```

| model (invalid / 417)          | golden | blob_12 | v0.4 |
|--------------------------------|--------|---------|------|
| **bits 18:6 s13 pc x1**        | 0/417  | 0/405   | 0/448 |
| runner-up: bits 18:7 s12 pc+1 x2 | 16   | —       | —    |
| ISA.md as written (A=bits 21:9 s13) | ~all | —     | —    |

Runner-up is 16 anomalies away — the model is pinned uniquely, not fitted.

**Runtime anchors all pass under the model:**
- `0x3fe -> 0x26` — lands exactly on a WAIT instruction (Dec-10 observation
  "0x3fc LOAD[PARSER_INT_STATUS] STORE[0xf040] branch 0x26").
- `0x3e7 -> 0x273` — lands on the dispatch entry (word 0x0800000, op 0x02).
- `0x771 -> 0x771` — **self-loop (disp=0)**, exactly the Dec-9 "DEC_STATUS poll
  at 0x770-0x771 = LOAD[0xc300]; branch-if-zero self" reading. Third anchor,
  independent of ISA.md.

**ISA.md correction:** it was RIGHT about width (13-bit) and sign, WRONG about
position — it claimed the field is A = bits 21:9 (the mem-op split), but the
branch format uses bits 18:6 (i.e. A[9:0] : B[8:6]). That single position error
is why entry 13 found "both conventions fail": the pairs were always correct.
Also corrected: dis3.py's note "op 0x02 at 0x273 = target of branch at 0x23" —
0x23 is op 0x19 (a STORE), not a branch; 0x273 is reached by 28 branches from
the preamble/service region instead.

## CFG first fruits (branch-model-independent claims re-confirmed)

- **0x273 is the command-dispatch head**: in-degree 28 — every service path
  converges there, matching the P4-era model "MCU idle loop polls DEC_STATUS".
- **Live hot regions have ZERO branch in-degree** (0x1ea idle, 0x6e8/0x6f2/0x701
  VLD-refill window, 0xf2f-0xf33 done region): they are entered by fall-through
  after WAIT (IRQ resume = pc+1), not by branches. Consistent with the WAIT
  vector list and with board logs (mpc parks are exactly these windows).
- Static reachability from 0x0 is only 391/3992 words — the remaining code is
  entered via the indirect DEC_STATUS dispatch + WAIT resumes; full CFG needs
  the command-table model (next offline step, see below).
- Board-log consistency: 1252 mpc samples, max 0xf33 < blob_12 ext 0xf5e —
  every logged park lies inside the loaded extent.

## Dead ends closed this entry (documented so they don't return)

- **Truncation theory — RETRACTED within the same entry.** Mid-analysis an 11-bit
  field (bits 16:6) produced 39 "anomalies" incl. a tail cluster targeting
  0x103b-0x127e, briefly read as "all three images are truncated slices of a
  larger >=18.7KiB original". The 13-bit model decodes every one of those sites
  to in-range targets: the anomalies were a field-truncation artifact. The
  shipped images are complete as loaded.
- Wrap-mod-4096 target model: artifact of the same 11-bit truncation, dead.
- op30-unsigned / per-op field-width variants: strictly worse validity, dead.

## Consequences for the queue

- **H3 (v0.4 + IMEM_DMA_COUNT=0x1100)**: R1' predictions stand (WAIT census and
  overflow WAITs 0x10ac/0x10d6 were branch-independent). NEW capability: the
  overflow region can now be disassembled exactly — next offline entry should
  decode 0x1000-0x10d6 and predict which v0.4 code paths the H3 roll lights up.
- **H12/H1/H10/H11/H5/H9**: unchanged — no board hypothesis emerged from this
  entry (queue hygiene per R5: nothing added, nothing faked).
- **Next offline steps unlocked**: (a) regenerate amrisc-re cfg_entries.txt +
  dis3.py branch decode with the correct field (done this entry); (b) model the
  indirect DEC_STATUS dispatch to complete the CFG; (c) decode the done/ff
  handler (0xf2f-0xf33 region) and the function containing the 0x6e8-0x701 VLD
  loop with real loop membership.
