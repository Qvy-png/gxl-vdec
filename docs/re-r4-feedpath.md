# R4 — feed-path diff: vendor mcu feed/handshake vs our mainline port

Executed 2026-12-10 (hevc-re-loop tick 8), offline on fatbird.
Sources: vendor `vh265.c` (khadas 1bd6972c, scratch `~/.hermes/cache/scratch/hevc-re/`),
`decoder_common.ko` disasm (`~/Code/tvbox-extract/deccom.dis`), blob_12 fw via
`scripts/mc_r4_waitflag.py`, our `codec_hevc.c` @ HEAD.

## 1. Vendor handshake lifecycle (the authoritative sequence)

`HEVC_WAIT_FLAG = HEVC_ASSIST_SCRATCH_E = 0xc334` (vh265.c:684). Full WRITE site list:

| site | fn | write | when |
|---|---|---|---|
| vh265.c:8565 | `vh265_prot_init` | `= 1` | session start |
| vh265.c:5174 | `hevc_slice_segment_header_process` | `\|= 0x2` | every accepted slice header (task ctx) |
| vh265.c:7967 | ISR, zero-dims guard | `&= ~0x2` + `DEC_STATUS=0xff` + MAIN_REQ | skip AU |
| vh265.c:8055 | ISR, bufmgr-skip else | `&= ~0x2` + `DEC_STATUS=0xff` + MAIN_REQ | skip AU |
| vh265.c:7167/7228 | `hevc_recover` | `= 1` … `&= ~0x2` + `0xff` + kick | HW-recover tail |

Normal-path commands NEVER touch WAIT_FLAG:
- parse-next echo-back: `DEC_STATUS = parse_type(4/6/7)` + MAIN_REQ (7774) — no WAIT_FLAG write
- decode command: `DEC_STATUS = 5` + MAIN_REQ (8025) — no WAIT_FLAG write

⇒ **Vendor steady state: WAIT_FLAG = 0x3 from the first accepted slice until EOS/recover.**
bit1 clear + ACTION_DONE is precisely the "skip this AU, search next startcode" signal.

`PARSER_INT_CONTROL`: written ONLY by `hevc_init_decoder_hw` (3539/3549) with
`(3<<29)|(2<<26)|(1<<24)|(1<<22)|(1<<7)|(1<<4)|(1<<0)` = **0x69400091**; the 8814
bit15-OR block is inside `H265_DEBUG_FORCE_CLK` (dead knob, consistent with R3 §4).
The esparser feed (`write_data`) touches NEITHER WAIT_FLAG nor INT_CONTROL — the
feed path is pure vififo WP/level discipline; all handshake lives in the ISR/config
layer. `amhevc_start/stop` (decoder_common.ko) = MPSR/CPSR only, no WAIT_FLAG.

## 2. MCU side: exactly 2 SCRATCH_E reads, both at the LMEM gate

`scripts/mc_r4_waitflag.py` on blob_12: loads of DM imm 0x334 at **0x531** and
**0x568** — one subroutine region, near-identical blocks (mmu/non-mmu or two
call-sites). Both: `LOAD r8,[0x334]` → bit-op pair (op08 B=8, op15 B=2, op08 B=2 —
B = bit-position per ISA notes; bit2 field ops consistent with a bit1 test) →
`LOAD 0xd44/0xd48/0xd40` = **LMEM_DMA_ADR/COUNT/CTRL triple** → store 0x3e01.
The 0x568 entry follows a WAIT (0x564) after a self-branch halt (0x562).
MCU never WRITES SCRATCH_E (R2 §5: 0 writes, 2 reads ✓).

⇒ WAIT_FLAG bit1 is a **host→mcu signal sampled during the LMEM/frame-write phase**,
not host-internal bookkeeping. (Micro-semantics of op08/op15 still unknown — do not
over-claim; the structural pairing SCRATCH_E-read → LMEM_DMA-read is the fact.)

## 3. Our port: where we deviate

| our site | vendor counterpart | verdict |
|---|---|---|
| :986 INT_CONTROL 0x69400091 | init_decoder_hw | ✓ identical (P6 live-verified pis=69400091) |
| :1021 prot-init `=1` | prot_init | ✓ |
| :1919 `|=BIT(1)` in process_segment (5-kick) | set at slice-header (5174) | ✓ same window (before decode cmd) |
| :2541 parse_next_kick `&= ~BIT(1)` then DEC_STATUS=4 | **none — vendor never clears on parse-next** | ✗ **DEVIATION** |
| :3345 ff-ladder re-kick `&= ~BIT(1)` then DEC_STATUS=4 (recheck<20) | none for the 4-kick rungs | ✗ **DEVIATION** |
| :3347 ACTION_DONE rung (recheck≥20) clears first | skip path clears + 0xff | ✓ faithful |
| :3477 ISR non-slice clear | gated `!hevc_vendor_mc` | ✓ inert in vendor mode |
| :3679 isr_body storm path clear | no vendor equiv | ✗ deviation (storm-only) |

Call-graph: `codec_hevc_vendor_done` → `codec_hevc_parse_next_kick` (direct when
`hevc_p8a_swait_ms=0`, and on P8a FALLBACK) — so **every vendor-mode parse-next
clears bit1**. Net effect: our mcu samples WAIT_FLAG=**1** (bit1 clear) during the
parse phase, where the vendor's mcu always samples **3**. If bit1 gates decode-vs-skip
or the LMEM path at fw 0x531/0x568, we are signaling "skip" in the one phase the
vendor never does — a candidate contributor to the hollow-done / parser-freeze wall
that H7's nibble-4 consumption alone may not cover.

Fold-in of R3 §6 pre-answer: the OTHER feed-path delta remains the
completion-consumption context (stale 0x504 level consumed as done) — already
queued as H7 (ko built: h7-7bb9177f).

## 4. Negative results confirmed (do not re-derive)

- WAIT_FLAG/INT_CONTROL are NOT wrong *values* at the wall (P6: wf=1, pis=69400091
  both match prot-init) — the diff is the **lifecycle timing of bit1**, invisible to
  a park-time snapshot: vendor would show wf=3 at the same park.
- Feed path (esparser write_data) has zero mcu-handshake content on BOTH sides —
  the lvl=12B .136 stall was board-level VDEC fault (board dropped for HEVC), not
  a feed-protocol delta.

## 5. Published hypothesis

→ H10 in RE-ROADMAP HYPOTHESIS QUEUE (vendor-mode sticky bit1).
