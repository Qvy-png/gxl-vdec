# R15 — parser-cmd program ISA decoded; mcu↔parser-core interface is bigger than assumed (entry 19, 2026-12-11)

Deepening step (checklist R0–R14 closed; H12/H14 are board-loop rungs). Target: the
16-bit parser-command ISA of the 37-word program written to PARSER_CMD_WRITE — the
microprogram whose frozen execution (pcst=0xa41f03e0) IS the wall. Web prior-art
search: NONE (no public decode exists; vendor trees carry the table without
comments). Inputs: vendor vh265.c:611-660 + regs/hevc_regs.h, mainline
codec_hevc_common.c:16 (byte-identical table), mcu fw ISA scan (scripts/
mc_r15_parsercmd.py), 341 pcst samples from testdata/ board logs, chewitt
codec_av1.c (only public consumer of the MEM_* window).

## 1. Field model: cmd16 = op[15:12] | svc=bit12 | sm[11:10] | arg[9:0]

PROVEN anchors:
- The mcu tests the fetched command with mask 0x1000 (bit12) at both CMD_FETCH
  sites (golden 0x13c/0x2f0, blob_12 0x12e/0x2e4: `LI r8,0x1000` adjacent to
  `LOAD r8,[0xc450]`) ⇒ bit12 = "MCU service call" flag.
- pcst_hi values from 341 board samples map onto table words exactly for 3 of 4
  observed classes: 0x8401=idx1 (healthy ×8), 0x8410=idx26 (×24), 0xFC00=idx35
  (END, ×13). The wall 0xa41f = idx 34 (0xA40E) with arg field live: 0x0E→0x1F.
- Under [15:12] split the svc set = odd ops {1,9,7,15}: idx 4,5,7,9,14,18,19,35,36
  (9 call points); non-svc = {0,2,8,A}: 28 commands. Consistent partition.

Program map (op/sm/arg; [svc] = mcu call):
```
 0 0x0401 op0 sm1 a0x001   19 0x1C00 [svc] op1 sm3
 1 0x8401 op8 sm1 a0x001   20 0x840F op8 sm1 a0x00F
 2 0x0800 op0 sm2          21 0x8407 op8 sm1 a0x007
 3 0x0402 op0 sm1 a0x002   22 0x8000 op8 sm0
 4 0x9002 [svc] op9 sm0    23 0x8408 op8 sm1 a0x008
 5 0x1423 [svc] op1 sm1    24 0x2000 op2 sm0
 6 0x8CC3 op8 sm3 a0x0C3   25 0xA800 opA sm2
 7 0x1423 [svc] op1 sm1    26 0x8410 op8 sm1 a0x010  <- pcst class x24
 8 0x8804 op8 sm2 a0x004   27 0x04DE op0 sm1 a0x0DE
 9 0x9825 [svc] op9 sm2    28 0x840C op8 sm1 a0x00C
10 0x0800 op0 sm2          29 0x840D op8 sm1 a0x00D
11 0x04FE op0 sm1 a0x0FE   30 0xAC00 opA sm3
12 0x8406 op8 sm1 a0x006   31 0xA000 opA sm0
13 0x8411 op8 sm1 a0x011   32 0x08C0 op0 sm2 a0x0C0
14 0x1800 [svc] op1 sm2    33 0x08E0 op0 sm2 a0x0E0
15 0x8408 op8 sm1 a0x008   34 0xA40E opA sm1 a0x00E  <- THE WALL (live a=0x1F)
16 0x8409 op8 sm1 a0x009   35 0xFC00 [svc] opF sm3   <- END (pcst 0xfc000000)
17 0x8C2A op8 sm3 a0x02A   36 0x7C00 [svc] op7 sm3   <- END2
```
Structural regularities (constrain any future semantic claim):
- op8 sm1 arg = dense small set {1,6,7,8,8,9,0xC,0xD,0xF,0x10,0x11} — 11 entries,
  consistent with FIELD SELECTORS (parser core knows the HEVC slice-header grammar;
  command N = "parse/emit field N"). RESULT_0..3 (0xc460-46c) = the field outputs.
- opA family covers all 4 submodes (sm0/1/2/3 = 0xA000/0xA40E/0xA800/0xAC00) and is
  the ONLY family with a live arg (idx 34: 0x0E→0x1F at the wall) ⇒ opA sm1 is a
  LOOP/COUNTER command — the only long-running state in the program.
- op0 sm1 big args 0xFE/0xDE (idx 11/27) are both SKIP targets (§3) — plausibly
  "flush/skip-to-end-of-NAL" markers; op0 sm2 args 0xC0/0xE0 similar.
- The two END commands are the only svc ops with bit14 set (0xF/0x7 nibbles).

## 2. Site-2 CMD_FETCH decode = bit14 → DEC_STATUS BYTE-1 step channel (R8 correction)

