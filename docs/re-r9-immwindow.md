# R9 — imm≥0x1000 out-of-window class RESOLVED: engine-block reads + two store families (entry 12, 2026-12-10)

Deepening step closing R8 §4 (the designated next candidate). Inputs: blob_12, mainline
golden (md5 3a18630b, verified == meson-firmware copy), v0.4 fw, vendor global-word
headers (hevc/dos/parser/vdec/vdec2/hcodec/amrisc in gxl-ge2d vero3 includes).
Artifact: `scripts/mc_r9_immwindow.py`. cyrozap disasm.py re-fetched: raw bit dumper only,
no addressing-mode knowledge — the vendor headers were the discriminator.

## 1. Loads: byte model EXTENDED and proven out-of-window (model (a) confirmed)

imm16 (bit15 clear) = byte offset from 0xc000 holds for ALL mcu reads, in and out of
window: global word = 0x3000 + imm/4. Out-of-window reads: 110 sites golden / 107
blob_12, **108/110 and 105/107 name against vendor headers**, zero collisions, all
inside the VDEC_HEVC engine block (DOS words 0x3400-0x37ff):

| imm cluster | global word | block | meaning |
|---|---|---|---|
| 0x1000-0x1030 | 0x3400-0x340c | IPP | TOP_CNTL/STATUS, FRMCONFIG, TILECONFIG1-3, LCUCONFIG, FRMCTL, CONFIG, BITDEPTH_CONFIG |
| 0x1048 | 0x3412 | IPP | SWMPREDIF_CTBINFO |
| 0x10c0/0x10c4 | 0x3430/31 | IPP | DBG_SEL/DBG_DATA |
| 0x11ec-0x1204 | 0x347b-0x3481 | MPP | WEIGHTPRED_CNTL, L0/L1_WEIGHT_FLAG, YLOG2WGHTDENOM, WEIGHT_ADDR/DATA (weighted-pred table walk) |
| 0x1300/0x1304 | 0x34c0/c1 | MPP | ANC_CANVAS_ACCCONFIG/DATA |
| 0x1400-0x1428 | 0x3500-0x350a | DBLK | DBLK_CFG0..A (deblock params) |
| 0x1804/0x180c/**0x1810**/0x181c-0x185c | 0x3601-0x3617 | SAO | CTRL0, INT_EN, **INT_STATUS x12**, PIC_SIZE, TILE_START/SIZE, ABV/VB ring ptrs |
| 0x1c04-0x1c2c | 0x3701-0x370b | IQIT | DEQUANT_CTRL, SCALELUT WR/RD_ADDR/DATA/IDX_4/8/16_32, QP_WRITE |

Model (b) DMEM-extension and (c) bank-aliasing are DEAD for loads (0x1810 names
SAO_INT_STATUS while in-window 0x810 names MPRED_INT_STATUS — distinct registers,
distinct reads: x12 vs x7 sites). The 2 unnamed sites per blob are 0x1c2c (word 0x370b,
gap after QP_WRITE) and one unaligned 0x1019 (+1 byte lane of LCUCONFIG).

**The pre-WAIT staging is now semantic**: golden 0x6fe/0x6ff (blob_12 0x6f0/0x6f1):
`LOAD r9,[0x1810]` = read HEVC_SAO_INT_STATUS → `op0x28 ST r9,[0xbf01]` = stash to
local cell → WAIT. The mcu's final act before parking is snapshotting the SAO
interrupt status — the event it awaits is downstream of the frame-write/SAO stage,
which is consistent with R8: parser frozen ⇒ engine never completes ⇒ SAO done never
sets ⇒ WAIT never wakes. Feeds H9: the park-time tracer MUST sample SAO_INT_STATUS at
0xd810 (DOS word 0x3604) — set-at-park = mcu missed its own event, clear-at-park =
confirms upstream starvation (H12 class).

## 2. Stores: TWO families, the R2 "212 MMIO stores" count was inflated

Per-op census splits ops 0x24-0x2f cleanly:

- **Data family = ops 0x24/0x25** (130+24 bit15-set, 29+50 bit15-clear sites): the hot
  VLD/transform staging. Their imm is a 16-bit LOCAL-MEMORY word index, not MMIO —
  proof: values like 0xf849/0x7849 (x56, in the SHIFTED_DATA/SHIFT_CMD loop, Dec-7-2
  "hottest instrs"), 0xf049, 0xe849, 0xd849... spaced 0x800/0x2000 = per-context
  staging blocks; unaligned-as-bytes in 130+ sites ⇒ cannot be byte-MMIO. R6's
  "snapshot-to-local-cell 0x702/0xf02" belongs to this family. **Correction to R2:
  ~180 of the 212 "MMIO stores" are LMEM/DMEM staging writes; the true register-write
  graph is the ~90 sites in the families below.**
- **MMIO family = ops 0x28-0x2f** (bit15 set, byte model):  DEC_STATUS echo 0x8300
  (ops 0x29 x13 + 0x2a x30 + 0x2b x1 — R2's "30 echoes" counted only the 0x2a sites) plus real engine PROGRAMMING:
  IPP_TOP_CNTL (0x9000), DYNCLKGATE_CONFIG (0x9080), WEIGHT_ADDR/DATA (0x9200/0x9204),
  CANVAS_ACCCONFIG/DATA (0x9300/0x9304), DBLK_CFG0 (0x9402-lane), SAO_VERSION kick
  (0x9800), MC_CTRL_REG (0xa400), VLD_STATUS_CTRL (0xb000), DC_SCALER (0xb810),
  DCAC_DMA_CTRL (0xb849-lane), **DOS_SW_RESET0 (0xbc00), DOS_APB_ERR_STAT (0xbc10),
  DOS_VDEC_MCRCC_STALL_CTRL (0xbd00)**. The mcu is the engine sequencer: it programs
  IPP/DBLK/SAO/IQIT/MPP per picture and touches DOS reset/MCRCC itself — host-side
  "who owns which block" assumptions in our port are incomplete.
- Residue (open, non-blocking): unaligned bit15-set stores 0x3c01/0x3d01/0x3e00 x13/
  0x3e01 x10/0x3f00/0x3f01 x5/0x3f03/0x3ffd/0x3fff → DOS words 0x3f80-0x3fff, an
  unnamed block (candidate: amrisc debug/trace area — CPU_TRACE hooks, R2-F7); the
  imm bit0 comes from the B field ⇒ likely byte-lane or set/clear-mode stores. Do NOT
  poke from boards. Also 4-5 bit15-set LOAD sites (0xfc90/0xfcbc) = probable local
  reads with a different field split — anomaly class, 4 sites, ignore.

## 3. Consequences

- H9 UPDATED (see RE-ROADMAP): park-time read-only tracer samples SAO_INT_STATUS
  0xd810 + MPRED_INT_STATUS 0xc810 + IPP_TOP_STATUS 0xd004 — the three the mcu itself
  polls/stages before the halt WAIT.
- New offline lead (not queued as H — no board action): mcu-side DOS_SW_RESET0/MCRCC
  writes mean our host reset ordering must tolerate mcu reset self-pulses; check
  codec_hevc_stop/stop paths vs these sites when a post-run wedge appears.
- R8 §4 CLOSED. Register-name map for the engine block is now in scripts output —
  reuse mc_r9_immwindow.py for v0.4 diffs (H3 prereq R1' hot-loop diff: v0.4 census
  ran clean, same 46 distinct out-of-window read imms ⇒ wait-site skeleton identical).
