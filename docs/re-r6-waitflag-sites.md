# R6 (deepening) — WAIT_FLAG sampling-site correction: 0x531/0x568 is SCALELUT, true sites are 0x7c6/0xf2d

Executed 2026-12-10 (hevc-re work log entry 9), offline on workstation. Checklist R0–R4
already closed → bounded deepening step per loop rules, targeting the entry-8
"op08/op15 micro-semantics + LMEM_DMA triple consumer" candidate.
Sources: blob_12 + mainline golden fw, vendor `vh265.c` + GXL `hevc_regs.h`
(khadas 1bd6972c scratch), our `codec_hevc.c` @ HEAD, `scripts/mc_r4_waitflag.py`.

## 1. THE CORRECTION — R4 mislabeled the register identity

The vendor header is **word-indexed** (byte = word×4):
`HEVC_ASSIST_SCRATCH_D = 0x30cd → byte 0xc334`, `HEVC_ASSIST_SCRATCH_E = 0x30ce → byte 0xc338`.
`vh265.c:683-684`: `HEVC_SCALELUT = SCRATCH_D`, `HEVC_WAIT_FLAG = SCRATCH_E`.

R4 §1 quoted "HEVC_WAIT_FLAG = HEVC_ASSIST_SCRATCH_E = 0xc334" — that conflated the
word-index define with the byte address. **0xc334 is SCRATCH_D = SCALELUT.** The mcu's
two reads at fw 0x531/0x568 (DM imm 0x334) are therefore **SCALELUT reads, not WAIT_FLAG**.

Full DOS-window scan of both blobs (byte offsets 0x300–0x7ff):

| reg | byte | blob_12 reads | mainline golden reads |
|---|---|---|---|
| SCRATCH_D = SCALELUT | 0xc334 | 0x531, 0x568 | 0x53e, 0x575 |
| SCRATCH_E = WAIT_FLAG | 0xc338 | **0x7c6, 0xf2d** | 0x7e8, 0xf64 |
| SCRATCH_F = LMEM_DUMP_ADR | 0xc33c | 0x681, 0x699, 0x69f, 0x6a1 | (same skeleton) |

`LMEM_DUMP_ADR = HEVC_ASSIST_SCRATCH_F` per vh265.c:686 — vendor writes it at
config_work_space (3464) with `hevc->lmem_phy_addr`; our port does NOT write SCRATCH_F
(grep: zero sites) — new host-side delta candidate (see §5).

## 2. True WAIT_FLAG consumption: snapshot-to-cell, both fw skeletons identical

blob_12 @0x7c6: `LOAD r4,[0x338]` → `ST? r4,[0x702]` (local cell) → then reads
0xc458/DRAM 0x1004, more cell stores. blob_12 @0xf2d: `LOAD r9,[0x338]` →
`ST? r9,[0xf02]` → `LOAD r8,[0x810]` (MPRED_INT_STATUS — the R2-F3 SAO/decode poll
window at 0xf3a is immediately downstream). Mainline golden: same pattern at 0x7e8/0xf64
(cells 0x702/0x1002). No direct branch on the loaded value at the site — the mcu
**snapshots WAIT_FLAG into a local cell during the decode-service path** and consumes
it later (op 0x24–0x2f cell micro-semantics still TBD; do not over-claim).

Consequence for H10: the **premise survives** (vendor steady wf=0x3 vs our parse-next
clear to 0x1 is a real host→mcu delta at these sites), but the mechanism sentence
"feeds the LMEM_DMA triple" is WITHDRAWN — that was the SCALELUT site. H10 rewritten
in RE-ROADMAP; expected observable (park-time SCRATCH_E readback == 0x3) unchanged.
Both firmwares read WAIT_FLAG ⇒ the sticky-vs-clear discipline matters for the
mainline mc too; upstream's clear is paired with upstream mc, vendor mc was built
under sticky discipline ⇒ H10 stays vendor-mode-gated.

## 3. LMEM-gate closure (the entry-8 "triple consumer" question)

Region 0x500–0x5c0 full DOS inventory: reads 0x3fa–0x3ff (byte 0xc3fa–ff, undefined
gap below PARSER_VERSION 0xc400), repeated writes to 0xc408, then per block:
`LOAD r8,[0x334]` (SCALELUT buf addr) → bit-op triple (op08 B=8 / op15 B=2 / op08 B=2
on the ADDRESS — alignment/field extraction, not a flag test) → `LOAD 0xd44/0xd48/0xd40`
(LMEM_DMA ADR/COUNT/CTRL) → bit-store to 0xc3e01 (undefined in vendor header —
F5-class mcu-private) → DEC_STATUS bit-write at 0x53e/0x58c (`ST? r13,[0x8301]`).
**Verdict: the triple is a DMA-setup path keyed on the SCALELUT buffer address, not a
host-signal gate.** Host parity: vendor writes SCALELUT=buf_start (3458), our port
writes wkaddr+SCALELUT_OFFSET (codec_hevc.c:567, :916) — no deviation there.
The op08/op15 "bit-op semantics at 0x531" question resolves to: address-field
manipulation on a DRAM pointer; no WAIT_FLAG involvement.

## 4. Negative/derived facts

- mcu never READS 0xc3e00 as far as the scan shows; only stores (0x53c bit-store,
  0xf31 full store) — consistent with mcu-private mailbox-to-host scratch (F5 class).
- 0x546 reads SCRATCH_5 (0xc314) — undefined-use, F5 class, ignore.
- The 0x7c6 block sits just after a `BR1 -> 0x7e6` skip (0x7c2) — WAIT_FLAG snapshot
  is on the taken path only; branch-target in-degree in cfg_entries.txt unchanged.

## 5. New hypothesis candidate from §1 (queued as H11)

Vendor programs LMEM_DUMP_ADR (SCRATCH_F=0xc33c) at init; our port never writes it
(reset 0). The mcu reads SCRATCH_F at 4 sites clustered in the done/ff handler region
(0x681–0x6a1, adjacent to the known done-stores at 0x69d). If those reads feed an LMEM
dump/restore keyed on a zero address, frame-write bookkeeping could misbehave exactly
at decode-done — the vdone-without-output wall class. Testable on board-D-wifi as a one-line
host write in vendor-mode prot-init replica (`SCRATCH_F = workspace LMEM phys addr`).

## 6. Script

`scripts/mc_r6_scratch_sites.py` — the SCRATCH_D/E/F read-site scan + context dump
used for §1–§2 (works on any AMRISC blob; arg = fw path).
