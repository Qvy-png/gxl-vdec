# R1 — MCU blob inventory, ISA verification, section layout

Executed 2026-12-10 (hevc-re-loop tick 3, fatbird-only). Method: raw carve-offset
verification against `~/Code/tvbox-extract/emmc_full_backup.img`, register-fingerprint
clustering, capstone multi-ISA discrimination (`scripts/isa_check.py`), landmark scan.

## 1. ISA VERDICT — AMRISC, definitively NOT MIPS

`objdump -b binary` on Fedora binutils is single-target, so discrimination was done with
capstone 5.0.7 (`scripts/isa_check.py <blob>`). On blob_12 (4096 words):

| candidate ISA | garbage rate |
|---|---|
| MIPS32 LE (r3000) | 99.8 % |
| MIPS32 BE | 99.8 % |
| ARM A32 LE | 99.9 % |
| AArch64 | 100.0 % |
| RV32IMC | 99.7 % |
| **AMRISC 28-bit model** | **0 bad words; top-4-bits-zero in 4096/4096; 405 branch ops, 78 % targets in-image** |

The top4==0 invariant across every word is the structural signature: 28-bit instruction
words LE-packed into 32-bit slots (no commercial ISA produces that). The AMRISC model
(op=(w>>22)&0x3f, A=(w>>9)&0x1fff, imm16=(w>>6)&0xffff with bit15=write flag, memory
operands = byte offsets from 0xc000) is confirmed as the working disassembly model —
consistent with the Dec-7-2 breakthrough and `~/Code/amrisc-re/ISA.md`. The 22 %
out-of-range branch targets are a known-incomplete displacement model (op 0x30 vs 0x31
polarity/sign handling still provisional), not evidence against the ISA.

## 2. Provenance of the mc_blobs family

`~/Code/tvbox-extract/mc_blobs/blob_N_0xADDR.bin` = 16 KiB carved at **byte offset
0xADDR inside `emmc_full_backup.img`** (verified: signature search finds each blob at
exactly its filename address, delta=0). The region is the Android vendor firmware store;
each staged image = 0x300-byte name header (filename + version strings) followed by the
16 KiB IMEM code. The header decode rule: **name string at code_offset − 0x300**.

## 3. Full catalog (20 carved blobs + open/vendor HEVC images)

| blob | dump offset | identity (header/name-table) | class | AMRISC? |
|---|---|---|---|---|
| blob_0 | 0x5a01a400 | txl_h264_enc_cavlc.bin | H.264 encoder mc | no (top4≠0) |
| blob_1 | 0x5a01d700 | gxl_h264_enc.bin | H.264 encoder mc | no |
| blob_2 | 0x5a020a00 | tl1_real_v8.bin | RealVideo mc | no |
| blob_3 | 0x5a069a00 | gxl_h264.bin | H.264 decoder mc | yes |
| blob_4 | 0x5a070d00 | gxm_h264.bin | H.264 decoder mc | yes |
| blob_5 | 0x5a078000 | gxl_h264_enc.bin (dup build) | H.264 encoder mc | no |
| blob_6 | 0x5a07b300 | g12a_h264_enc_cabac.bin | H.264 encoder mc | no |
| blob_7 | 0x5a07e600 | sm1_xvid_multi.bin | MPEG-4/Xvid mc | no |
| blob_8 | 0x5a08a500 | tl1_xvid_multi.bin | MPEG-4/Xvid mc | yes |
| blob_9 | 0x5a08e800 | sm1_vc1.bin | VC-1 mc | yes |
| blob_10 | 0x5a093100 | g12a_vc1.bin | VC-1 mc | yes |
| **blob_11** | 0x5a09d700 | **g12a_hevc.bin** | **HEVC mc (G12A gen)** | yes |
| **blob_12** | 0x5a0a3a00 | **gxl_hevc.bin** (md5 7add9348) | **HEVC mc (deployed on boards)** | yes |
| blob_13 | 0x5a13c000 | c1_jpeg_enc.bin | JPEG encoder mc | no |
| blob_14..19 | 0x5a13e600..0x5a15fb00 | g12a/gxl/gxm/sm1/tl1/tm2_h264_multi.bin | H.264 decoder mc family | yes |

