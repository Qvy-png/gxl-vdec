# HEVC on .136 — FINAL VERDICT (2026-12-19 06:15, after 22h / 20 ports / ~95 rolls)

## Bottom line
150/150 is NOT reachable on aml-2 (.136). The wall is the codec block itself:
after the first parser park, the board delivers ~2-4 AUs per parser-init AND
the decode engine produces no frames for post-park resumes. Every software
lever that could influence that has now been built, deployed, and measured.

## What the morning's "hardware wall" claim actually hid — 20 real driver fixes
(all on merge-hcodec, pushed to github Qvy-png/gxl-vdec + forgejo)
1. edabf97 SCRATCH_J stale-latch guard (AU2 wall -> AU4; the biggest single win)
2. b47705a/0aad8c4 SM recovery architecture
3. 17c14e5 port8: teardown refuses power-down while fetch live (bus-hang class 1)
4. 36fdcc4 port10: scratch-address restore after recovery (fakes 43->6)
5. 4e78d5a port11: 0e livelock escape (skip-until-IRAP)
6. b99dca2 port12: ff-storm escape dialect
7. 90f25bf docs: vendor restore_decode_state fully decoded (vh265 android-tv-13)
8. 8451fb2 port13: backward retry = vendor rollback port (checkpoint + re-decode same AU)
9. 4072648 port14: POC underflow rebase + garbage-checkpoint gate + rollback feed burst
10. c1643e3 port15: forced ladder out of parse-side 0e limbo
11. 26c96e1 port16: escalation measures REAL progress (dpb_adds, not ev_seq)
12. ba44bcc port17: recovery anchor ratchet
13. 4c88417 port18: host-side search timeout survivable under SM (was fatal at events=1)
14. 7d663a4 port19: ratchet steps by killer-AU size, 512K cap
15. 163c3c0 port20: session silence watchdog (covers the nothing-pending death class)

## Best-ever .136 state (port16/17 era, idr30): outputs=6, resumes=1, recovers=26
First real IDR-resume-after-recovery ever seen on this board (was 0 for all of Dec).

## Falsification matrix (all on .136, all post-guard)
| lever tried | result |
|---|---|
| content: 1080p30 / idr30 / simplep / allintra / idr2-720p / idr2-360p / crf40 | park at AU 2-4 after every init, always |
| feed: feed_cap 0/4, burst, rearm, PFIFO re-anchor | no effect on lifetime |
| microcode: mainline 3a18630b, vendor 7add9348, gxl_real_v8/v9 | v8 hangs, v9 clean-abort, none decode |
| clocks: 1200 fleet vs 1632 boost DTB | identical wall (boost reverted per fleet policy) |
| coexistence: venc blacklist, vdec isolation | unchanged |
| warmup run (cold-PFIFO protocol from h264 bench) | unchanged |
| rollback/retry: backward vendor retry, forward reskip, ratchet | fires (resumes=4 best) but post-park decode yields 0 frames |
| era-exact healthy binary (9b80a8bc) | no longer reproduces its Dec-9 results on this board |

## The remaining variable is silicon
.197 (rouge-c) banked 70/150 with the OLD stack (p4off, pre-guard) — its cap was
the AU2 misclassification bug, now fixed. The 20-port stack + a healthy-or-near
board is the ONLY path to 150/150. Kit: ~/hevcswarm/hevc197.sh + port20 ko
(5617ffb3) + clips; deploy = scp ko, insmod hevc_vendor_sm=1 hevc_sm_recover_max=60,
run gauntlet. Nothing else needs to be written first.

## Board state after this session
- .136 production ko in modules/extra UNTOUCHED (port5 guard-only, SM off) — H264
  299/300 + transcode stack intact
- codec block degrades under HEVC load: each grind run left the board less alive
  (final rounds: all-zero sessions at 400s uptime). Recommend no further HEVC
  experiments on .136 at all — the information yield is now zero.
- journal Storage=persistent enabled; watchdog recovery ~60s; warm reboot PHY-stall
  persists (unplug 60s needed after hangs).
