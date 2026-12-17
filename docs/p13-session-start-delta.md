# P13 — Vendor session-start & search-arm delta (entry 84, host-side analysis)

## 0. Why: the P8a verdict is CONFOUNDED

Entry-32 P8a measured AUTONOMOUS=0 / FALLBACK=38 and declared the reactive model
dead ("the vendor mc NEVER chains decode->search on this blob"). That verdict
rests on an unexamined assumption: that our hybrid's session start leaves the mc
in the same engine state the vendor's does. It does not. Three session-start
disciplines differ, and the vendor's autonomous decode->search chaining is a
PROPERTY OF EXACTLY THOSE THREE:

| discipline            | vendor (vh265.c)                     | our hybrid (codec_hevc.c)              |
|-----------------------|--------------------------------------|----------------------------------------|
| NAL_SEARCH_CTL init   | `0xc` @ hevc_dos_init :7182 ("ucode auto mode, and do not check vps/sps/pps/idr") | `0x4` @ start :1066 |
| NAL_SEARCH_CTL after headers | `0x2` @ :7741 (once vps+sps+pps+valid start slice) | never switched |
| engine arm            | `WRITE(DEC_STATUS, ACTION_DONE=0xff)` @ run() :9555, once per session, right before amhevc_start | preroll 5-kick (`CODED_SLICE_SEGMENT_DAT`) @ :982-984 every 200 ms until first event |

P8a armed the search-wait on an mc whose search engine was never started the
vendor way and whose skip-policy register sits in a different mode. AUTONOMOUS=0
therefore does NOT prove blob_12 can't chain — it proves our session-start
doesn't ask it to. The Goal's "full vendor state-machine port as ONE unit"
precisely includes these start disciplines; P8b "session-start alignment" was
prematurely marked MOOT.

## 1. Vendor NAL_SEARCH_CTL bit vocabulary (vh265.c:700-725 header comment)

```
bit 0:    0 = header auto parse; 1 = header manual parse
bit 1:    0 = auto skip for non-seamless stream; 1 = no skip
bit[3:2]: (valid when bit1==0) skip policy before first picture:
          0 = skip nal before first vps/sps/pps/idr
          1 = skip nal before first vps/sps/pps
          2 = ... + not decode until first I slice (slice addr 0)
          3 = auto skip before first I slice (nal_type 16..21)
bit[15:4]: nal skip count (manual mode)
bit 16:   EOS: 1 = do not send SEARCH_DONE to arm
bit 17-19: SEI fetch/parse policy; bit 20: Dolby-Vision meta
```

Decoded:
- vendor init `0xc` = auto-parse + skip-policy-3 (skip until first I-slice).
- our init `0x4` = auto-parse + skip-policy-1 (skip until first VPS/SPS/PPS).
- vendor post-header `0x2` = bit1 set = skip engine OFF entirely.

The skip engine staying ARMED mid-stream is a plausible contributor to the
pic-~30 wall class: policy-1/3 semantics are "before FIRST X" but the engine
still inspects every AU; the vendor explicitly disarms it (0x2) the moment the
first full picture is validated. Our tree never disarms.

## 2. Vendor search-arm sites (all DEC_STATUS=0xff writes, single-instance path)

- run() :9555 — session start, once: `WRITE(DEC_STATUS, ACTION_DONE)` then
  SBC/DECODE_SIZE init, backup_decode_state, timer, amhevc_start().
- isr skip path :7237 — WAIT_FLAG&=~2, `WRITE(ff)+MAIN_REQ` ("search next start code").
- isr error path :7386 — after manual-search skip recipe, `WRITE(ff)+MAIN_REQ`.
- work GET_DATA :9136/:9215 — BUFEMPTY top-up then ff/fd re-arm.

Steady loop per design doc §1: `9 -> 4 -> 8 -> 5 -> (MCU: decode + SEARCH) -> 9`.
The decode->search chain happens because the engine was armed with 0xff and the
skip policy is disarmed (0x2) — the mc then searches ahead on its own after
decoding. Our hybrid replaced the whole chain with per-picture host 4-kicks;
P8a only removed the 4-kick at ONE site without ever arming the engine.

## 3. P13 spec (param-gated, A/B-safe, one increment per board session)

`hevc_p13_search` module_param (int bitmask, default 0 = current behavior):
- bit0 (P13a): session start vendor-style —
  (i) `NAL_SEARCH_CTL = 0xc` instead of 0x4 at codec_hevc_start;
  (ii) preroll first-kick becomes `DEC_STATUS=0xff + kick` (search-arm) instead
       of the 5-kick; same 200 ms re-arm loop, same first-event stop condition.
- bit1 (P13b): disarm skip engine post-header — at the parse-done tail where
  the FIRST slice-type event is accepted (our dialect remap :3794-3806 already
  identifies slice vs header NALs), write `NAL_SEARCH_CTL = 0x2` once per
  session (new hevc field `p13_disarmed`).
- bit2 (P13c): reactive decode-done — re-enable the P8a search-wait at the
  vendor-DONE arbiter, now meaningful because (a)+(b) put the mc in vendor
  engine state. AUTONOMOUS counter is the discriminator.

Test order on board-D-wifi (after power cycle, behind H11/H10 in the queue):
p13=1 alone (does 0xff-arm + 0xc change the first-event/preroll behavior and
the outputs band?), then p13=3, then p13=7 with the reactive wait. Baseline
arm p13=0 same-ko. Harness = existing rolls-per-boot ladder model.

Verdict space:
- p13=7 shows AUTONOMOUS>0 => blob_12 DOES chain when armed vendor-style;
  P8a verdict formally reversed; the host-driven 4-kick sites become the
  removal target (this is the real P-core port, incrementally).
- p13=7 still AUTONOMOUS=0 with engine provably armed (log the 0xff write +
  first 0x9 arrival to prove arm) => reactive chaining genuinely absent in
  this blob; P8a verdict stands on new, sound evidence.
- p13=1/3 changes the outputs band either way => session-start matters on
  its own; fold into the RFC findings.

## 4. Safety

Pure ko, live-deploy /tmp only, board-D-wifi (UART-recoverable) — never board-A. All
writes are values the vendor driver writes routinely on shipping boxes
(0xc/0x2/0xff are vendor-native), so register-hazard risk is the lowest class:
no new offsets, no new values, only new TIMING of existing values. Watchdog
gate per doctrine (PID1 RuntimeWatchdog on board-D-wifi satisfies it).

## 5. board-D-wifi hostile-boot finding (same entry, read-only diagnostics)

Live board-D-wifi (boot a688df68, UART-recovered after the entry-77 hard hang) shows at
session start: `rawA1/rawB1: 8000 x8` + `hevc-rpm: ev=1 w0=80008000` — the
fake-RPM storm class proven dead on board-B/board-C — while a later session on the
same boot partially recovered (rawA2 first word 7ffc, 2 outputs). rmmod/insmod
per-roll reloads (4 ladder rolls) never cleared it. Conclusion: the VDEC MCU
stuck-state is inherited across WARM boots (the pre-hang session poisoned it);
per-session loadmc does not reset it. => a soft reboot will NOT fix a688df68;
only a full power cycle clears the MCU. Power cycle = 11th ask, and it is the
ONLY path to H11/H10/H13/P13 board time.
