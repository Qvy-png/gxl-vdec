# R0 — chewitt meson-amvdec evaluation (2026-12-10, hevc-re work log entry 2)

Sources analyzed (snapshot in `external/chewitt-amvdec/`, firmware clone at `~/Code/meson-firmware`):
- github.com/chewitt/linux branch `amlogic-7.3.y`, `drivers/media/platform/amlogic/amvdec/` (37 files, module `meson-amvdec`)
- github.com/LibreELEC/meson-firmware branch `stateless`

## 1. Firmware comparison (R0 step 5) — DONE, with a surprise

| blob | md5 | verdict |
|---|---|---|
| LibreELEC `meson/vdec/gxl_hevc.bin` | `3a18630b…` | **byte-identical to mainline golden** (`~/Code/amrisc-re/gxl_hevc.bin`) — no new open uCode |
| LibreELEC `meson/vdec/video_ucode.bin` → `gxl_hevc.bin` entry | first-16K `6948d507…`, full 36K `e6d0e1ae…` | **NEW vendor mc v0.4.de.Ifdccb61.a808511, built 2025-08** — two generations newer than blob_12 (v0.2.287de0d, 2021). Extracted → `fw/gxl_hevc_v0.4_2025.bin` |
| our blob_12 | `7add9348…` | unchanged reference |

The v0.4 blob is a fresh R1/R2 RE target and a `hevc_vendor_mc=1` test candidate (H2 below).

## 2. GXLX2 claim (R0 step 3) — YES, in scope

`amvdec_platform.c` `amvdec_formats_gxlx[]` includes `V4L2_PIX_FMT_HEVC_SLICE`
(Main + Main10, ≤4096x2304, `meson_amvdec_hevc_ops` + `meson_amvdec_codec_hevc_ops`,
fw `meson/vdec/gxl_hevc.bin`). Binding: compatible `amlogic,gxlx-vdec` (NEW name —
staging used `amlogic,meson-gxl*-vdec`), IRQs `platform_get_irq_byname("vdec")` +
optional `"mbox0"`. Our board dtsi needs a compatible alias + IRQ-name glue.

## 3. Architecture (R0 step 2) — stateless request API, NOT our stateful model

- True V4L2 request API: userspace (gst `v4l2slh265dec` / ffmpeg v4l2-request) supplies
  `v4l2_ctrl_hevc_slice_params` + `decode_params` per slice; core tracks a
  `sess->request_job` (input DMA staging, ref list, num_slices).
- HW parser + RPM still run, but only as a **cross-check**: driver reads RPM back and
  compares against the userspace controls ("HEVC control/RPM disagreement" detector,
  codec_hevc.c:1712). It never drives the state machine from parse events.
- RPM scratch fact (confirms our Dec-10 SCRATCH_8 finding): "GXBB, GXL and GXM firmware
  moves RPM from scratch 1 to scratch 8 during boot and reuses scratch 1 as parser state."
- tee_format path = vendor mc via secure world: RPM has **12 tile columns** vs 8 in
  mainline mc (memmove squash) — corroborates our vendor-RPM layout divergence.

## 4. The feed/handshake model vs our wall (the R0 question)

His per-request loop (codec_hevc.c + esparser.c):
1. esparser feed publishes `HEVC_DECODE_SIZE = cumulative input end`
   (`meson_amvdec_codec_hevc_request_input_ready`, esparser.c:1116).
2. Firmware consumes exactly up to the endpoint, then **parks at DEC_STATUS=0x0a**
   (picture-done; validated `cur_slice_idx+1==num_slices && lcu==lcu_total-1`).
3. Host resumes by `WAIT_FLAG &= ~BIT(1)`, `DEC_STATUS=0xff` **without MCPU_INTR_REQ**
   ("firmware parked at 0x0a polls the status register"); next endpoint published after
   a `wmb()`.
4. BUFEMPTY statuses (0x22/0x20) → wait, never abort.
5. Stall watchdog: 200 ms delayed work sampling DEC_STATUS + PARSER_LCU_START +
   SHIFT_BYTE_COUNT; 3 unchanged samples + non-empty queue → dump held frames/credit
   → **abort, "no recovery completion"**. He hit the same wall we did and chose abort.
6. Known firmware limit: cumulative input position **0x80000000 → firmware stops
   consuming**; scheduled "restream" = full stream-engine + firmware re-init at an
   empty request boundary with host offsets reset (`HEVC_STREAM_RESTART_MIB`).
7. Teardown discipline far beyond staging: DMC park/unpark, core scrub, AMRISC DMA-busy
   recheck before releasing buffers (amvdec_hevc.c quiesce_reset_locked) — directly
   relevant to our zombie/poisoned-ctx class.

**Key architectural difference:** his flow control is *request-endpoint-driven*
(DECODE_SIZE = per-request end, park at 0x0a, resume with 0xff) instead of our
*parse-event-driven* ladder (st=8 → 4-kick → 5-kick → settle-detect). Our wall —
parser-core freeze mid-slice with data present — lives in the parse-event loop his
model does not use. Whether the freeze is reachable in his model at all is the
empirical question (H1).

## 5. Upstream status

`torvalds/linux` master has NO `drivers/media/platform/amlogic/amvdec` — this is
chewitt out-of-tree work (staging lineage + stateless additions), not a promotion we
can pull from media-tree.

## VERDICT: MERGE — adopt wholesale as a SECOND driver, do not surgically merge

Porting his handshake into our staging tree is impractical: the request-endpoint model
is woven through amvdec.c (session core), esparser.c (feed endpoint publication) and
codec_hevc.c (ISR/park semantics) — a different session architecture, not a patch set.
Cleanest path (R0b): build `external/chewitt-amvdec` as `meson-amvdec.ko` in our board
7.2 worktree (module-only loop unchanged), DT glue (compatible alias + IRQ names),
deploy to board-D-wifi, run the standard 150-frame clip through `v4l2slh265dec`. PASS = outputs>0.
Our staging-lineage port stays as the stateful fallback + the RFC thread continues.

## Next steps
- [ ] R0b-1: worktree build of meson-amvdec.ko (Kconfig/Makefile glue, 7.2 API compat — `kzalloc_obj` present in 7.2? verify at build)
- [ ] R0b-2: DT: add `amlogic,gxlx-vdec` compatible + `vdec`/`mbox0`/`mbox1` IRQ names to board dtsi (or extend his of_match table to our existing node — cheaper, no DTB swap)
- [ ] R0b-3: board-D-wifi test with `h265parse ! v4l2slh265dec` on hevc_1080p30.h265, event-count + pixel verify per doctrine
- [ ] R1': ISA-scan v0.4 vendor blob vs blob_12 (dis3.py), diff hot loops — does v0.4 change the parser-handoff wait sites our wall lives in?
