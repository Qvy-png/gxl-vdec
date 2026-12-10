# R2 — MCU register-write trace: per-state write-sequence graph

Executed 2026-12-10 (hevc-re-loop tick 4, fatbird-only). Target: `blob_12` (deployed
gxl_hevc.bin, md5 7add9348). Method: static AMRISC disasm under the validated
address model, wait-instruction + branch-target segmentation, local constant/cell
propagation; register naming from mainline `hevc_regs.h` + the vendor GXL 4.9
`hevc_regs.h` (khadas/linux @1bd6972c, fetched to scratch — 721 defs, far more
complete than mainline for the 0xc800+ window).

## 1. Address model (re-validated, two prior confusions resolved)

- Instruction fields: `op[27:22] A[21:9] B[8:5] r[4:0]`; **imm16 = (w>>6)&0xffff =
  the byte address/operand** (NOT A alone — A = imm16>>3). Loads = ops 0x18/0x19 with
  bit15 clear, addr = imm16; MMIO stores = ops 0x24–0x2f with bit15 set, byte addr =
  0xc000 + (imm16 & 0x7fff); DMEM stores = same ops, bit15 clear, imm16 < 0x300.
  Word-aligned imm = register access; unaligned = ALU/bitfield (regmap-doc guard holds).
- `ISA.md`'s "A=0x1060 → DRAM 0xd180 hottest" reading is a **superseded artifact**:
  A=0x1060 is just imm16=0x8300 (DEC_STATUS store) shifted. The imm16 model is the
  validated one (CMD_FETCH reads at blob_12 0x12f/0x2e5 match the regmap doc).
- **LI = op 0x1a, value = A field** (13-bit). Proof: [0xb3b] `LI r9,4` → [0xb40]
  `STORE DEC_STATUS(r9)` = the runtime-observed parse_type=4 echo.
- 64 `wait` instrs (word 0x0cc00000) — the mcu's blocking points; segments between
  waits/branch-targets are the natural "state" units used below.

## 2. Write inventory (212 aligned MMIO stores)

| window | hosts-visible? | stores | meaning |
|---|---|--:|---|
| 0xc300 SCRATCH | yes | 55 | DEC_STATUS echoes ×45 + RPM ptr (SCRATCH_1 ×3) + SCRATCH_2/4/8/9/I/N |
| 0xc400 parser | yes | 39 | PARSER_VERSION ×19, STREAM_START_ADDR ×14, STREAM_RD_PTR, STREAM_LEVEL ×2, SHIFT_STARTCODE ×2, SHIFT_EMULATECODE |
| 0xc800 MPRED | yes | 8 | MPRED_VERSION ×6(!), CTRL1, PIC_SIZE_EXT ×2, DBG_MODE0, DBG2_DATA_0 |
| 0xcc00 amrisc | yes | 4 | MSP ×2 (stack init), MINT_VEC_BASE, IMEM_DMA_CTRL ×4, IMEM_DMA_COUNT |
| 0xce00 CPU_TRACE | yes | 9 | vendor trace tags present in shipping fw |
| 0xd000 HEVCD | yes | ~10 | IPP/ANC staging incl. MPP_WEIGHT_ADDR ×4 |
| 0xc200–0xc2fc | **undefined in ALL vendor headers** | 22 | GAP: c200 ×13, c204 ×4 — mcu-private or alias (see F5) |
| 0xc500–0xc7fc | undefined in all headers | 44 | PRIV: c500 ×20, c600 ×9, c700 ×9 — mcu-private scratch/DMEM alias |
| 0xca00–0xcbfc, 0xcf00+ | undefined | ~15 | PRIV: ca00 ×7 etc. |

**Zero stores to MBOX0/1 (0xc1c0/0xd0), MBOX_CLR, or MCPU_INTR_REQ (0xcc14).**

## 3. Per-state write-sequence graph (echo segments; reads = gates consulted)

Main dispatch: DEC_STATUS read at seg 0x61/0xab (after wait@0x26) + 10 more sites.

