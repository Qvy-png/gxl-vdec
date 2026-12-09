# GXL HEVC decoder (S905W) — Unattended Work Roadmap

Source of truth for the `hevc-work-loop` cron job. Each tick: read this file + the
`v4l2-vpu-benchmarking` skill (references/gxl-hevc-dec8-state.md has the full failed-approach
log), do ONE bounded step, update checklist + worklog, commit.

Board: **wall panel aml-q96x-rouge @ 192.168.1.104** (identify by hostname, never IP alone).
NEVER touch .174/.178 (aml-p295-test = encoder bench) or any other board from this loop.
LIVE JOURNAL: append one line per meaningful action to /home/qvy/work-journals/hevc.log
(`echo "$(date +%H:%M) <action + key number>" >> ...`) — a forwarder relays to the user live.

## Goal ("done")

Full 150/150-frame decode of /root/hevc_1080p30.h265 on mainline 7.2 meson-vdec.
Every cheap register-level lever is EXHAUSTED (best 39/150, boot-lottery). The only
remaining path is the **full vendor vh265.c state-machine port**: chunk-feed discipline +
DECODE_SIZE/SHIFT_BYTE_COUNT pair + true vendor mc (blob_12) as ONE unit. Multi-day,
uncertain — that is accepted; make steady bounded steps, no shotgunning.

## Checklist

- [x] **V — Validate hevc_vendor_mc=1** — DONE 2026-12-09 tick 1. Board already staged
      (ko 4af6f060 v36-v37 + blob_12 7add9348 in place). Stale boot (7h24m): 2/150
      (known bad variant: dst=22 SEARCH_BUFEMPTY despite lvl=0x62d2 after 2 frames).
      Fresh boot 34945259: **43/150 NEW RECORD** (vdone=dpb=vf=outputs=43, fully
      consistent, zero hangs/aborts), run2 same boot 36/150 — good boots SUSTAIN.
      Wall = NOREF `Couldn't find ref. frame 8` at pic 43 (known DPB early-eviction,
      Dec-8 EVENING analysis) + esparser search timeout size=5 tail. Vendor-mc path now
      beats mainline-mc best (39). Next wall to attack: DPB eviction semantics (part of P).
