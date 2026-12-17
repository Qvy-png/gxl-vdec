# R24 — DECODE_SIZE (0xc35c) full-access re-audit (entry 28 deepening)

R23 §7 designated residue: the Dec-10 claim "uCode never reads DECODE_SIZE 0xc35c
(ISA-scanned)" died when R23 found golden 0x3ee reading it under the M1 masked-byte
model. T3 (host DECODE_SIZE=lvl per 5-kick, 1/3 REGRESSION) and the Dec-10
"DECODE_SIZE accumulation in write_data (outputs=0)" FAILED entry were both filed
DEAD on that premise. This step re-audits every access under the final address model
and adjudicates whether any read GATES on the watermark or merely snapshots it.

Method: `scripts/mc_r24_decodesize.py`. ISA gate re-passed first (file(1)="data",
top4==0 on all words ×3 images — critical rule). Census = all sites with
`imm16 & 0x7fff ∈ {0x35c..0x35f}` (4 byte lanes), split read class {0x18,0x19,0x1f,0x20}
vs write class {0x24..0x2f}; per-site ±window disasm + downstream consumer scan;
reachability under the R17 final model; mpc corpus proximity (2249-sample blob_12-era
corpus); vendor host + our-port write discipline.

## 1. Census

| image | reads | writes | old-A-convention hits |
|---|---|---|---|
| golden  | 5: 0x2d1, 0x3ee, 0x736, 0x756, 0xdbf | 0 | **0** |
| blob_12 | 5: 0x2c9, 0x3e2, 0x712, 0x72f, 0xd72 | 0 | **0** |
| v0.4    | 6: 0x318, 0x432, 0x6f2, 0x714, 0x722, 0xe28 | 0 | **0** |

The old-convention control count of exactly 0 fully explains the Dec-10 "never reads"
claim: it was a scan artifact of the superseded A[21:9] field, not a real absence.
Zero mcu WRITES ×3 confirms DECODE_SIZE is a pure host→mcu counter (vendor host
discipline vh265.c:3582 reset / :9121 feed += / :9205 config += / :9569 seek reseed —
all replicated by our port's `codec_hevc_add_decode_size`).

## 2. Five site classes (byte-parallel across images, relocated)

**Class 1 — dead-region latch snapshot** (golden 0x2d1 / blob_12 0x2c9 / v0.4 0x318):
inside the dead cascade/idle-head run (unreachable under the R17 model, zero corpus
hits). LD → ST to MSP-mirror/private cell. Cold.

**Class 2 — vector +0x15 stamp, INSIDE the wall spin** (golden 0x3ee / blob_12 0x3e2 /
v0.4 0x432): this is the R14 "+0x15 DECODE_SIZE→CPU_TRACE stamp" entry, and R17 named
its continuation (0x3ef-0x3f1 blob_12) as one of the two observed wall hot-spins
(STREAM_RD-ack re-serve). Consumers: LD SCRATCH_N → **ST CPU_TRACE 0xce00** (blob_12,
v0.4) — pure telemetry. **GOLDEN DELTA: golden stores it to IMEM_DMA_CTRL 0xcd00
instead** (see §4). No branch consumes the value in any image.

**Class 3 — VLD-refill transit latch** (golden 0x736 / blob_12 0x712 / v0.4 0x6f2):
reachable, LIVE corpus hits at blob_12 0x712-0x71a (16 samples — handler-D re-poll
window, R12). Consumers: ST to private cell (blob_12 0xd500, v0.4 0xda00); golden
additionally ST r4 → **HEVC_SAO_VERSION 0xd800** = H6-class alias kick with the
watermark value. The adjacent PARSER_RESULT_1/PARSER_CMD_SKIP_0 stores consume a
LATER STREAM_LEVEL reload of the same register (r4 overwritten at 0x716/0x6f6), not
DECODE_SIZE. No gate.

**Class 4 — done-handler staging** (golden 0x756 / blob_12 0x72f / v0.4 0x714 AND
0x722 — v0.4 has the pair duplicated): reachable, LIVE corpus hits (0x726-0x732:
18 samples). LD SHIFT_BYTE_COUNT + LD SCRATCH_N → ST cells 0xc600/0xc500 + ALU
staging immediately before a WAIT. Flag does not survive the WAIT/RTI boundary; no
branch consumes it. v0.4's second site (0x722 → cell 0xc500) is the only NEW read
site in the whole delta surface — cold-adjacent staging, H3-relevant only as a
park-window witness (0x722 has no blob_12 counterpart).

**Class 5 — cold handler echo** (golden 0xdbf / blob_12 0xd72 / v0.4 0xe28):
reachable but ZERO corpus hits (cold under our protocol). Consumers:
- golden/blob_12: **ST full-word DECODE_SIZE → DEC_STATUS 0xc300** — if this handler
  ever fires, the host's DEC_STATUS readback is polluted with `dsz & 0xff` (a
  plausible source of "impossible" st nibbles in future logs — check DECODE_SIZE
  before believing a weird st= value from this class).