| seg | echoes | reads (gates) | writes in order | role |
|---|--:|---|---|---|
| 0x12a | 1 | **CMD_FETCH**, LCU_START, MPRED_CTRL0, SAO_CTRL0 | PRIV_c500 → SCRATCH_0 → MPRED_PIC_SIZE_EXT → PARSER_VERSION | decode-start handshake (programs MPRED+SAO geometry) |
| 0x15c | 1 | MPRED_PIC_SIZE, TILE_START, SAO_CTRL0/TILE_START | SCRATCH_0 → STREAM_START_ADDR ×2 | per-picture geometry + stream reposition |
| 0x16e | 1 | **MPRED_INT_STATUS**, tile sizes, DBLK_CFGA | STREAM_START_ADDR → SCRATCH_0 | **motion-comp done poll** |
| 0x1d4 | 1 | CABAC_CONTROL, IPP DBG/Top regs | STREAM_START_ADDR → CPU_TRACE → PRIV_c500 → SCRATCH_0 | IPP post-processor config |
| 0x2ce | 3 | **CMD_FETCH**, DEC_STATUS, LCU_INFO, LCU_START, SHIFT_STATUS | PRIV_c504 → SCRATCH_0 ×3 | **parse-event dispatcher** (the two-phase echo hub) |
| 0x90e/0x928 | 1+1 | IQIT_SCALELUT_IDX ×3, SHIFTED_DATA | GAP_c200 → SCRATCH_0 / CPU_TRACE → MPRED_DBG_MODE0 → SCRATCH_0 → PRIV_c700 | scaling-list programming |
| 0xb13 | 1 | PARSER_PICTURE_SIZE, SHIFTED_DATA | STREAM_START_ADDR → PRIV_ca00 → **SCRATCH_0=4** | **slice-header parse echo (CODED_SLICE_SEGMENT)** |
| 0xb6b | 2 | IPP FRMCONFIG/TILECONFIG1, SHIFTED_DATA | CPU_TRACE → SCRATCH_0 ×2 → PARSER_VERSION | IPP frame config + echo |
| 0xc01 | 2 | SHIFTED_DATA | PRIV_cf00 → SCRATCH_0 → IMEM_DMA_CTRL → PRIV_c500 ×2 → CPU_TRACE → SCRATCH_0 | error/reset path (touches own IMEM DMA!) |
| 0xd17 | 3 | SCRATCH_N, SHIFTED_DATA | PRIV_c600 ×2 → PRIV_ca00 ×2 → SCRATCH_0 ×2 → PRIV_c710 → SCRATCH_0 → PRIV_c700 | **decode-completion bookkeeping** (richest echo cluster) |
| 0xdbf | 2 | SHIFTED_DATA, SHIFT_COMMAND | SCRATCH_0 ×2 → PRIV_c500 ×2 → STREAM_RD_PTR | VLD refill + rd-ptr repair |
| 0xe87 | 1 | CABAC_CONTROL, PARSER_HEADER_INFO, SHIFTED_DATA | PRIV_c500 ×2 → SCRATCH_0 | header parse tail |
| 0xf3a | 1 | **SAO_INT_STATUS**, SCRATCH_I | PRIV_ca00 → MINT_VEC_BASE → MPRED_CTRL1 → SCRATCH_0 | **SAO done poll** |
| 0xa6d | 1 | SHIFTED_DATA | MSP → SCRATCH_0 | stack restore + echo |
| 0x736 | 1 | — | SCRATCH_0 → IMEM_DMA_COUNT | fw-reload adjacent (dormant?) |

VLD hot loop = the 13 SHIFTED_DATA-reading segments (matches 120 reads).

## 4. Key findings

