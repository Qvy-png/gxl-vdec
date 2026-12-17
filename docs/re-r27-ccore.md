# R27 — C-core identity dossier (AMRISC debug band, second context)

Entry 31 deepening (checklist R0–R26 closed; R26 §6 designated residue: "C-core
identity open"). workstation-only; no board state touched. ISA gate re-passed first
(file(1)=data ×3, top4==0: golden 4096 / blob_12 4096 / v0.4 4311 words).
Script: `scripts/mc_r27_ccore.py`, raw census: scratch `r27-out.txt`.

## 1. What the C block IS (naming, complete)

`external/vendor-regs/hevc_regs.h` words 0x3320–0x333f (host bytes 0xcc80–0xccfc)
name a FULL structural twin of the M debug block, one word-offset apart:

| host byte | reg | host byte | reg |
|---|---|---|---|
| 0xcc80 | HEVC_CSP | 0xcca8–0xccbf | CINDEX0–7_REG |
| 0xcc84 | HEVC_CPSR | 0xccc8/0xcccc | CMIN_REG / CMAX_REG |
| 0xcc88 | HEVC_CINT_VEC_BASE | 0xccd0–0xccdc | CBREAK0–3_REG |
| 0xcc8c | HEVC_CCPU_INTR_GRP | 0xccdc/0xcce0 | CBREAK_TYPE / CBREAK_CTRL |
| 0xcc90 | HEVC_CCPU_INTR_MSK | 0xcce4/0xcce8 | CBREAK_STAUTS / CDB_ADDR_REG |
| 0xcc94 | HEVC_CCPU_INTR_REQ | 0xccec/0xccf0 | CDB_DATA_REG / CDB_CTRL |
| 0xcc98–0xcca4 | CPC_P / CPC_D / CPC_E / CPC_W | 0xccf8/0xccfc | CSFTINT0/1 |

`amrisc_regs.h` (vendor `drivers/amlogic/amports/arch/regs/`) defines CPSR/
CINT_VEC_BASE/CPC_P/D/E/W right beside the M set ⇒ same IP block, "CCPU" =
a second AMRISC core CONTEXT exposed by the HEVC block's debug unit. The same
twin pattern exists for vdec_1 (chewitt `dos_regs.h`: MPSR 0x0c04, CPSR 0x0c84)
⇒ per-VDEC-block IP feature, not HEVC-specific.

## 2. Vendor HOST usage: halt-only, never start

- `decoder_common.ko` (deccom.dis) is the ONLY vendor host user (vh265.c: zero
  C-block refs; h265ko.dis/vpu.dis: zero). Three sites, all `codec_reg_write(0,
  0x3321 /*CPSR*/, 0)`:
  - `amhevc_stop` @0xaf94: MPSR=0 → CPSR=0 → poll IMEM_DMA_CTRL(0x3340) bit15
    (confirms R24: bit15 = DMA busy/start) with 25-jiffy timeout.
  - loadmc path @~0xb36c: MPSR=0, CPSR=0, read MPSR ×2, then IMEM_DMA_ADR(0x3341)
    — halt both cores before IMEM reload.
  - vdec_release path @~0x5600: same MPSR=0+CPSR=0 pair.
- chewitt `amvdec_hevc.c` copies the discipline verbatim (HEVC_CPSR=0 at tee-path
  :67, after fw memcpy :95, `amvdec_hevc_stop_armrisc` :174) and starts ONLY the
  M core (`HEVC_MPSR=1` at :513/:563/:591). **No code path anywhere sets CPSR≠0.**
  ⇒ No evidence of a live second CPU in the vendor decode pipeline.

## 3. Mcu firmware usage: 415/415/428 sites ×3 images — heavy, symmetric

Full MMIO-class census (lane 0x10–0x16 + read 0x18–0x20 + write 0x24–0x2f, BOTH
views: mcu DM 0xc080–0xc0ff + host mirror 0xcc80–0xccff):

- Reads dominate: CINDEX5/6 ×23 (blob_12/golden; v0.4 same shape), CINDEX1–7,
  CPC_P/D/E/W, CCPU_INTR_MSK/REQ/GRP, CBREAK_STAUTS, CDB_ADDR/DATA/CTRL,
  CSFTINT0/1, CPSR ×10 (golden) — spread across dispatch/idle/done regions.
- Writes: CINT_VEC_BASE 8 word-ST + 13–14 byte-lane-ST (0xc089/0xc08a);
  CCPU_INTR_GRP ×1; CMIN ×2 + CMAX ×2 (word) + byte-lane STs at 0xc0c9/ca
  (CMIN bytes 1–2); CSP ×1; CBREAK_CTRL ×1 (v0.4 ×3); CPC_W ×1 (0xc0a4,
  op2a B=9 r=6 — feeder `none` = register live-in).
- **The two config-looking writes are status exports** (byte-parallel golden
  0x2c2-0x2d2 ≡ blob_12 0x2b5-0x2c3, inside the idle/dispatch arm chain):
  - `op19 LD [0xc478] → op2f ST [0xcc80]` = **CSP ← HEVC_CABAC_LEFT_INFO**
  - `op19 LD [0xc35c] → op2a ST [0xcc00]` = **MSP ← HEVC_DECODE_SIZE** (golden)
  - `CCPU_INTR_GRP ← CINDEX5/6 value`; `CINT_VEC_BASE ← MPC_W(0xc024)` or
    `← CINDEX5/6` (feeders §D).
  A real running core would CRASH if its stack pointer were overwritten with
  CABAC data every dispatch cycle ⇒ these are debug-mirror STAGING writes of the
  same class as the proven CPU_TRACE telemetry (R19/R20: mcu writes CPU_TRACE
  12–15×/image, vendor host never reads). The band is being used as a
  host-readable status export surface.
- fw NEVER writes CPSR (×3 images, §D) ⇒ the mcu does not boot a C core either.

## 4. Dual-window model: CONFIRMED for the debug band (settles R18-vs-R19 tension)

The small-imm sites (0x080–0x0ff) were ambiguous between "C block (mcu view)" and
"LMEM cells" (R18 called the vector guard cell "LMEM[0x60]"). RESOLVED in favor
of the debug block by the v0.4 numeric fit (R25): preamble `op11 ST [0xc008] ←
SCRATCH_I(=4)` lands the vector table at 0x40+0x0b = 0x4b = v0.4's actual table
address (block-index formula, exact) — imm 0x000–0x214 IS the mcu-view AMRISC
debug block (host − 0xc00 mirror, R19). LMEM is not in this imm window; R18's
"LMEM[0x60]" label predates the correction (cell = M-block byte 0xc060 =
MBREAK_TYPE region under the confirmed model).

## 5. Verdict + consequences

**C block = second AMRISC debug context ("CCPU") in every Amlogic VDEC block's
debug unit. On GXL/GXLX2 HEVC there is NO evidence of a live second core: the
host only ever halts it (CPSR=0), the mcu never starts it, and the mcu's heavy
C-band traffic is status-export staging (CSP←CABAC_LEFT_INFO, MSP←DECODE_SIZE,
CINT_VEC_BASE←MPC_W/CINDEX) in the same class as the proven CPU_TRACE channel.**
The parser core that freezes at the wall is NOT the C core (parser executes the
16-bit cmd16 microprogram, not AMRISC 28-bit words; pcst remains its only
window) — the "read parser PC via CPC_P" hope is NOT supported by statics.

Residual ambiguity that statics cannot close: whether the C-band registers are
RO mirrors (writes ignored) or writable latches holding the staged values, and
whether CINDEX5/6 reads return live hardware state. Both are settled by ONE
cheap runtime readback ⇒ **H17 queued** (board-D-wifi, in-session reads only, same
safety class as the proven 0xcc18 mpc read).

Consequences recorded:
- H13/H15 poll-set guidance: C band worth sampling (H17) — if the staged values
  read back, CSP = free per-LCU CABAC_LEFT_INFO witness and CINT_VEC_BASE =
  MPC_W witness at park.
- R19 dual-window model: CONFIRMED (§4) — small-imm sites in ALL prior entries
  (M-block latch bank 0xc048+, CPU_TRACE 0xc200+, DMA 0xc100+) keep their
  debug-block reading; H13 expected-values unchanged.
- R26 residue "C-core identity": CLOSED (vestigial twin bank, not a live core).
- H3 (v0.4 roll): v0.4 gains 3 CBREAK_CTRL writes + 1 extra CINT_VEC_BASE byte-ST
  vs blob_12 — same staging class, no new risk; park predictions unchanged.

## 6. Residues (low priority, offline-open)

- CINDEX5/6 read semantics (live HW vs staged): H17 answers empirically.
- op2a ST CPC_W @0x7b1 (blob_12) / 0x7c1 (v0.4) with feeder `none` (r6 live-in):
  which service arms it — needs CFG cone from vector entry, not done here.
- Whether CBREAK/CDB/CSFTINT reads in the vector-entry tests (0x30–0x32:
  CCPU_INTR_REQ b8 / CPC_P b0 / CPC_D b8) are dispatch guards on staged values
  (deterministic) or live C-core state (would falsify §5) — H17 discriminates.
