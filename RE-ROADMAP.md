# HEVC vendor-MCU reverse engineering — offline work roadmap

Loop: `hevc-re-loop` (fatbird-only, NO board access). Each tick: read this + skill
`v4l2-vpu-benchmarking` (references/gxl-hevc-mcu-bringup.md, gxl-hevc-dec8-state.md),
do ONE bounded RE step, update checklist + worklog, commit. Append one line per
meaningful action to /home/qvy/work-journals/hevc-re.log.

Sources of truth (offline, on fatbird):
- Vendor modules: ~/Code/tvbox-extract/{amvdec_h265.ko, decoder_common.ko, vpu.ko}
- Vendor mcu firmware blobs: the blob_12 family (deployed fw; originals in tvbox-extract)
- Our port: ~/Code/meson-vdec-hevc (mainline meson-vdec hevc path, best 43/150)
- Current wall (2026-12-10): p9-class rolls give outputs=0 vdone=195 dpb=0 —
  frames reach decoder, nothing emerges; clock-independent (1536 and 1200 identical).

## Checklist
- [x] **R0 — EVALUATE CHEWITT PATH (DONE 2026-12-10 tick 2 → docs/re-chewitt-eval.md)**: verdict MERGE —
      his gxl_hevc.bin == mainline golden (no new open fw) BUT his video_ucode.bin carries a NEW vendor
      gxl_hevc v0.4 (2025-08, fw/gxl_hevc_v0.4_2025.bin); GXLX HEVC claimed; stateless request-endpoint
      model (DECODE_SIZE per-request end, park 0x0a, resume 0xff-no-IRQ) bypasses our parse-event wall;
      his stall watchdog also aborts (same wall class). Adopt wholesale as 2nd driver → R0b below.
- [ ] **R0b — INTEGRATE chewitt amvdec as second driver (top priority now)**: steps + findings in
      docs/re-chewitt-eval.md "Next steps": worktree build meson-amvdec.ko from external/chewitt-amvdec/,
      DT/of_match glue (prefer extending his of_match table to our existing node — no DTB swap),
      deploy .178, test `h265parse ! v4l2slh265dec` standard clip, PASS = outputs>0.
- [x] **R0 (original scope)**: superseded by the two entries above + docs/re-chewitt-eval.md (full
      original task text preserved in git history at commit 5bace8f).
- [x] **R1 — mcu blob inventory** (DONE 2026-12-10 tick 3 → docs/re-mcu-blobs.md): ISA
      PROVEN AMRISC not MIPS (capstone garbage-rate 99.7-100% for MIPS/ARM/AArch64/RV32 vs
      0 bad words + top4==0 invariant under AMRISC model; scripts/isa_check.py). All 20
      mc_blobs identified via header decode (name string at code_offset−0x300 in
      emmc_full_backup.img; carve offsets verified delta=0). HEVC family: blob_12=gxl_hevc,
      blob_11=g12a_hevc, + mmu variants mapped; vendor container is 48KiB (seg0 GXL,
      seg1 sc2_mmu, seg2 tl1_mmu — carved to fw/). v0.4 = new build (4025/4096 words differ
      vs golden) sharing the skeleton (2× CMD_FETCH poll sites preserved) BUT its code
      overflows 16KiB by 0x35c bytes → needs IMEM_DMA_COUNT raise (hw max 8192 words) — H3.
