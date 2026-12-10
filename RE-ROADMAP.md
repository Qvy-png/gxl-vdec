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
- [ ] **R1 — mcu blob inventory**: catalog every HEVC-relevant mcu blob (size, load addr,
      entry), disassemble with objdump (mips? the GXL vdec mcu is a MIPS little-endian core —
      VERIFY the ISA first, do not assume), map section layout. Output: docs/re-mcu-blobs.md.
- [ ] **R2 — register-write trace extraction**: statically find vdec register writes
      (physical base 0xc883_5000 family — see skill) inside the blob; build the
      write-sequence graph per state. Compare against vendor vh265.c state machine notes
      in the skill reference. Output: docs/re-mcu-regwrites.md.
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
- H1 (from R0, PRIORITY, needs R0b-1/2 build first): chewitt's stateless request-endpoint model
  (DECODE_SIZE per-request endpoint, park DEC_STATUS=0x0a, resume 0xff without MCPU IRQ) does NOT
  hit our parser-core freeze — testable sentence: meson-amvdec.ko decoding hevc_1080p30.h265 via
  `h265parse ! v4l2slh265dec` on .178 yields dst_buf_done > 100 (vs our stateful wall at 43).
  Observable: driver trace lines + Buffer-done ts count; pixel depth-check per doctrine. Board: .178.
- H2 (from R0 fw find): vendor mc v0.4 (fw/gxl_hevc_v0.4_2025.bin, 2025-08) behaves differently
  from blob_12 on our hevc_vendor_mc=1 path — testable sentence: swapping only the fw file on the
  current ko changes the event/output profile on .178 (outputs != 0-43 band, or different stall
  class). Observable: hevc-ev count + park signature vs blob_12 baseline. Board: .178. HOLD until
  R1' ISA-diff says v0.4 is IMEM-16KB-compatible (verify first 16KB is a loadable image, not a
  container header — do NOT blind-load: wrong image = partial-frame poisoning per skill).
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
