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
- [ ] **R0 — EVALUATE CHEWITT PATH (new top priority, user lead 2026-12-10 13:45)**: https://github.com/chewitt/linux branch `amlogic-7.3.y` contains a NEW `meson-amvdec` platform driver replacing staging meson/vdec on GXBB/GXL/GXLX/GXM/G12/SM1 with stateless-only V4L2 request API, plus "all codecs" vdec claim; firmware repo https://github.com/LibreELEC/meson-firmware (branch `stateless`) ships **gxl_hevc.bin** (open AMRISC ucode). Steps: (1) shallow-clone both (git clone --depth 1 --filter=blob:none -b amlogic-7.3.y; blob:none pulls only what's needed); (2) locate the GXL HEVC path in drivers/media/platform/amlogic/ — how does it drive the AMRISC/mcu handshake (WAIT_FLAG/INT_CONTROL/feed sequence) vs our vh265.c port? (3) does it claim GXLX2/S905W (check compatible tables vs our meson-gxlx2 dtsi)? (4) verdict in docs/re-chewitt-eval.md: ADOPT (their driver works -> our vendor-MCU RE becomes fallback knowledge), MERGE (their handshake fixes our specific wall), or N/A (their hevc is G12+ only). INTEGRATION IS THE GOAL (user decision 2026-12-10 ~14:00: no LE image flashing — bring his work INTO our tree). Concrete integration steps after analysis: (5) vendor his gxl_hevc.bin into our fw set (compare vs our blob_12 family — sha + size diff); (6) port his GXL HEVC feed/handshake code into OUR meson-vdec hevc path in this repo (cherry-pick/adapt from the shallow clone; keep our build loop + test harness 150-event matrix as the judge); (7) build integrated ko on fatbird, deploy to .178 (crash-lottery board) via board loop contract, run the standard event-count test — PASS = outputs>0. Record what merged in docs/re-chewitt-merge.md.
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
- H0 (from R0, PRIORITY): integrate chewitt's GXL HEVC path INTO our port (his gxl_hevc.bin fw + his AMRISC handshake) — target: our existing 150-event harness shows outputs>0 on .178. No LibreELEC flashing (user ruled out). (board loop consumes top untested items)
(empty — R3 is the first producer)

## Worklog
- 2026-12-10 13:35 — file created; loop stood up (user approved doctrine v2: boards
  verify, fatbird thinks).