- [ ] **P — Vendor state-machine port**: vendor sources in hand — vh265.c at
      ~/.hermes/cache/scratch/hevc-re/vh265.c (re-fetch if gone: khadas 1bd6972c amports),
      amvdec_h265.ko disasm at ~/Code/tvbox-extract/h265ko.dis, amvdec.c from
      android.googlesource. Port chunk-feed + DEC_STATUS discipline matched to vendor mc.
      - [x] P1 — DPB rule diff: **HYPOTHESIS DEAD** (tick 2). No pic_list.c exists in the
            khadas tree (only amports/vh265.c; earlier fetches were 404 stubs). Vendor rule =
            apply_ref_pic_set (vh265.c:2987, called at decode-done ~5203) — byte-identical
            RPS decode to mainline codec_hevc_update_referenced (0x8000 terminator,
            RPS_USED_BIT=14 sign). Dec-8 "vendor scans ALL pics' RPS" claim was WRONG.
            Run-2 trace (36/150, boot 34945259): eviction healthy, -poc only after
            output+!ref; lone NOREF = parse-order anomaly at pic 6 (poc 6 parsed before
            poc 8 existed; re-parse rescued it). REAL WALL: after pic 40 the feed wrote a
            5-byte payload mid-stream (114 src bufs remain, lvl=1.16MB vififo ~full),
            search timed out 200ms, session aborted at ~5s. dmesg was ratelimited —
            earlier search timeouts possibly suppressed.
      - [x] P2 — 5-byte write ATTRIBUTED (tick 3): it is `hevc_eos_seq {00 00 00 01 FF}`
            written by vdec_queue_eos on the gst V4L2_DEC_CMD_STOP — NOT a feed bug.
            Feed pump provably delivers the ENTIRE clip: dyndbg esparser.c trace shows
            149/149 AUs (2.24 MB) fed in 4.2 s into the 16 MB vififo; "114/119 bufs
            remain" from tick 2 was esparser_queued_bufs (fed-minus-output), not
            unfed src bufs. Decode ran a HEALTHY 7.7 fps chain (30 kicks = 30
            vendor-done polls = 30 outputs, 129 ms/frame, zero NOREF/ff) then went
            SILENT: after the pic-30 "vendor done -> parse next" the MCU never
            answered the next parse kick — 40 s of total kernel silence until the
            45 s KILL. Drain-race theory DISPROVEN by feed_cap=20 control run:
            source-EOF delayed to teardown, wall unchanged at 31 outputs (52 fed,
            q=21 gated, then silence). cap=2 starves vendor mc (BUFEMPTY storm —
            MCU needs >3-AU lookahead). Evidence: testdata/rouge-dmesg-34945259-p2-fullfeed.txt.
      - [ ] P3 — the REAL wall is now precisely bounded: parse-next kick at pic ~30
            lands on an MCU that never responds, and NO watchdog exists for that
            state (decode_pending=false after vendor-done, so decode_poll parks;
            ladder only arms on ff/ISR events). Two sub-steps in order:
            (a) add a parse-silence watchdog: after every vendor parse-next, arm a
                poll that re-kicks (doorbell+4) if no ISR event for ~100 ms — cheap
                ko-only change, and log pcst/lvl/mpc at the freeze for the RFC;
            (b) vendor DEC_STATUS-clear discipline: vendor waits for the MCU to
                CLEAR DEC_STATUS before writing the next command; we overwrite
                st=05 immediately (codec_hevc.c:1999). Port the wait as part of the
                state-machine unit. NOTE Dec-8 warning: blind re-kicks on the
                a41f03e0-class freeze caused misaligned-parse garbage — (a) must
                log-before-kick and count rescue outcomes, not shotgun.
- [ ] **R — RFC currency**: keep rfc/gxl-hevc-rfc.eml + rfc/0001-*.patch updated with any
      new protocol findings. SENDING is the user's decision — never send.
- [ ] **C — Code hygiene**: commit each step, push to forgejo master, worklog updated.

## Hard safety rules (violating any = board brick / user anger)

- hevc-wd.service watchdog must be running on the board before ANY risky insmod/test
  (pets /dev/watchdog, magic-close 'V' on SIGTERM). Verify `systemctl is-active hevc-wd`.
- VERIFY EVERY REBOOT LANDED (`uptime -p` vs issue time) before trusting a test.
- Boot hygiene: after every boot, in the SAME command: `lsmod | grep meson_vdec || modprobe`
  + re-set feed_cap + re-arm dyndbg. Post-boot outputs=0 is often unloaded module, not a
  regression.
- Zombie shutdown (serial shows `Job X/stop running` with extending timeout) = power cycle
  only — report and stop, do not poll.
- DO NOT retry: state-aware kick gating (3x regress), DECODE_SIZE in write_data,
  forward-rd skip (hard hang), config_hevc_clk_forced_on (hard hang), END_PTR bound,
  release+refetch at ladder, vendor stop/loadmc/start cycle mid-session (T12-T14 all regress).
- Never switch the board's boot kernel. Never build on the board.
- Gate deploys on ko md5 change, not container exit code.
- If the board needs a physical power cycle, say so explicitly in the report (user does it).

## Harness (existing — reuse, don't rewrite)

Host controller /home/qvy/hevc-unattended/hevc-loop.sh (boot×run sampler, RESULT lines
with boot_id), board stage /home/qvy/hevc-stage/{prep.sh,run-one.sh}, per-run logs
/home/qvy/hevc-runs/, analysis notes /home/qvy/hevc-unattended/analysis.md.
Test: `timeout -s KILL 45 gst-launch-1.0 -q filesrc location=/root/hevc_1080p30.h265 !
h265parse ! v4l2h265dec ! fakesink sync=false`, count 'Buffer .* done, ts'.
Build loop: rouge worktree ~/Downloads/aml-x96x-rouge-905l/... (see skill Dec-8 CURRENT
STATE note: full `make modules` in podman armbian image, LOCALVERSION=-edge-meson64
from make line only).