HEVC-relevant images in the vendor store (name table, code = name_addr+0x300):
gxl_hevc.bin (blob_12), g12a_hevc.bin (blob_11), gxl_hevc_mmu_swap.bin @0x5a097400
(md5 6a22cb67, AMRISC-yes), gxl_hevc_mmu.bin @0x5a0b8900 (md5 3e288de5, AMRISC-yes),
plus sc2/t5/t5d/t7/tl1/tm2/sm1/g12a _hevc_mmu variants (newer SoC gens, mmu = 10-bit).

**The vendor "gxl_hevc.bin" container is 48 KiB, not 37 KiB**: seg0 = the GXL image
(= blob_12), seg1 = sc2_hevc_mmu.bin (header at +0x3000), seg2 = tl1_hevc_mmu.bin.
Carved to `fw/vendor_gxl_hevc_seg{1,2}_*.bin`. Only seg0 is ever valid for GXL IMEM.

Open-firmware set (`~/Code/meson-firmware/meson/vdec/`): gxl_hevc.bin md5 3a18630b
(16 KiB golden); note **g12a_hevc_mmu.bin == sm1_hevc_mmu.bin byte-identical** (07fbbf7f).

## 4. HEVC image family — diffs and landmarks

Word-level comparison (4096 words): blob_12 vs golden = 3886/4096 differ (same
generation, different build — fingerprint cos 0.999, behaviourally identical per
board experience). v0.4[:16K] vs golden = 4025 differ, vs blob_12 = 4008 — v0.4 is a
genuinely new build, not a patched golden.

Shared structural skeleton (word indices) across golden / blob_12 / v0.4:

| landmark | golden | blob_12 | v0.4 |
|---|---|---|---|
| vector preamble | [0x00,0x30) | [0x00,0x30) | [0x40,0x70) (+0x40 shift) |
| main code body | [0x80,0x3e60) | [0x80,0x3d7c) | [0x180,0x3ffc)+overflow |
| PARSER_CMD_FETCH reads (0xc450) | 0x13d, 0x2f1 | 0x12f, 0x2e5 | 0x16e, 0x335 |
| SHIFTED_DATA (0xc430) reads | 120 | 120 | 122 |
| DEC_STATUS echo stores | 44 sites | 44 sites | ≥14 sites |
| first `wait` vector | 0x26 | 0x26 | 0x68 |

The two CMD_FETCH sites (parse-start + decode-start handshake) survive in all three
images at the same relative position — the parser-command poll identified in
docs/mcu-firmware-regmap.md is a stable ISA-level invariant of the protocol, so the
R2/R3 register-write-graph work can proceed against any of the three.

## 5. v0.4 loadability gate (H2 blocker resolved)

v0.4 code runs to word 0x10d6 = **byte 0x435c — 0x35c bytes BEYOND the 16 KiB IMEM
window** the vendor recipe loads (IMEM_DMA_COUNT=0x1000). It is NOT drop-in for the
current `hevc_vendor_mc=1` path: a 16 KiB load truncates the image mid-body (poisoning
risk per skill). BUT the IMEM DMA counter maxes at 8192 words (32 KiB physical IMEM,
see skill boot-protocol notes), so a **raised IMEM_DMA_COUNT (0x1100 words) is the
enabling experiment**, not a hardware wall. v0.4 keeps the GXL DOS register window
(0xc430/0xc43a/0xc450 imm clusters present) → same-generation register map, plausible
GXL compatibility. See H3 in RE-ROADMAP HYPOTHESIS QUEUE.

## 6. Artifacts

- `scripts/isa_check.py` — capstone multi-ISA discriminator + AMRISC coherence check
- `fw/vendor_gxl_hevc_seg1_sc2_mmu.bin`, `fw/vendor_gxl_hevc_seg2_tl1_mmu.bin` — carved container segs
- scratch: `~/.hermes/cache/scratch/hevc-re-r1/` (full 48 KiB container, segmap inputs)
