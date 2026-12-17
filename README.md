# gxl-vdec — HCodec video decode on Amlogic GXL (S905L2/S905W)

Decode side of the Amlogic HCodec block on meson-gxlx2 — the same silicon
that [gxl-venc](https://github.com/Qvy-png/gxl-venc) encodes on. This repo
is the worklog and patched driver for hardware H.264 and HEVC decode on
mainline-ish kernels, plus a substantial amount of reverse engineering of
Amlogic's vendor HEVC userspace driver.

Where it stands, measured on real boards (S905L2 @ 1200 MHz, decoder clock
untouched):

- **H.264 decode works and is fast.** 1080p60 streams sustain ~145 fps
  (startup-corrected; ~131 fps wall) through a patched GStreamer
  `v4l2h264dec` zero-copy path; 4K30 decodes at ~36 fps. The stock staging
  `meson_vdec` driver handles it — the speed comes from the measurement
  methodology (warm-up run, dmabuf capture, subtracting pipeline preroll),
  documented in the worklog.
- **HEVC decode is the open problem.** Best verified result is 70/150
  frames on a reference stream with the "p4off" build; full-rate decode
  keeps hitting a parser-core freeze (`pcst=84100013`) partway into the
  second access unit. The vendor driver survives this with a DEC_STATUS
  0x0e (search-error) recovery path that mainline lacks; this repo
  implements a rescue handler for it (it fires, but can't undo the freeze
  on the streams tested). The remaining wall is in the esparser, and the
  route through it runs through the vendor microcode's state machine —
  hence the RE work.

## Contents

- driver source (patched meson_vdec lineage) and the built artifacts
- `docs/` — the RE corpus: disassembly and register-write traces of the
  vendor `h265ko` HEVC driver, parser command findings, MCU/blob notes.
  These documents reference vendor binaries that are not redistributable
  in a clean way — treat them as research notes, not firmware
  redistribution.
- `ROADMAP.md` / `RE-ROADMAP.md` — the dated work logs (decode milestones
  and the reverse-engineering hypothesis queue respectively). They're long
  and full of dead ends; the dead ends are the point of keeping them.
- test streams and validation scripts (`h264-validate.sh` etc.)

## Board-level gotchas learned the hard way

- Encoder and decoder share the HCodec block (0xc8820000). Co-residency of
  the two drivers causes intermittent bus hangs; use one at a time, and
  switching between them live can wedge the other — a reboot is the clean
  transition.
- A "factory-dead" decoder verdict on one board turned out to be a CPU
  frequency artifact (1536 MHz operation). Before believing hardware is
  dead, retest at the safe operating point.
- The first decode run after boot can stall ~27 s (cold path); the second
  run is the valid measurement. Anyone benchmarking this block needs the
  warm-up ritual or the numbers are garbage.