## Worklog (append-only, newest last)

- 2026-12-09 — Roadmap created; hevc-work-loop cron set up (replaces 'HEVC unattended
  monitor'). hevc_vendor_mc=1 committed but untested — that is step V, first tick.
- 2026-12-09 tick 1 — STEP V DONE. Board was already staged (v36-v37 ko + blob_12).
  Stale boot: 2/150 (SEARCH_BUFEMPTY variant). Fresh boot 34945259: 43/150 NEW RECORD,
  run2 36/150 (good boots sustain). Wall moved to NOREF ref-8 at pic 43 = DPB early
  eviction — the known Dec-8 EVENING analysis target. Board healthy, left loaded in
  vendor mode. Next tick: start P (vendor state-machine port), first sub-step =
  vendor pic_list.c update_references rule vs mainline update_referenced diff.
- 2026-12-09 tick 2 — STEP P1 DONE: DPB hypothesis DISPROVEN. No vendor pic_list.c exists
  (khadas 1bd6972c tree = amports/vh265.c only; scratch pic_list.c/amhevc.c were 404
  stubs — re-verified via GitHub trees API). Vendor rule = apply_ref_pic_set (vh265.c:2987,
  called once per picture at decode-done, vh265.c:5203): RPS decode is byte-identical to
  mainline codec_hevc_update_referenced (0x8000 terminator, RPS_USED_BIT=14 sign, clears
  on CURRENT picture's RPS only — the Dec-8 "scans ALL pics" note was wrong). Pulled
  board dmesg (still boot 34945259, saved testdata/rouge-dmesg-34945259-run2.txt): run 2
  (36 outputs) shows HEALTHY DPB — every -poc after output+!referenced; single NOREF
  (ref 8 at pic 6) is a parse-order anomaly (MCU parsed poc 6 before poc 8 was decoded,
  re-parsed poc 6 at ev=5 and found it) and the run survived it. Actual run-2 wall:
  after pic 40 decode-kick the feed wrote a 5-byte payload mid-stream (114 src bufs
  remain, lvl=0x11ae1d ~ vififo full), esparser search timed out (200ms), session
  aborted ~5s in. Ratelimited dmesg may hide earlier timeouts. NEXT: P2 — instrument
  feed payload sizes + ts entries to attribute the 5-byte write. Board healthy,
  watchdog active, same boot.
- 2026-12-09 tick 3 — STEP P2 DONE (no rebuild needed — dyndbg + feed_cap experiments).
  The tick-2 "5-byte mid-stream feed write" was WRONG: it is the 5-byte hevc_eos_seq
  written by vdec_queue_eos at gst DEC_CMD_STOP/teardown. Full esparser.c dyndbg trace
  (boot 34945259, run3): 149/149 AUs = 2.24 MB fed in 4.2 s (16 MB vififo swallows the
  whole clip; feed gate never blocked), decode chain HEALTHY at 7.7 fps (30 kicks=30
  vendor-done=30 outputs, no NOREF/ff), then MCU never answered the pic-31 parse kick:
  40 s total kernel silence until 45 s KILL (rc=137). "114/119 bufs remain" =
  esparser_queued_bufs (fed−output), not unfed. Control run feed_cap=20 (delays source
  EOF to near-decode-end): wall UNCHANGED at 31 outputs → drain-race theory disproven,
  ~30-picture MCU silence is the true wall. feed_cap=2 starves vendor mc (BUFEMPTY
  st=22/20 storm) — MCU needs >3-AU lookahead. Board restored (cap=0, ratelimit=5,
  hevc-wd active). Evidence saved testdata/rouge-dmesg-34945259-p2-fullfeed.txt.
  NEXT: P3(a) parse-silence watchdog + freeze-state logging (ko build required).