blob_12 0x2e4-0x2e7 (golden 0x2f0-0x2f3 byte-identical shape):
```
LI   r8, 0x1000
LOAD r8, [0xc450] CMD_FETCH
op1e r8, bit14            ; A=0xe B=14
ST?2a r8, [0xc300] DEC_STATUS
```
ST?2a = the op-0x2a lane = DEC_STATUS byte-1 (R13 step-code channel; the
host-visible st= nibble is written by ST?29 full-word sites — the LI r9,{4,5,6,0xb}
dispatch arms at blob_12 0xb31-0xb4e → common echo 0x26a/0xb40). So the fetched-command
decode feeds H13 TELEMETRY (bit14=1 ⇔ parser reached an END command), NOT the
st=4/8 parse echo. **R8 §1 "fetched cmd IS the st=4/8 echo" REFINED: the echo comes
from the DEC_STATUS dispatch arms; CMD_FETCH bit14 = end-of-program step code.**
Dead-LI caveat: whether op 0x18 at 0x2e5 is read (R14 class model; LI 0x1000 =
compiler padding, cf. proven dead `LI r12,0` at 0x145-0x14e) or a masked write-strobe
is UNRESOLVED offline; H15 observation settles it (if CMD_FETCH readback ever shows
0x1000, direction=write).

## 3. SKIP_CFG = resume-index byte lists (LE)

SKIP_0=0x0000090b → {11, 9}; SKIP_1=0x1b14140f → {15, 20, 20, 27};
SKIP_2=0x001b1910 → {16, 25, 27, 0}. All < 37 ⇒ table indices. Targets cluster on
the two op0-sm1-big-arg commands (11, 27), field-read commands (15/16/20 = 0x8408/
0x8409/0x840F) and idx 0/25/9. Consistent with "on skip condition K, resume program
at index X" (vendor writes them once at init, vh265.c:3589-3591 = our P10 re-send).

## 4. The mcu↔parser-core interface is RICHER than any prior entry assumed

Full-window scan (blob_12 + golden identical shape): the mcu references
SLICE_INFO 0xc444 (×3), CMD_WRITE 0xc448 (×1, DMEM-form 0x0a12), CORE_CTRL 0xc44c
(×2 DMEM-form), CMD_FETCH 0xc450 (×2), LCU_INFO 0xc458 (×4), HEADER_INFO 0xc45c
(×6), PARSER_INT_STATUS 0xc484, PICTURE_SIZE 0xc48c (×3), HEADER_INFO2 0xc494,
QUANT_READ 0xc498, **MANUAL_CMD 0xc4ac (×4: blob_12 0x29a/0x29d/0x2aa/0x2ad)**,
**MEM_RD_ADDR 0xc4b0 / MEM_WR_ADDR 0xc4b4 / MEM_RW_DATA 0xc4b8 (cluster
0x3f5-0x418)**. The MEM cluster shape: `LI r9,0x20; ST/ld MEM_WR_ADDR` then
`LI r9,0x48; MEM_RD_ADDR` then reads of MEM_RW_DATA ×2 with WAIT between ⇒ the mcu
shuttles parsed fields between the parser core's INTERNAL MEMORY (cells 0x20/0x48)
and its own DMEM/RPM staging. This is the RPM data path, not just a debug port.
MANUAL_CMD sites: `LI r9, 0x1483` adjacent to two MANUAL_CMD accesses (0x299-0x29d,
0x2a9-0x2ad) — 0x1483 is itself a well-formed cmd16 (op1 [svc] sm1 arg 0x083):
**the mcu injects a manual parser command** (write-then-poll or poll artifact —
same direction caveat as §2). Vendor HOST never touches MANUAL_CMD/MEM_* for HEVC
(grep vh265.c: zero refs); chewitt's AV1 codec IS the public proof the MEM window
works (codec_av1.c:508-512 writes ref hints/sizes/idx via MEM_WR_ADDR+RW_DATA).

## 5. Wall interpretation + new observability

The wall = parser core stuck INSIDE opA-sm1 (idx 34, the loop command), arg live
0x0E→0x1F (5-bit max — counter saturation candidate), substate 0x3e0=992, NOT a
svc command ⇒ parser core waits on an internal resource (shift bits? CABAC/quant
data? its own memory shuttle?), while the mcu is properly WAIT-parked (R8/R12).
P10 (H12) resets the whole block blind; we can now WATCH it first:

**H15 (NEW, read-only, gates+informs H12): parser-window snapshot at park.**
Extend the h13-session v2 in-session poller with the parser-core window:
0xc444/0xc450/0xc454/0xc458/0xc45c/0xc460/0xc464/0xc468/0xc46c/0xc484/0xc48c/
0xc494/0xc498/0xc4ac/0xc4b8 (READS ONLY — do NOT write MEM_RD_ADDR/MEM_WR_ADDR/
MANUAL_CMD from the host; pointer registers, mcu owns them). Expected observable
at a p9-class park (pcst=a41f03e0): which of RESULT_0-3/SLICE_INFO/LCU_INFO/
QUANT_READ/MANUAL_CMD are nonzero/frozen vs their healthy-run values ⇒ names the
resource idx-34 waits on; CMD_FETCH readback settles the §2 direction question
(0x1000 ⇒ write-strobe model wins). Board: board-D-wifi (in-session reads only, H13
power-window rule applies; board-A forbidden per work-entry-80 precedent).

## 6. Residue (non-blocking)
- op0/op8/opA exact semantics (field-selector table = parser core RTL, unreachable
  offline); arg live-vs-programmed only proven for opA sm1.
- op 0x18 vs 0x19 direction at MANUAL_CMD/CMD_FETCH sites (H15 settles).
- substate lo-16 model (0x36/0x13/0x3e0) — per-op internal counters, unmodeled.
- The 37-word program is HOST-provided (CMD_WRITE at init), NOT part of the fw
  image ⇒ identical for blob_12/golden/v0.4 rolls; all R15 results port unchanged
  to the H3 roll (only the mcu service code differs, and its fetch/MEM sites are
  shape-identical per R1').