- **F1 — event signaling is instruction-driven, not register-driven.** The mcu never
  writes MBOX0/1 or INTR_REQ; the `wait` instr (×64) is the hardware handshake:
  halting in `wait` asserts the idle level (matches the observed "INTR_REQ 0x100
  re-asserts whenever idle, not W1C-able"). Corollary: a host-side "wake the mcu"
  probe must act on MAIN_REQ/CMD_FETCH, never on mailbox regs.
- **F2 — the mcu repositions the parser stream itself**: 8 STREAM_START_ADDR writes
  across 6 segments (parse, geometry, rd-repair paths). Host "rewind" theories must
  account for mcu-owned repositioning.
- **F3 — decode completion is POLLED by the mcu, in mcu code**: MPRED_INT_STATUS
  (seg 0x16e + 5 more), SAO_INT_STATUS (0xf3a + 4), LMEM_DMA busy (9 segments).
  The vdone-vs-output question (R3) is therefore answerable at segment granularity:
  which of these poll segments must be entered for the SCRATCH_1 RPM post + echo.
- **F4 — LMEM_DMA registers EXIST on GXL** (vendor GXL header defines 0x3350–0x3353)
  and the mcu polls CTRL/ADR/COUNT as a triple in 9 segments. The skill note
  "GXL has NO LMEM DMA registers" is too strong — correct statement: mcu only READS
  them; host-side WRITES to the busy bit were the observed hang. Update skill.
- **F5 — the 0xc200/0xc500/0xc600/0xc700/0xca00 windows are undefined in every vendor
  header** (hevc/vdec/dos/amrisc/parser all checked) → mcu-private scratch/DMEM alias,
  host-invisible. They carry 100+ stores (dispatch state, ref lists?) but cannot be
  observed from the host — do not chase them with register pokes.
- **F6 — writes to read-only "version" regs** (PARSER_VERSION ×19, MPRED_VERSION ×6):
  either version regs are write-alias kicks on GXL, or the values are dead stores.
  Cheap board check: read 0xc400/0xc800 after decode — if they changed, they're live.
- **F7 — the shipping fw contains CPU_TRACE writes** (0xce00 ×9) — vendor's own
  trace hooks are live in blob_12; a board tracer sampling SCRATCH_G/H + CPU_TRACE
  can decode handler entry without patching the fw.
- **F8 — two mcu segments touch IMEM_DMA regs** (0xc01 error path writes CTRL; 0x736
  writes COUNT) — fw self-reload paths exist in code; consistent with the vendor
  stop/loadmc/start cycle being fw-faithful. Dormant on the normal path.

## 5. Vendor vh265.c cross-check

Host commands (WRITE_VREG DEC_STATUS): parse_type echo-back (7774), SLICE_DAT=5,
SEI_DAT_DONE=0xd, DISCARD_NAL=0xf0, ACTION_DONE=0xff, 0 at init (3569) — exactly the
value set the mcu dispatch consumes. WAIT_FLAG (SCRATCH_E) is host-only (mcu: 0 writes,
2 reads) ✓ matches skill. ISR reads DEC_STATUS + SCRATCH_1 (RPM ptr) — the mcu's
SCRATCH_1 stores (×3, segs 0xb7/0x282/0xf54) are the RPM-pointer handoff points.

## 6. R3 handoff (candidate gates for vdone-without-output)

Current wall: outputs=0, vdone=195, dpb=0 — HW fires vdone but no pic emerges.
From the graph, the mcu's output bookkeeping requires entering seg 0x16e (MPRED
done poll) and/or 0xd17 (completion cluster) and posting SCRATCH_1. Candidate gates:
1. parse dispatcher 0x2ce never re-entered after the wall → no 4-kick consumed →
   0x16e/0xd17 unreachable (testable via CMD_FETCH non-zero at park).
2. MPRED_INT_STATUS poll spins on a bit the host never arms (MPRED_CTRL0/INT_EN
   host-side gap — mainline meson-vdec does not program MPRED_INT_EN at all).
3. LMEM_DMA busy poll spins forever because host never programs the LMEM DMA
   transfer the mcu waits on (F4 — regs exist; who sets them up on the vendor path?).

## 7. Artifacts

- `scripts/mc_regwrites.py` — this analysis (segmentation + graph generator)
- scratch: `~/.hermes/cache/scratch/r2/` (vendor headers h1/vdec/dos/amrisc/parser,
  graph4.json = full 212-store + 300-load inventory)