- v0.4: writes go to **PARSER_VERSION 0xc400 + MPRED_VERSION 0xc800** instead =
  H6-class alias kicks (v0.4 turns the DEC_STATUS echo into version kicks — a real
  behavior delta in a cold handler; H6 observables may fire on a v0.4 roll that
  never fire on blob_12).

## 3. Verdict: no watermark gate exists — T3 verdict STANDS on new grounds

No read site in any image feeds a compare/branch: every consumer is a store
(telemetry latch, CPU_TRACE, private cell, version-kick, or DEC_STATUS echo). The
mcu never blocks on DECODE_SIZE ⇒ host watermark discipline cannot unstick the
parser-core wall ⇒ T3's DEAD verdict and the Dec-10 "accumulation" FAILED verdict
stand — but as *no-gate*, not *no-read*. T3's 1/3 regression on a blob_12-era board
is boot lottery (reads inert), consistent with the harness rule that single-roll
deltas are noise.

## 4. GOLDEN IMEM self-corruption hazard (new, code-side flag for board loop)

chewitt's loader (external/chewitt-amvdec/amvdec_hevc.c:100) pins IMEM_DMA_CTRL
semantics: write `0x8000 | (7<<16)` = START, poll `& 0x8000` = busy. Bit 15 is the
DMA start/busy bit. Golden class-2 stores the RAW DECODE_SIZE value into
IMEM_DMA_CTRL — any watermark ≥ 0x8000 (i.e. >32 KB fed — every real run) sets
bit 15 ⇒ **spurious IMEM reload from stale ADR/COUNT = the mcu overwrites its own
instruction memory**. Consequences:

1. Candidate mechanism for the mislabeled-blob incident ("earlier vendor
   gxl_hevc.bin was a MISLABELED copy of mainline — its 0/5 result was invalid"):
   vendor_mc=1 host discipline (watermark live) + golden fw = class-2 handler fires
   in the STREAM_RD-ack path → IMEM corruption → 0 outputs. Consistent, not proven
   (whether golden's +0x15 vector fires under the mainline protocol is unmeasured —
   no golden-era mpc corpus exists).
2. **LATENT BUG in our port**: the esparser feed hook (esparser.c:405-410) calls
   `add_decode_size` for EVERY HEVC feed, NOT gated on `hevc_vendor_mc`. A
   mainline-protocol run (vendor_mc=0) on golden fw therefore accumulates the
   watermark and arms the class-2 corruption path. Current fleet is safe only
   because blob_12 is deployed everywhere. RECOMMENDED ko change for the board
   loop: gate the feed hook (and the config_decode_size call sites) on
   `hevc_vendor_mc` — one-line, no behavior change on the sanctioned pairing.

## 5. Queue effects

- **H13 note (no new hypothesis, R5 hygiene)**: 0xce00 slot 0 on a vendor-mc run is
  the DECODE_SIZE echo per STREAM_RD-ack — a nonzero, monotonically-climbing 0xce00
  is a free witness that our feed watermark hook is live; on golden it would instead
  land in IMEM_DMA_CTRL (do NOT test golden+watermark — §4).
- **H3 addendum**: v0.4 class-5 writes PARSER_VERSION/MPRED_VERSION kicks where
  blob_12 echoes DEC_STATUS — H6 observables (0xc400/0xc800 readback ≠ reset
  default) become POSITIVE predictions on a v0.4 roll, and v0.4 gained one new
  class-4 staging read (0x722). Neither changes the park predictions.
- Dec-10 "uCode never reads 0xc35c" formally retracted wherever it still stands
  (skill state file + codec_hevc.c:1958 comment claims "mainline mc never reads
  it" — golden reads it 5×; the comment should say "never gates on it").

## 6. Residues (offline, low priority)

- Whether golden's +0x15 vector entry actually fires under the mainline protocol
  (needs a golden-era mpc corpus — no board logs exist; NOT worth a board roll).
- op11 A=9 predicate semantics (carried from R18/R23 — class-4 ALU staging shape
  `op1111 r4 [0xc064]` recurs here; still needs the ALU flag model).
- Handler class-5 identity: which DEC_STATUS command arms the 0xd58/0xe28 block
  (cold in all our protocols — revisit only if a v0.4 roll parks near it).
