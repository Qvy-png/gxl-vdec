# R13 — H13 step-code decode table: byte-1 channel anatomy, sibling trace slots, vector-driven dispatch entry (RE entry 17)

Checklist R0–R12 closed → bounded DEEPENING step (R5 queue hygiene). H13 arms a
read-only kthread polling DEC_STATUS (SCRATCH_0) every ≤5 ms to catch the mcu's
transient byte-1 step codes; R12 said the stores sit in the dispatch arms but the
value→meaning vocabulary was missing. This doc publishes it. Script:
`scripts/mc_r13_stepcodes.py`. workstation-only; no board state touched.

## 0. ISA gate (critical rule)

`top4==0` re-verified BEFORE any decode: golden 4096/4096, blob_12 4096/4096,
v0.4 9216/9216 words. PASS ×3. Models consumed: R2 imm16, R10 branch, R12
dispatch + cc field. LI = op 0x1a, value = A = bits 22:9.

## 1. The byte-1 (0xc301) channel has FIVE staging classes — identical skeleton in all 3 images

| class | golden | blob_12 | v0.4 | meaning |
|---|--:|--:|--:|---|
| cmd-echo (LD 0xc300 → ST 0xc301) | 1 | 1 (0x68) | 1 (0xe1) | host command value echoed at dispatch head |
| const stamp (LI → ST) | 4 | 3 | 3 | fixed vendor DEC_STATUS codes (below) |
| copy (LD other → ST) | 2 | 4 | 5 | sideband status/scratch echo |
| computed (op1e/op16/op15 bitfield → ST) | 21 | 26 | 27 | DMEM context extraction / progress stamps |
| unknown (crosses RTI/window) | 1 | 1 | 2 | — |

Counts 29/35/38 re-confirm R11/R12 inventories under an independent trace.

### H13 decode table — blob_12 (the DEPLOYED fw; what the poller will actually see)

| byte-1 value | class | site | context | interpretation when caught |
|---|---|---|---|---|
| == last host cmd (0x04/0x05/0xff/0x28…) | cmd-echo | 0x68 | dispatch cascade head, after WAIT@0x5d/RTI@0x61 | **command CONSUMED** — mcu passed the dispatch head since the host wrote it |
| 0x08 SLICE_SEGMENT_DONE | const | 0x7eb | handlers E, after WAIT@0x736, b→0x811 | **done-path stamp** — slice-segment service ran; earliest decode-completion telemetry (before the word echo) |
| 0x20 DECODE_BUFEMPTY | const | 0x6af | handlers C, after WAIT@0x6a6 | starve condition fired (parser buffer empty path) |
| 0x00 DEC_IDLE | const | 0x926 | handlers F, after WAIT@0x90e | idle-return bookkeeping ran |
| SCRATCH_I value (=NAL_SEARCH_CTL, host-written) | copy | 0x762 | handlers D, after WAIT@0x736 | sideband echo of host NAL_SEARCH_CTL (see §4) |
| IPP_TOP_STATUS (0xd004) | copy | 0x7d2 | handlers E | engine-stage status snapshot at service time |
| 0xc438 (SHIFT_STATUS hi) | copy | 0xe36 | handlers F | VLD shift status snapshot |
| DMEM cell 0x1a9 | copy | 0x7e4 | handlers E | local context cell echo |
| DMEM words 0x46/0x41/0x90…0xb5 | computed op1e | 0x652–0x670 ×11 | handlers C dump cluster, after WAIT@0x5e0 | context-dump progress — **never fires under our protocol** (R11: 0/1252 mpc samples in 0x5e2–0x6b0) |
| op16/op1e misc | computed | 0x200/0x28b/0x2c6/0x39d/0x3ab/0x3c2/0x3e9/0x53e/0x58c/0x78b/0x7a1/0x7b5/0x7d6/0x935/0xe81 | services A–F | bitfield-extracted progress stamps (op1e = DMEM-indexed extract, consistent with R9) |

Practical H13 expectation on a healthy p4off run: dominant samples = cmd-echo
value (byte-1 == low byte, i.e. st reads 0xNNNN with both bytes equal to the
current command) + occasional 0x08 done-stamps; 0x20 = starve-path sighting;
anything from the dump-cluster class = dump path fired (new behavior, chase).
If bits 15:8 stay 0 at 5 ms polling even during service, dispatch head 0x68 is
NOT being entered → vector-entry theory (§4) wrong → big negative result.

## 2. Sibling trace-tag slots — the dispatch cascade snapshots into 9 byte slots

blob_12 cascade 0x67–0xf6 stores (all fed by the phase-2 head reloads):