- [x] **R2 — register-write trace extraction** (DONE 2026-12-10 tick 4 → docs/re-mcu-regwrites.md):
      212 MMIO stores + 300 loads inventoried under the corrected imm16 address model
      (LI value = A field; ISA.md's A=0x1060→DRAM reading was a superseded artifact).
      Per-state write graph over 64 wait-segments; DEC_STATUS echo=4 statically pinned at
      0xb40. Headlines: mcu NEVER writes MBOX/INTR_REQ (wait-instr IS the handshake, F1);
      mcu repositions STREAM_START_ADDR itself ×8 (F2); decode/SAO done are POLLED
      segments 0x16e/0xf3a (F3); **GXL DOES have LMEM_DMA regs** (vendor header + 9 mcu
      poll sites — skill claim corrected, F4); 0xc500-0xc7fc/0xca00 windows are
      mcu-private, undefined in every vendor header — stop register-poking them (F5);
      CPU_TRACE hooks live in shipping fw (F7). R3 unblocked.
- [ ] **R3 — vdone-without-output hypothesis**: what mcu state emits vdone but never
      triggers pic output (our exact symptom)? Enumerate candidate gates (dpb init?
      stream-info parse flag? SPS/PPS arrival signal?) from R2 graph. Publish top 3 as
      HYPOTHESIS QUEUE entries.
- [ ] **R4 — feed-path diff**: vendor decoder_common.ko mcu feed loop vs our mainline
      feed (lvl=12B stall on .136, full feed on .104): diff the handshake sequence
      (WAIT_FLAG/INT_CONTROL usage) — the P6 instrumentation already collected live data
      on .104; correlate.
- [ ] **R5 — ongoing**: keep HYPOTHESIS QUEUE fed; every entry = one testable sentence +
      expected observable + which board should test it (crash-lottery .178 vs safe .104).

## HYPOTHESIS QUEUE
- H4 (from R2-F3/R3-gate2, PRIORITY for the vdone=195/outputs=0 wall): the mcu's decode-done
  poll segment (0x16e: MPRED_INT_STATUS) can never be satisfied because mainline meson-vdec
  never programs HEVC_MPRED_INT_EN (0xc80c) — testable sentence: on .178 at the wall, tracer
  module reads MPRED_INT_STATUS + MPRED_INT_EN (0xc810/0xc80c) every 5 ms during a run;
  expected observable: INT_EN==0 while INT_STATUS shows done-bits set-and-stuck (or never set
  while mpc parks in the 0x16e poll window). Board: .178 (read-only tracer, safe).
- H5 (from R2-F4): the mcu's LMEM_DMA busy polls (9 segments) spin on a transfer the host
  never programmed — testable sentence: reading HEVC_LMEM_DMA_CTRL/ADR/COUNT (0xcd40/44/48)
  at the park on .178 shows COUNT==0 or a stuck busy bit; observable: those three values +
  mpc position inside a poll segment. Board: .178. NOTE: reads only — never WRITE these regs
  (skill hang warning applies to writes).
- H6 (from R2-F6, cheap add-on to any .178 tracer run): PARSER_VERSION/MPRED_VERSION writes
  by the mcu are live alias-kicks, not dead stores — observable: 0xc400/0xc800 readback
  differs from reset default after a decode run.
- H1 (from R0, PRIORITY, needs R0b-1/2 build first): chewitt's stateless request-endpoint model
  (DECODE_SIZE per-request endpoint, park DEC_STATUS=0x0a, resume 0xff without MCPU IRQ) does NOT
  hit our parser-core freeze — testable sentence: meson-amvdec.ko decoding hevc_1080p30.h265 via
  `h265parse ! v4l2slh265dec` on .178 yields dst_buf_done > 100 (vs our stateful wall at 43).
  Observable: driver trace lines + Buffer-done ts count; pixel depth-check per doctrine. Board: .178.
- H2 (from R0 fw find): vendor mc v0.4 (fw/gxl_hevc_v0.4_2025.bin, 2025-08) behaves differently
  from blob_12 on our hevc_vendor_mc=1 path — testable sentence: swapping only the fw file on the
  current ko changes the event/output profile on .178 (outputs != 0-43 band, or different stall
  class). Observable: hevc-ev count + park signature vs blob_12 baseline. Board: .178. GATE
  RESOLVED by R1 but REPLACED by H3: v0.4 first-16K IS a loadable AMRISC image (top4==0, HEVC
  fingerprint) BUT code overflows 16KiB by 0x35c B — a plain file swap truncates mid-body
  (poisoning risk); do NOT blind-swap, use H3 instead.
- H3 (from R1, PRIORITY over H2): v0.4 becomes loadable and changes the parse-handoff stall
  class when the IMEM DMA count is raised from 0x1000 to 0x1100 words (image = 0x10d6 words;
  hw counter maxes at 8192 words / 32KiB physical IMEM) — testable sentence: ko variant that
  reads image size and sets IMEM_DMA_COUNT=fw_words (capped 8192) + v0.4 fw on .178 yields a
  different park signature or outputs>43 vs the blob_12 baseline. Observable: dmesg IMEM
  readback count == fw word count, hevc-ev count, mpc/pcst park values at the wall. Board: .178
  (crash-lottery; risky fw + reg change). Prereq: R1' hot-loop diff (below) to predict which
  wait sites moved — cheap, do first.
- H0 (from R0, PRIORITY): integrate chewitt's GXL HEVC path INTO our port (his gxl_hevc.bin fw + his AMRISC handshake) — target: our existing 150-event harness shows outputs>0 on .178. No LibreELEC flashing (user ruled out). (board loop consumes top untested items)
  UPDATE tick 2: his gxl_hevc.bin == mainline golden (no fw delta); H0 now means R0b (adopt his
  driver as 2nd module), H1 is its test.

## Worklog
- 2026-12-10 13:35 — file created; loop stood up (user approved doctrine v2: boards
  verify, fatbird thinks).
- 2026-12-10 14:05 (tick 2) — R0 executed: chewitt amvdec sources + meson-firmware fetched
  (snapshot external/chewitt-amvdec/); fw comparison done (gxl_hevc.bin==mainline golden;
  NEW v0.4 vendor blob extracted from video_ucode.bin → fw/); GXLX claim confirmed;
  handshake analysis + verdict MERGE-as-2nd-driver in docs/re-chewitt-eval.md; R0b + H1/H2
  queued. Not upstream (torvalds master has no amvdec dir).
- 2026-12-10 13:50 (tick 3) — R1 executed → docs/re-mcu-blobs.md. ISA PROVEN AMRISC
  (capstone: MIPS/ARM/AArch64/RV32 garbage 99.7-100%; AMRISC top4==0 invariant holds
  4096/4096; scripts/isa_check.py). All 20 mc_blobs identified (header=name@code−0x300;
  carve offsets verified delta=0 in emmc_full_backup.img): only blob_12=gxl_hevc +
  blob_11=g12a_hevc are HEVC; vendor container 48KiB=seg0 GXL+sc2_mmu+tl1_mmu (carved
  to fw/). v0.4: new build (4025/4096 words differ vs golden), same skeleton incl. both
  CMD_FETCH poll sites, but code overflows 16KiB by 0x35c B → H2 gate resolved, H3
  (IMEM_DMA_COUNT=0x1100 load) queued as priority board test for .178. R2 unblocked.
- 2026-12-10 14:55 (tick 4) — R2 executed → docs/re-mcu-regwrites.md + scripts/mc_regwrites.py.
  Address model re-validated (imm16=byte operand, LI=A; ISA.md DRAM reading was artifact);
  fetched vendor GXL hevc_regs.h @1bd6972c (721 defs — names the whole 0xc800-0xce00 window).
  212 stores/300 loads/64 waits segmented; per-state write graph built; echo=4 pinned at 0xb40.
  F1 mcu never writes MBOX/INTR_REQ (wait=handshake), F2 mcu owns STREAM_START_ADDR
  repositioning, F3 decode/SAO-done are polled segments, F4 GXL HAS LMEM_DMA (skill
  corrected), F5 0xc500-7fc/0xca00 = mcu-private (stop poking), F7 CPU_TRACE hooks live.
  H4/H5/H6 queued for .178 (MPRED_INT_EN gap, LMEM_DMA busy, version-kick alias). R3 unblocked.