| slot | source | site |
|---|---|---|
| SCRATCH_0 byte-1 (DEC_STATUS bits 15:8) | LD DEC_STATUS @0x62 (cmd echo) | 0x68 |
| SCRATCH_0 byte-2 | LD SHIFTED_DATA 0xc430 @0x6b | 0x73 |
| SCRATCH_0 byte-3 | LD SHIFTED_DATA 0xc430 @0x6b | 0x78 |
| SCRATCH_1/DECODE_INFO byte-3 | LD SHIFTED_DATA 0xc430 @0x6b | 0x7e |
| SCRATCH_G/DEBUG_REG1 byte-1 | LD DMEM 0x14e @0xb8 | 0xcd |
| SCRATCH_G/DEBUG_REG1 byte-2 | LD DMEM 0x14e @0xb8 | 0xbf |
| SCRATCH_1/DECODE_INFO byte-0 | op1e DMEM 0x1f-cell | 0xe6 |
| SCRATCH_1/DECODE_INFO byte-1 | op1e DMEM 0x1f-cell | 0xea |
| unnamed 0xc2f1 | op1e DMEM 0x1f-cell | 0xde |

Then b→0x20d (service). **H13 tracer upgrade: poll SCRATCH_0, _1, _2, _4, _5,
_8, _G (0xc300/304/308/310/314/320/340) — all pure reads.** The sibling slots
are NOT cleared by the mcu's final full-word DEC_STATUS echo, so they persist
between commands = free post-hoc telemetry of the last dispatch (VLD word +
DMEM cell + command). Explains our parked `dinfo=0x7`: DECODE_INFO (SCRATCH_1)
receives dispatch-time stamps, it is not an independent status register.

## 3. Vendor-host interaction model (why the stamps are invisible today)

vh265.c threaded ISR (7334+) latches DEC_STATUS as a FULL WORD and compares with
`==` against the enum — no masking. Consistent timeline: host writes cmd (full
word, byte-1=0) → mcu resumes, dispatch head stamps byte-1=cmd + siblings →
service runs → mcu's final word-store echo to 0xc300 (45 sites) OVERWRITES the
whole word incl. byte-1 → WAIT → IRQ → host reads clean st ≤ 0xff. That is why
every logged `st=` is ≤0xff and why only a ≤5 ms POLLER between commands can
catch the stamps (H13 premise holds; R11 "transient" audit confirmed).

## 4. Dispatch ENTRY refinement (corrects R12 §2 wording)

The stamp cascade 0x67–0xf6 has **ZERO static branch in-degree** (verified: only
internal chain edges 0x69→0x73→0x78→0x7e→0xbf→0xcd→0xde→0xe6→0xea→0x20d), and
the phase-2 head 0x62–0x66 statically routes only bif→0x699 or b→0x266 idle.
Yet its five service handlers are each fed ONLY from the cascade (0x20d←0xeb,
0xa56←0x71, 0xaca←0x76, 0xc92←0x7b, 0xd58←0xe9) and empirically live (st=05
parks 0x716–0x728 downstream). Resolution found in the preamble: **0x0b–0x24 is
the AMRISC interrupt vector table** (entries bif→0x738, b→0x0b, b→0x3e1,
b→0x282, b→0x5f), and the mcu reprograms **MINT_VEC_BASE (0xcc08) from
SCRATCH_I at 0xf48–0xf49** (`LD r8 [0x348]; ST r8 [0xc08]!`). So the dynamic
part of the dispatch is vector-driven entry into the cascade, not a compare
chain — R12's "linear compare chain" is accurate only for phase-1
(0x44/0x59/0x5b bif→0x906/0x8e5/0x864) + the single static phase-2 arm 0x699.
SCRATCH_I = NAL_SEARCH_CTL is host-written (codec_hevc.c:44, vh265.c:727) —
the host therefore indirectly controls the vector base; a wrong NAL_SEARCH_CTL
value at the 0xf49 re-arm could relocate the vector table into garbage =
unexplored hazard class (do NOT experiment blind; note for the board loop).

## 5. v0.4 portability (H3 roll)

Relocation-robust staging-class histogram: SAME for cmd-echo ×1, all const codes
(0x0/0x8/0x20), every copy source except +LD[0x94], and every computed op/A
class except +op1e A=0x35. The dump cluster relocated to the OVERFLOW region
0x1074–0x1092 (11 sites = blob_12's 0x652–0x670 count, byte-parallel) —
re-confirms R11 handler provenance. **The H13 decode table ports to an H3 v0.4
roll unchanged** (values identical, sites shifted); v0.4 cmd-echo head moved to
0xe1 (cascade entry after WAIT@0xd6).

## 6. Queue effect (R5 hygiene)

- H13: expected-observables SHARPENED (this table + sibling-slot upgrade + the
  "all-zero byte-1 ⇒ vector-entry theory wrong" negative criterion). No NEW
  board hypothesis — H13 already carries it.
- H3: add decode-table portability note (v0.4 stamps identical vocabulary).
- NEW offline residue: (a) what value does SCRATCH_I hold at the 0xf49 re-arm
  during a real run (tracer can log it — it is already in the poll set as 0xc348);
  (b) op1e exact semantics (DMEM-indexed extract inferred, not proven);
  (c) v0.4-only op1e A=0x35 + LD[0x94] stamps = new telemetry sites on v0.4.
