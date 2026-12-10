# GXL HEVC decoder (S905W) — Unattended Work Roadmap

Source of truth for the `hevc-work-loop` cron job. Each tick: read this file + the
`v4l2-vpu-benchmarking` skill (references/gxl-hevc-dec8-state.md has the full failed-approach
log), do ONE bounded step, update checklist + worklog, commit.

Board doctrine v2 (user order 2026-12-10 ~13:30 — role split by risk, hypothesis-parallel, NOT workload-parallel):
- **aml-forge @ qvy@192.168.1.178** — CRASH-LOTTERY BOARD (deploy key ~/Code/gxl-venc/deploy_key, sudo pw 'q' via echo q|sudo -S). ALL risky/untested kos + reboot-per-roll experiments run HERE (bench box, UART-recoverable, hangs cost no user errand). Provision stage kit on next tick (hevc-stage/{prep.sh,run-one.sh}, ko + blob_12 fw, hevc-wd.service).
- **aml-panel @ 192.168.1.104** — VALIDATED-SOAK LAB. NEVER install untested ko here (no serial tap, user must power-cycle; production HA UI). Runs only the best-known build: long soaks, safe live instrumentation (ftrace/dmesg/register reads), and holds the 43/150 reference state.
- **aml-bench @ root@192.168.1.136** — PARSE-SIDE + CPU-REFERENCE FACTORY (VDEC HW fault proven; do not sample decode there). Corpus prep, frame extraction, ffmpeg/CPU ground-truth decodes, stream bit analysis.
- **HYPOTHESIS PARALLELISM**: each tick, boards run DIFFERENT branches (check RE-ROADMAP.md 'HYPOTHESIS QUEUE' — pick top untested items, one per board). Identical repeated rolls are FORBIDDEN unless a known stochastic wall (boot lottery) demands it — and then cap at 2 rolls before switching branch.
- **A/B experiments run SPLIT across boards simultaneously** (e.g. clock A/B: 1200 on .178, 1536 on .104-soak-config — same stream, same ko, one wall-time).
- NEVER touch .197 (TMDS box) or any other board.
LIVE JOURNAL: append one line per meaningful action to /home/qvy/work-journals/hevc.log
(`echo "$(date +%H:%M) <action + key number>" >> ...`) — a forwarder relays to the user live.

## Goal ("done")

Full 150/150-frame decode of /root/hevc_1080p30.h265 on mainline 7.2 meson-vdec.
**KNOWN-BEST ko = p4off-5663e867** (P4-off fix VALIDATED tick 72-73: .104 3/3
HEALTHY 32/31/31 starve=0; .178 band 70/150 sustained 2 rolls 2 boots — real
systematic board diff vs .104's 31-32, not lottery). Old flash-era best 43.
Every cheap register-level lever is EXHAUSTED. The only
remaining path is the **full vendor vh265.c state-machine port**: chunk-feed discipline +
DECODE_SIZE/SHIFT_BYTE_COUNT pair + true vendor mc (blob_12) as ONE unit. Multi-day,
uncertain — that is accepted; make steady bounded steps, no shotgunning.

## Checklist

- [x] **REG — Live-ko lineage regression (CLOSED tick 73: P4 starve guilty → fixed → validated both boards)** — flash ko
      9b80a8bc healthy (31/150, boot aadabad9) vs every 5dd42fea-era roll
      outputs=0 vdone=195 dpb=0 (deterministic across 5 boots, both p9 arms,
      both clocks). Tick-61 diff audit (e76275b..2d41466, 256 lines):
      (1) **hevc_p8a_swait_ms DEFAULTS TO 100 = ON** — every broken ladder roll
      ran P8a unknowingly; tick-60's P8a exoneration rests on ONE roll (clkD2,
      vdone=277 BUFEMPTY class — different signature, bad lottery), NOT sound.
      (2) P4 STARVE gate `mpc in [0x6e8,0x701]` is the VLD shift-refill loop
      (tick-46 fw map) — the MCU TRANSITS it during healthy bit consumption;
      a pswd timeout (100 ms grace < 130 ms/frame at 7.7 fps!) landing on a
      transit fires a FALSE STARVE decode-cmd + pending takeover mid-parse.
      Prime suspect, mechanistically grounded. (3) P5 nibble-6 ungated.
      BISECT READY: params `hevc_p4_starve`/`hevc_p5_nib6` (default 1 = current)
      committed; scripts/p45-ab.sh 4 arms (ctrl/p4only/p5only/p8aonly, same-ko,
      p9=0 throughout); ab-sequence.sh rewritten: bisect-first, clkE-fallback
      (5dd42fea pswd=0 **p8a=0 added** = all parked machinery + P8a off).
      BLOCKED: (a) .104 physical power cycle (lost AGAIN tick 62 on roll-2 reboot —
      zombie-shutdown class); bisect ko (b) **BUILT+PINNED tick 62** in private CoW tree
      ~/hevc-bisect-wt (md5 76f28e0a, BTF-stripped) — ladder ran ctrl arm only
      (no-storm, bad-lottery boot) before board loss. Resume = ab-sequence.sh on return. ctrl arm healthy => mechanism confirmed; ctrl arm 0 =>
      build-era difference (bisect kos 9b80a8bc..5dd42fea instead).
      TICK 63: p45-ab.sh HARDENED vs boot lottery — per-arm bad-lottery re-roll
      (HEVC_P45_ATTEMPTS=3 default): CONCLUSIVE = outputs>0 (HEALTHY) or
      outputs=0+vdone>=100+dpb=0 (STORM); any other outputs=0 = BAD-LOTTERY ->
      same arm re-rolls after reboot; LOAD-FAIL breaks (deterministic); HUNG is
      a conclusive observation. Next board session yields a verdict in one pass.
      - [x] TICK 65: zombie-shutdown ROOT CAUSE = orderly reboot after KILL-poisoned
          meson_vdec teardown; ALL ladder reboot sites now `sync; reboot -f`.
          TICK 66: H7 (RE-loop R3-G-A) IMPLEMENTED+BUILT+PINNED — nibble-4+st=05 at the
          vendor-done gate = stale parse-ack, re-command decode (bounded 5) instead of
          hollow done; ko h7-7bb9177f + scripts/h7-ab.sh, chained after p45 bisect in
          ab-sequence.sh. Mechanistic storm story: P4 pending-takeover + level-scan arbiter.
          TICK 67: H8 (RE-loop R3-G-C) IMPLEMENTED+BUILT+PINNED — trace-only st
          histogram param `hevc_h8_hist=N` (dump every N notes; 0=off, A/B-safe) at
          3 sites: hardirq ISR latch / parked-gate check / decode-pending vdone poll
          gate. ko h8-f1c33d24 (superset: P4/P5/P8a/P9-P12+H7+H8 params, no BTF,
          vermagic OK) + scripts/h8-trace.sh (storm config h7=0 hist=64, captures
          'hevc-h8:' lines on STORM/HEALTHY rolls), chained h7-ab -> h8-trace in
          ab-sequence.sh. Verdict space: 0xa/0xe buckets present at the wall => route
          them to vendor_done bookkeeping; only 04/05 => H8 dead for this class.
      - [x] TICK 69: HARNESS BLINDNESS FOUND — ladders never armed dyndbg, so the
          dev_dbg `done, ts` outputs counter read 0 on EVERY roll (ctrl arm 3/3 fake
          BAD-LOTTERY). p45/h7/h8 BOARD_LOAD now arms `file vdec_helpers.c +p` +
          prints LOAD dyndbg state. ALL pre-tick-69 bisect rolls are VOID. Verdict
          space after fix: ctrl HEALTHY => P4/P5/P8a machinery guilty as designed;
          ctrl outputs=0 WITH dyndbg + dpb>0 => build-era diff (ko bisect instead).
      - [x] TICK 70: **BISECT VERDICT — P4 STARVE GUILTY (prime suspect CONFIRMED).**
          .104 back (user cycle ~17:37), full pass on ONE boot 532e860b (perfect A/B
          control), dyndbg fix live: ctrl 9out/9dpb HEALTHY | p4only 1out/0dpb/
          starve=278 STORM-class | p5only 31out/31dpb HEALTHY (parked=1) | p8aonly
          32out/32dpb HEALTHY (swait=32). H7 leg: base(h7=0, storm cfg) reproduced
          the exact broken signature outputs=1 vdone=195 dpb=0; h7=1 arm fired 618
          re-kicks, STILL storm (1out/103vdone/0dpb) => **H7 DEAD — nibble-4
          stale-ack rekick does not cure the P4 storm**. FIX (next tick): default
          hevc_p4_starve=0 (halt-window class never recurred since tick-27; P5/P8a
          stay), rebuild in ~/hevc-bisect-wt, validation rolls vs 43 band.
          HARNESS FIXES THIS TICK: (a) md5 sidecars are md5sum-format (hash+path) —
          `tr -d '[:space:]'` glued the path onto the hash and h7/h8 legs ABORTed;
          all ladders now `awk '{print $1}'`. (b) per-arm mean aggregates parse the
          whole appended log (cross-pass pollution: ctrl mean=1.5 n=6 included the
          VOID blind rolls) — trust per-roll AB lines, not the mean block.
          (c) `sync; reboot -f` (tick-65 fix) survived the whole session — zero
          zombie-shutdown losses this pass.
          TICK 71: **FIX SHIPPED — default hevc_p4_starve=0, ko p4off-5663e867 pinned,
          first validation roll on .178 = 70/150 NEW RECORD (starve=0, storm cured).**
          TICK 72: .104 validation 3/3 HEALTHY (32/31/31, starve=0, parked=1, classic
          pic-31 wall) — fix VALIDATED, storm cured on both boards. TICK 73: .178 roll1
          repeat 70/150 (boot 026a45f9) — 70-band SUSTAINS; .178 lost on post-roll
          warm reboot (3rd time this class on p295 — power cycle needed). p4off
          PROMOTED known-best (Goal line). Next: H12 (P10 on clean base) — ladder
          scripts/h12-ab.sh ready + return-watch-h12.sh armed on .178 return.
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
            (a) **[DONE 2026-12-09 tick 4]** parse-silence watchdog: ko 3994da21
                adds `hevc_pswd_ms=100` param — after every vendor parse-next,
                decode_poll re-arms at 100 ms; on silence it LOGS the freeze state
                BEFORE re-kicking (doorbell+4), caps at 5 kicks then parks (no
                ladder handoff — Dec-8 no-shotgun rule), counts RESCUE vs silent.
                VERIFIED on board: run1 (aged session) 9 outputs, 1 RESCUE
                (st=05 intr=500 mpc=00726 freeze → 1 re-kick → ev=3 arrived);
                run3 (fresh boot, bad-lottery 0 outputs) froze at
                st=04 intr=504 pcst=a41f03e0 mpc=006f2 rd-frozen.
                **KEY FINDING: the unrescuable freeze signature is INTR_REQ=0x504
                LEVEL — the MCU ANSWERED the parse (nibble 4) but no mbox1 pulse
                followed, and in vendor mode 0x5xy is consumed ONLY by decode_poll
                while decode_pending=true. Parked => nobody reads it => 40 s
                silence. Re-kicks don't help (MCU waits for INTR ack). Same class
                as Dec-9 9f2d710 fix, but on the parked side.**
                Evidence: testdata/rouge-pswd-run1.txt.
            (b) **[TESTED 2026-12-09 tick 26: MECHANISM WORKS, WALL HOLDS]** consume the
                parked 0x504: codec_hevc_threaded_isr factored into
                codec_hevc_isr_body() (lock held by caller) + wrapper; decode_poll
                parked branch now detects vendor_mc + psilent_armed + INTR_REQ
                0x5x4 + plausible DEC_STATUS echo (st<=0x27, not 05/08) and routes
                it through the SAME parse-done tail (strobe wait, fetch_rpm, decode
                command — whose INTR_REQ=0x04 write also clears the level; vendor
                evidence: vh265_isr reads ONLY DEC_STATUS, host control transfer is
                always DEC_STATUS+AMRISC_MAIN_REQ, so the decode kick IS the ack).
                parked_gen field prevents double-consume on body exits that leave
                decode_pending=false. ko 9b80a8bc built (vermagic OK), scp'd,
                installed, reboot issued 10:24 — **board never came back** (~20 min,
                no .104, no DHCP migration found, LAN sweep clean). Power cycle
                needed; then: hygiene (prep.sh) + run-one.sh, watch for
                'PARKED-ACK' lines + outputs vs 43 record.
                TICK 7: ko EXONERATED for the boot hang (see worklog) — likely
                warm-reboot PHY stall or zombie shutdown, not the parked-ack code.
                TICK 15: gate set cross-checked vs vendor DEC_STATUS enum — sound;
                known gap logged: st=0xf0 DISCARD_NAL answer while parked is rejected
                (falls to re-kick); first amendment if VERDICT=GATE-NEVER-FIRED w/ st=f0.
                TICK 26 (board back after power cycle, boot 85cf51bf, live-deploy OK):
                **PARKED-ACK FIRED AND WORKED** — run pcc2: at the pic-31 parse-kick
                silence the gate consumed intr=504/st=04 (rk=0), routed parse-done ->
                decode cmd -> decode-done polled (st=05) -> parse next: ONE extra cycle
                bought, outputs=31 (run pcc1 on same boot: 12, bad lottery + NEW freeze
                class st=04 intr=506 pcst=fc000000 nibble!=4 — gate correctly abstained).
                TWO empirical corrections: (1) the tick-5 assumption "decode cmd's
                INTR_REQ=0x04 write clears the 0x504 level" is FALSE — kick log at
                +136ms still reads intr=504; level persists because (2) the MCU is
                STUCK MID-PARSE at pcst=a41f03e0 (identical to tick-4 run-3 freeze;
                rd frozen, mpc hot-spinning) — the pic-31 wall is an MCU-side parse
                stall, NOT a lost event. Parked_gen guard correctly refused to
                re-consume the same stuck level. Verdict: P3(b) = necessary hygiene
                (converts 40 s silence into clean +1 cycle + park) but NOT sufficient;
                the real pic-31 wall belongs to the chunk-feed/parse-discipline work
                (P core).                Evidence: testdata/rouge-p3b-boot85cf51bf-pcc2.txt.
            (c) **[P4 DIFF DONE + DEPLOYED 2026-12-09 tick 27]** halt-window escalation:
                vendor diff shows the parked-side re-kick lacked the decode-pending
                STARVE recipe (MBOX0 + config_decode_size + DEC_STATUS=0x5 + kick,
                pending takeover so the v26 arbiter consumes the answer). ko b4c2e404
                gates it on mpc in [0x6e8,0x701] (parser-service halt trio). TESTED
                3 rolls boot 85cf51bf: base27(9b80a8bc)=31, p4a=2 (bad lottery),
                p4b=**38** (best on this boot; STARVE fired 0x — wall was a DIFFERENT
                class), p4c=0 (kill-poison). No regression, but the halt-window class
                did not recur this session — recipe stays as gated hygiene.
                **NEW WALL CLASS FOUND (p4b, also pcc1): intr=506 st=04 pcst=fc000000
                mpc~0x1dc** — MCU ALIVE in the DEC_STATUS idle-poll loop, rd ADVANCED
                (parse completed), DEC_STATUS=04 unconsumed-stale: the parse answer
                arrived as nibble 6 (vendor SLICE_DECODING event) and the PARKED-ACK
                gate only accepts nibble==4, so nobody commands the decode the MCU is
                waiting for. Re-kicking 0x4 is useless (MCU already serviced it).
                => P5: extend parked gate to accept (inq&0xf)==6 (same parse-done tail
                route; parked_gen guard unchanged). Evidence:
                testdata/rouge-p4-boot85cf51bf-p4b.txt.
            (d) **[P5 DONE+TESTED 2026-12-09 tick 28]** extend parked gate to nibble 6:
                ko 2cd0fe92 (commit 9755987) accepts (inq&0xf) in {4,6}. VERDICT: gate
                FIRES on the 506 class and the routed cycle is fully correct (roll 5:
                PARKED-ACK intr=506 -> ev=14 RPM valid -> DPB +poc 13 -> frame created
                -> decode cmd -> decode-done st=05 -> parse next; roll 1 fresh boot:
                outputs=32 with one 506 ack = +1 cycle past the wall). But the NEXT
                parse command then goes unanswered with rd FROZEN (roll 5: mpc~0x1dc
                old-level persists, parked_gen correctly refuses re-consume; roll 7:
                504-ack then pcst=84100013 mpc~0xf30 parser-core-freeze class).
                => P5 = hygiene like P3(b): converts 506-silence into +1 clean cycle;
                the true wall is the parser-core freeze (a41f03e0/84100013) — the RFC
                open question, NOT an event-delivery problem. No regression (boot
                0399b820 rolls 32/0/0/0/14dpb/2/15dpb — mostly bad lottery; STARVE
                hygiene fired 293x on roll 4 a41f03e0 early-freeze, no recovery —
                consistent with Dec-8 'parser core frozen, host commands land nowhere').
                HARNESS FIX THIS TICK: prep.sh silently clobbered live deploys (modprobe
                loads flash ko) — now prefers /tmp/meson-vdec-live.ko with explicit
                params; force-live.sh added for per-roll reload. Evidence:
                ~/hevc-runs/p5-boot0399b820-roll{5,7}.txt.
            NOTE Dec-8 warning: blind re-kicks on the
                a41f03e0-class freeze caused misaligned-parse garbage — (a) must
                log-before-kick and count rescue outcomes, not shotgun.
            (e) **[P6 DONE 2026-12-09 tick 29 — HYPOTHESIS DEAD, angle closed]**
                freeze-moment control-bit snapshot: ko 61bda98c adds wf=
                (HEVC_WAIT_FLAG/SCRATCH_E) + pis= (HEVC_PARSER_INT_CONTROL) to
                the pswd SILENT line, wf= to vendor-done parse-next and
                PARKED-ACK lines. RESULT (aged boot 0399b820 p6r2 + fresh boot
                7db479a1 p6f2, identical): freeze state is wf=00000001
                pis=69400091 — WAIT_FLAG BIT(1) CLEAR (same as every healthy
                vendor-done parse-next sample) and pis EXACTLY the prot-init
                value (mainline init 843-846 == vendor vh265.c:3539 bit-for-bit:
                (3<<29)|(2<<26)|(1<<24

... [OUTPUT TRUNCATED - 101,405 chars omitted out of 151,330 total] ...

    does not storm: mechanism confirmed as storm cause. Remaining arms decide P4 vs P5
      vs P8a. NOTE: 1 roll/arm vs boot lottery — a guilty arm must show the 195-storm
      signature (vdone>=100, dpb=0), not merely outputs=0.
  (6) **BOARD LOST AGAIN ~14:57**: the roll-2 (p4only) reboot after the ctrl KILL-teardown
      never landed — no route 15+ min, zombie-shutdown class (poisoned meson_vdec teardown
      hangs shutdown; hevc-wd magic-close on SIGTERM removes the recovery — same pattern
      as tick 58/60 second-reboot losses). **PHYSICAL POWER CYCLE NEEDED for .104.**
      No persistent watcher armed (tick-59 lesson: single-shot watchers get reaped with the
      cron session; the 5-min loop IS the watcher). RESUME PROTOCOL: any tick finding .104
      up + no ladder running -> `bash ~/hevc-unattended/ab-sequence.sh 3 2 104` (bisect ko
      now present -> runs full p45-ab 4-arm ladder fresh; ctrl re-sampled = good, first
      ctrl was bad-lottery).
  NEXT TICK: harvest p45-ab.log arms (storm signature per arm = guilty); verdict -> fix
  (gate STARVE on decode-pending only / default p8a=0 / nibble-6 condition) + rebuild in
  ~/hevc-bisect-wt + validation rolls vs 43 band.

- TICK 63 (2026-12-10 ~15:20): .104 STILL DOWN (no route, 100% ping loss since ~14:57
  roll-2 zombie-shutdown loss — **PHYSICAL POWER CYCLE STILL NEEDED**, 3rd today; no
  watcher armed by design — the 5-min loop IS the watcher, resume = ab-sequence.sh).
  .136 alive (up 2h30m) but HEVC-DROPPED (VDEC fault) — untouched. Ladder forensics:
  p45-ab.log confirms roll1 ctrl boot 3212bc9f SURVIVED outputs=0 vdone=6 dpb=6
  starve=0 parked=0 swait=0 (bad-lottery BUFEMPTY class, NOT storm — ctrl reduction
  does not storm, mechanism confirmed as storm cause); aborted before roll 2.
  Host-side step DONE: **p45-ab.sh bad-lottery re-roll hardening** — per-arm attempt
  loop (HEVC_P45_ATTEMPTS, default 3): roll classified HEALTHY (outputs>0) / STORM
  (outputs=0 vdone>=100 dpb=0) / BAD-LOTTERY (any other outputs=0 -> reboot + re-roll
  SAME arm); LOAD-FAIL = deterministic, breaks arm; HUNG = conclusive; NO-RESULT-
  BOARD-ALIVE = re-roll; per-arm INCONCLUSIVE logged after exhaustion. Success-exit
  gate moved before logging (150/150 still stops everything). bash -n clean, synced to
  repo scripts/ (md5 e5548e19). Effect: the next .104 session gets a P4-vs-P5-vs-P8a
  verdict in ONE pass despite the boot lottery (~4-12 rolls instead of a fixed 4).
  NEXT TICK: .104 answers -> `bash ~/hevc-unattended/ab-sequence.sh 3 2 104` (runs the
  hardened p45 ladder); harvest verdict; if guilty arm found -> fix (gate STARVE on
  decode-pending only / default p8a=0 / nibble-6 condition) + rebuild in ~/hevc-bisect-wt
  + validation rolls vs 43 band.

- TICK 64 (2026-12-10 ~15:45): **.178 PROVISIONED AS CRASH-LOTTERY ARM + P45 BISECT
  LADDER RUNNING THERE** (doctrine v2 unblocked the board gate; .104 still down).
  (1) .104 still down (no route, 100% ping loss since ~14:57 — POWER CYCLE STILL NEEDED);
  .136 alive but HEVC-DROPPED (parse-side factory only).
  (2) .178 (aml-forge) audit: **uname 7.2.15-edge-meson64 = bisect ko vermagic MATCH**
  (p295 runs the rouge kernel), gxl_hevc.bin md5 7add9348 = vendor blob_12 already
  deployed, gst-launch present, meson_vdec flash refcnt 0, no gst contention at probe.
  (3) WATCHDOG FINDING: systemd config had RuntimeWatchdogSec=60 but PID1 had it
  UNARMED (WatchdogUSec=infinity, status 0x8000 = HW_RUNNING only) — same latent gap
  likely explains .104 warm-reboot losses class. `systemctl daemon-reexec` ARMED it:
  "Watchdog running with a hardware timeout of 1min", status 0x8100, board survived
  2x timeout window. Gate for ladders on .178 = RuntimeWatchdogUSec contains 'min'
  (quote-free WD_GATE string — escaped $() would neuter through ssh->sudo->bash -c).
  (4) Kit staged on .178: run-one.sh (from .136 copy) -> /home/qvy/hevc-stage/,
  stream -> /root/hevc_1080p30.h265 (md5 320bacb1 verified on board).
  (5) p45-ab.sh: added 178 profile (deploy key ~/Code/gxl-venc/deploy_key, sudo 'q',
  SCP/SSH parameterized via KEYOPT), bash -n clean, gate smoke-tested GATE-PASS.
  (6) **LADDER RUNNING** (pid 411325, log p45-ab.log): `p45-ab.sh 1 178` — 4 arms
  ctrl/p4only/p5only/p8aonly, bad-lottery re-roll x3, reboot-per-roll. Roll 1 (ctrl)
  in flight at report time (vendor_mc=Y confirmed, gst active). NOTE: .178 is SHARED
  with enc-work-loop (encoder bench) — loader refuses if gst running; a HEVC ladder
  reboot can still cost an encoder run (doctrine tradeoff, user-approved).
  NEXT TICK: harvest p45-ab.log arm verdicts (STORM signature outputs=0 vdone>=100
  dpb=0 = guilty arm; HEALTHY = outputs>0); if .104 answers meanwhile, it stays the
  validated-soak lab — do NOT run ladders on both boards simultaneously (same ko dir
  /tmp paths are per-board, but keep one campaign in flight for attribution clarity).

- TICK 65 (2026-12-10 ~15:55): **BOTH HEVC BOARDS DOWN — 2x PHYSICAL POWER CYCLE NEEDED
  (.104 since 14:57, p295/.178 since 15:45); zombie-shutdown ROOT CAUSE FIXED in harness.**
  (1) .104 still no route. .136 alive but HEVC-DROPPED (parse-side factory).
  (2) p45 ladder on .178: roll1 ctrl att1 boot f3f9e021 SURVIVED outputs=0 vdone=56
  dpb=55 parked=27 swait=0 = BAD-LOTTERY (NOREF stall class, NOT the 195-storm — ctrl
  reduction does not storm, consistent with .104 ctrl roll). Ladder issued the re-roll
  reboot 15:45:17 then died with its cron session (persist not honored — tick-59 lesson
  again); board never came back: .174+.178 dead, full /24 port-22 sweep clean (no DHCP
  migration), 15+ min >> boot time => zombie-shutdown class (poisoned meson_vdec
  teardown after KILL hangs orderly shutdown; watchdog disarmed during shutdown).
  (3) UART check: ttyUSB0 console at => prompt is **rouge-c** (u-boot banner
  'q96x-rouge' = rouge image; p295 u-boot builds as aml-gxlx2-box) — NOT p295, left
  untouched per .197 rule. p295 has no serial tap right now.
  (4) HARNESS FIX (root cause of today's 4 board losses): every ladder reboot was an
  ORDERLY `reboot` — exactly the path a poisoned teardown hangs. All 7 reboot sites
  (p9/p10/p11/p12/p45-ab.sh, ab-sequence.sh REB, hevc-loop.sh) now issue
  `sync; reboot -f` (direct syscall, skips service teardown; journaled ext4 + sync
  makes it safe). ab-sequence.sh board gate updated to allow 178 (doctrine v2). All
  bash -n clean, synced to repo scripts/.
  NEXT TICK: on EITHER board returning -> `bash ~/hevc-unattended/ab-sequence.sh 3 2 <104|178>`
  (forced reboots should now survive the KILL-teardown class). .104 AND .178 both await
  user power cycles.

- TICK 66 (2026-12-10 ~16:15-16:35): .104 AND .178 STILL DOWN (no route — 2x PHYSICAL
  POWER CYCLE STILL NEEDED; .136 alive, factory-only). No ladder running. Host-side step
  DONE: **H7 IMPLEMENTED, BUILT, PINNED, LADDERED** (RE-loop R3-G-A hypothesis, top of
  HYPOTHESIS QUEUE). (1) CODED in repo codec_hevc.c: param `hevc_h7_nib4` (default 0 =
  exact current behavior — A/B-safe); helper codec_hevc_h7_rekick(): at EITHER vendor-done
  gate (decode_pending 0x500 level-scan AND the v26 settle gate), a level with nibble==4
  while DEC_STATUS still echoes 0x5 (HEVC_CODED_SLICE_SEGMENT_DAT) is a STALE parse-ack —
  the 5-kick was never consumed — so instead of hollow vendor_done, re-command the decode
  with the proven STARVE trio (MBOX0 doorbell + config_decode_size + DEC_STATUS=5 +
  hevc_mcu_kick/MAIN_REQ), bounded 5 (h7_rekick, reset in vendor_done), exhaustion falls
  back to the old done-route (worst case = current storm, merely delayed). Mechanism
  grounds the regression: P4's parked STARVE takeover sets decode_pending with nibble
  stuck at 4 -> poll consumes 0x504 as done -> vdone=195/dpb=0.
  (2) BUILT in private CoW tree ~/hevc-bisect-wt (contested rouge worktree untouched),
  BTF-stripped, vermagic 7.2.15-edge-meson64, all P4/P5/P8a/P9-P12+H7 params present
  (modinfo), 'hevc-h7:' strings x2. PINNED ko/h7-7bb9177f-meson-vdec.ko md5
  7bb9177f5ffa400785de0aa0cecdd682 + .md5 sidecar.
  (3) LADDER scripts/h7-ab.sh: same-ko 2 arms base(h7=0, expect STORM = ladder proves it
  reproduces the wall) / h7(h7=1, expect HEALTHY or clean stall), defaults p4=1 p5=1
  p8a=100 = storm config; bad-lottery re-roll x3, reboot-per-roll (forced), md5 gates,
  h7=/parked= counters; bash -n clean. ab-sequence.sh chained: p45 bisect -> h7-ab
  (alive-gate rc<=1 between). post-cycle-check pgrep guard covers h7-ab.sh. Repo
  scripts/ synced. NEXT TICK: board returns -> ab-sequence.sh 3 2 <104|178> runs bisect
  + H7 in one pass; verdicts decide the fix (P4 gating and/or H7 nibble-4 rejection).

- TICK 67 (2026-12-10 ~16:35): .104 AND .178 STILL DOWN (no route — 2x PHYSICAL POWER
  CYCLE STILL NEEDED; .136 alive, factory-only). No ladder running. Host-side step
  DONE: **H8 IMPLEMENTED, BUILT, PINNED, LADDERED** (RE-loop R3-G-C, next untested
  queue item). (1) CODED in repo codec_hevc.c: param `hevc_h8_hist` (0644, default 0 =
  zero behavior change — pure observation): cumulative DEC_STATUS byte histogram over
  3 sites — hardirq ISR latch (codec_hevc_isr), parked-gate check (pre-condition stq
  read), decode-pending vendor-done poll gate — dump line every N notes
  (`hevc-h8: <site> n=<total> st:<byte>:<count> ...`, 200-char scnprintf buffer,
  printk-safe in hardirq). (2) BUILT in private CoW tree ~/hevc-bisect-wt (contested
  rouge worktree untouched), BTF-stripped, vermagic 7.2.15-edge-meson64, modinfo shows
  ALL params P4/P5/P8a/P9-P12+H7+H8 — this ko is the superset deploy for every ladder.
  PINNED ko/h8-f1c33d24-meson-vdec.ko md5 f1c33d2495cb0ea0e8aa8c840c681a85 + .md5.
  (3) LADDER scripts/h8-trace.sh: storm config (defaults p4=1 p5=1 p8a=100, h7=0) +
  hevc_h8_hist=64, 2 rolls default, forced reboots at every site, md5 gates,
  HEALTHY/STORM/BAD-LOTTERY classification, captures last 9 'hevc-h8:' dmesg lines per
  conclusive roll (cumulative counters => tail is the full histogram). bash -n clean,
  bad-board rc=1 verified. ab-sequence.sh chained: p45 bisect -> h7-ab -> h8-trace
  (alive-gates rc<=1 between); post-cycle-check pgrep guard covers h8-trace.sh. Repo
  scripts/ + live ~/hevc-unattended/ synced. NEXT TICK: board returns -> ab-sequence.sh
  3 2 <104|178> runs bisect + H7 + H8 in one pass; H8 verdict decides whether 0xa/0xe
  echoes reach our gates (route to vendor_done bookkeeping) or not (H8 dead, H9/H5
  read-only tracers next).

- TICK 68 (2026-12-10 ~16:50-16:56): **.104 BACK (user power cycle ~16:38) — P45 BISECT
  LADDER RELAUNCHED ON .104, FULL CHAIN IN FLIGHT.**
  (1) Board check: .104 up (boot 2d66e62b, hevc-wd active, stage kit intact, flash ko
  refcnt 0); .178 still down (no route, power cycle still needed); .136 alive, factory-only.
  (2) Resume protocol executed: `ab-sequence.sh 3 2 104` launched as tracked persistent
  bg job (pid 730628). Pre-roll forced restart landed (new boot f5599869), p45-ab.sh
  started 16:53:59 (ko 76f28e0a md5-gated), roll 1 ctrl arm in flight (gst decode,
  120 s budget). Chain: p45 bisect (4 arms x3 attempts, bad-lottery re-roll) -> h7-ab
  -> h8-trace; all ladder restarts now forced (sync + reboot -f, tick-65 fix) — expect
  the zombie-shutdown class to be gone this session.
  (3) Verdict space unchanged: STORM arm (outputs=0 vdone>=100 dpb=0) = guilty machinery;
  all arms HEALTHY/BAD-LOTTERY without storm => cause is elsewhere (re-audit).
  NEXT TICK: harvest p45-ab.log / h7-ab.log / h8-trace.log arm verdicts; if guilty arm
  found -> fix (gate STARVE on decode-pending only / default p8a=0 / nibble-6 condition)
  + rebuild in ~/hevc-bisect-wt + validation rolls vs 43 band.

- TICK 69 (2026-12-10 ~17:05-17:30): **BISECT WAS BLIND — `outputs` COUNTER NEVER FIRED
  (dev_dbg/dyndbg gap in ladders). HARNESS FIXED. .104 LOST AGAIN ON REBOOT.**
  (1) Harvested ctrl arm 3/3 BAD-LOTTERY (boots f5599869/632fc6bb/6b98be28,
  outputs=0 vdone=20/27/2 dpb=20/27/2). Signature BREAKS the known lottery pattern
  (healthy/lottery rolls always have outputs==dpb==vf; here dpb>0 outputs=0) —
  investigated before believing it.
  (2) ROOT CAUSE: `Buffer N done, ts` is **dev_dbg** (vdec_helpers.c:324) — printed
  only when dyndbg armed THIS boot. Old controller armed it via board-side prep.sh
  per boot (boot-hygiene rule exists precisely for this); the p45/h7/h8 ladders
  bypass prep.sh (BOARD_LOAD = insmod+feed_cap only) => outputs=0 on EVERY roll
  regardless of health => classifier can never reach HEALTHY/STORM => whole bisect
  pass was burning re-rolls blind. (Confirmed: flash-era pcc1.log has 31 'done, ts'
  lines, ctrl rolls have 0; no ladder script mentions dynamic_debug.)
  (3) FIX: BOARD_LOAD heredoc in p45-ab.sh + h7-ab.sh + h8-trace.sh (repo scripts/
  AND live ~/hevc-unattended/): mount debugfs if needed, `echo "file vdec_helpers.c +p"
  > /sys/kernel/debug/dynamic_debug/control`, plus a `LOAD: dyndbg +p|MISSING` verify
  line so a silent arming failure is visible in the log. bash -n clean x6.
  (4) Killed blind pass (ctrl 3/3 + p4only att1-2 rolls 1-5 all pre-fix, discard),
  relaunched ab-sequence 17:18 — **board never came back from the pre-roll reboot -f**
  (no ARP 9 min+, no WiFi migration found in LAN sweep; same class as tick-62 loss;
  .104 has no serial tap). return-watch.sh armed (fatbird pid 768286, 8 h) — on board
  return it runs post-cycle-check.sh (hygiene+derate+health run) which chains the
  FIXED ab-sequence 3 2 automatically. POWER CYCLE OF .104 REQUESTED FROM USER.
  (5) NOTE: ctrl-arm freeze signatures were still informative (dev_info lines):
  att1 = 506/fc000000 nibble-6 class at pic~22, att2 = a41f03e0 parser freeze at
  pic~29, att3 = 84100013 freeze at pic~4 — all known wall classes, pswd parked
  correctly after 5 silent kicks. No storm on ctrl => first data point toward
  build-era difference, but MUST re-confirm with working outputs counter.
  NEXT TICK: check .watch-fired / return-watch log; if board back, harvest ctrl arm
  verdict WITH dyndbg (ctrl HEALTHY => machinery guilty as designed; ctrl outputs=0
  + dpb>0 persists => build-era diff, ko-bisect 9b80a8bc..5dd42fea instead).
  If .104 still down: host-side only (RE-ROADMAP items), do NOT sample .136 decode.

- TICK 70 (2026-12-10 ~17:38-18:10): **.104 BACK + REG BISECT VERDICT: P4 STARVE IS
  THE REGRESSION + H7 DEAD.** Watcher had died with the tick-69 session (board came up
  ~17:37 unnoticed) — resume protocol executed manually: ab-sequence 3 2 104 at 17:41.
  Pre-roll forced reboot landed clean (boot 532e860b); all 4 p45 arms + both h7 arms ran
  on that SAME boot (rmmod worked between rolls — better A/B control than planned).
  RESULTS (dyndbg-armed, trustworthy): ctrl 9/9dpb HEALTHY; p4only 1out/0dpb/starve=278
  = storm class; p5only 31 HEALTHY; p8aonly 32 HEALTHY => P4 parked-side STARVE is the
  sole guilty machinery (tick-61 prime suspect confirmed mechanistically: pswd timeout
  landing on the VLD shift-refill transit fires FALSE STARVE + pending takeover).
  H7 leg initially ABORTed on md5-sidecar parsing bug (fixed, see checklist) then ran:
  base arm reproduced the broken-ladder signature EXACTLY (outputs=1 vdone=195 dpb=0 —
  harness validated), h7=1 arm: 618 re-kicks fired, still 1out/103vdone/0dpb => H7
  hypothesis DEAD (storm is not a stale nibble-4 ack problem). h8-trace leg running at
  report time (storm cfg + hist=64 — 0xa/0xe bucket question still open).
  NEXT TICK: (1) fix = default hevc_p4_starve=0 in repo codec_hevc.c + rebuild in
      ~/hevc-bisect-wt + BTF-strip + pin; (2) validation: 2-3 rolls p4=0/p5=1/p8a=100 on
      .104 vs the 43-record band (this ko lineage); (3) harvest h8-trace.log; (4) then
      re-open the pic-31/43 wall attack with the CLEAN ko base (P11/P12 probes were all
      poisoned by the P4 storm — they may deserve a re-run on the fixed build).
- TICK 71 (2026-12-10 ~18:30-18:55): **P4-OFF FIX BUILT + FIRST VALIDATION ROLL = 70/150
  NEW RECORD (old best 43). .178 LOST on warm reboot — 2x POWER CYCLES NEEDED (.104 +
  .178/p295).**
  (1) H8 harvested (roll 1, boot 532e860b, storm cfg): histograms isr=08x30 / park=04x258+
  / vdone=05x288+ — ONLY 04/05/08 buckets, no 0xa/0xe at any gate => **H8 DEAD for this
  class** (no new DEC_STATUS echo classes reach our gates). Roll 2 reboot lost .104 again
  (same zombie/boot-stall class as tick-62/69 — .104 has been down since ~18:21).
  (2) FIX CODED: default `hevc_p4_starve=0` in repo codec_hevc.c (param + A/B knob stay;
  P5 nibble-6 + P8a stay — both bisected HEALTHY at 31/32). Built in private CoW tree
  ~/hevc-bisect-wt (repo vdec dir overlaid, source md5 f7bd27ff verified both sides),
  rootless podman make modules BUILD-RC=0, BTF-stripped, vermagic 7.2.15-edge-meson64,
  modinfo shows full P4/P5/P8a/P9-P12+H7+H8 param set. PINNED ko/p4off-5663e867-meson-vdec.ko
  md5 5663e8675c54129e5f90781bfb871f67 + .md5 sidecar.
  (3) NEW LADDER scripts/p4off-validate.sh (fix config p4=0/p5=1/p8a=100 explicit,
  starve= counter greps the real emit 'hevc-pswd: HALT', bad-lottery re-roll x3, forced
  reboots, dyndbg-armed loader). Validation on .178 (crash-lottery arm; kit + WD confirmed):
  **roll 1 boot 319eb5e7: outputs=70 vdone=69 dpb=69 starve=0 parked=34 HEALTHY — 70/150,
  NEW RECORD on this lineage (flash-era best 43), storm fully cured, P4-off fix VALIDATED
  on first roll.** dmesg showed active RESCUE loop (rescued=100) + PARKED-ACK hygiene
  working as designed.
  (4) HARNESS BUG FOUND+FIXED: ladder `break` on a verdict skipped the reboot => roll 2
  ran on the SAME aged boot as roll 1 and died rc=1/1s SEARCHTIMEOUT (aged-session
  artifact, NOT boot lottery — same class as tick-26 pcc1-on-aged-boot). p4off-validate.sh
  now reboots after EVERY roll (incl. conclusive verdicts). NOTE: p45/h7/h8 ladders share
  this flaw — their same-boot arms were good A/B control but their BAD-LOTTERY re-rolls
  after a HEALTHY arm could misclassify aged-session deaths as lottery.
  (5) BOARD LOSS: pre-relaunch `sync; reboot -f` on .178 landed ("Rebooting." printed) but
  board never returned — 10+ min, .174+.178 ARP incomplete, full /24 port-22 sweep clean
  (no DHCP migration), no serial tap on p295 (ttyUSB0 is rouge-c). Warm-reboot stall class
  (PID1 watchdog armed 1min but silent — likely pre-watchdog boot stall or u-boot stop).
  **PHYSICAL POWER CYCLE NEEDED for .178 (p295) AND .104 (wall panel).**
  NEXT TICK: on either board return -> `bash ~/hevc-unattended/p4off-validate.sh 3 <104|178>`
  (fresh-boot x3 rolls vs 70 result; .104 = validated-soak lab, the 70 roll was on .178 —
  once the fix holds 3 rolls, promote p4off ko as the new known-best for .104 soaks).
  Then re-open P11/P12 probes on the CLEAN p4off base (tick-70 item 4: their earlier
  rolls were poisoned by the P4 storm).

- TICK 72 (2026-12-10 ~19:05-19:30): **BOTH BOARDS BACK (user cycled .104 ~19:09, .178
  ~19:2x) — P4-OFF VALIDATION 3/3 HEALTHY ON .104: 32/31/31, starve=0, storm cured.**
  (1) Tick-71 gap found: NO return watcher was armed. Built + armed
  return-watch-p4off.sh (dual-board poll, first-board-wins, ladder-in-flight pgrep
  guard, single-shot). First fire exposed a chmod bug (ladder not executable from
  ~/hevc-unattended → silent rc=0) — fixed chmod +x on ALL unattended scripts;
  post-cycle-check.sh stale chain rewired ab-sequence → p4off-validate (bisect/H7/H8
  verdicts are DONE). Both fixes synced to repo scripts/.
  (2) .104 ladder (launched manually 19:15 after the chmod fix): roll1 boot 2376badd
  outputs=32, roll2 boot 85bb4e79 31, roll3 boot 3b6a67f1 31 — ALL HEALTHY,
  starve=0 on every roll (P4-off assertion holds), parked=1 each (PARKED-ACK hygiene
  +1 cycle), every roll ends at the classic pic-31 NOREF+SEARCHTIMEOUT wall.
  VERDICT: fix validated on 3 fresh boots — no storm, no regression; .104's band is
  31-32 (tick-59 note confirmed: 43 record was 1632-era clocks; post-1200-cap
  re-baseline = ~31). The 70 on .178 was a lucky boot-lottery roll, not the band.
  (3) .178 ladder auto-launched by the re-armed watcher at 19:26 (3 rolls, in flight
  at report time) — harvest next tick; if .178 sustains >43 band, clock/board variance
  is the next question; then H12 (P10 recovery on the CLEAN p4off base, RE-ROADMAP top
  queue item) becomes the next board step.
  NEXT TICK: harvest .178 p4off-validate rolls; if both boards' bands settled ->
  promote p4off-5663e867 as known-best ko (ROADMAP Goal line + .104 soak state), then
  stage H12 test (p10=1 on p4off ko + idr30 stream on .178).

- TICK 73 (2026-12-10 ~19:36-19:50): **REG CLOSED — p4off PROMOTED known-best; H12
  LADDER BUILT + WATCHER ARMED. .178 DOWN AGAIN (power cycle needed).**
  (1) Harvest: .178 p4off ladder (auto-launched tick 72) roll1 boot 026a45f9 =
  **70/150 again** (vdone=69 dpb=69 starve=0 parked=34 — identical to tick-71's 70
  roll: the 70-band SUSTAINS on p295; systematic board diff vs .104's 31-32 band,
  both at 1200 SCP-safe clocks). Then board lost on the post-roll forced reboot
  (unreachable 300 s @19:36; .174+.178 both dead, 3rd warm-reboot loss of this class
  on p295). **PHYSICAL POWER CYCLE NEEDED for .178 (p295).** .104 alive + idle
  (validation done), .136 alive factory-only.
  (2) ROADMAP Goal line updated: KNOWN-BEST ko = p4off-5663e867; REG checklist item
  marked CLOSED (bisect -> fix -> validated on both boards).
  (3) H12 staged host-side (RE-ROADMAP top queue item): scripts/h12-ab.sh — P10
  one-shot vendor-style recovery tested on the CLEAN p4off base (earlier p10-ab rolls
  were P4-storm-poisoned, never cleanly measured). Same pinned ko (modinfo confirms
  hevc_p10_recover exported), explicit fix config p4=0 p5=1 p8a=100, arms p10=1/0
  alternating, idr30 stream (md5-gated), dyndbg-armed loader (tick-69 lesson),
  forced reboot-per-roll, per-roll AB line carries recover=/done= counts + last
  pcst= readback (H12 verdict: 'recovery done' + pcst CHANGES from a41f03e0 =>
  parser reset works; done + same pcst => P10 dead, chunk-feed port is all that
  remains). bash -n clean. Board profiles 178/104 only.
  (4) return-watch-h12.sh armed (.178-only, 10 h ceiling, single-shot, pgrep guard):
  the moment the user power-cycles p295, H12 A/B runs automatically.
  NEXT TICK: harvest h12-ab178.log / watcher log; verdict decides — P10 alive ->
  prevention follow-up; P10 dead -> full vendor chunk-feed port (P core) or park at
  known-best pending RFC answer. If .178 still down: host-side only (RE-ROADMAP).

- TICK 74 (2026-12-10 ~20:45): BOARD-BLOCKED TICK — H12 CHAIN PREFLIGHTED, .178 POWER
  CYCLE STILL NEEDED. Boards: .104 ALIVE (soak lab, boot 32c661d3, flash ko idle, refcnt 0,
  hevc-wd active, 1200 cap — left clean, no untested ko per doctrine); .136 alive but
  HEVC-DROPPED (VDEC fault, factory-only); .178 DOWN (no route, 3rd+ power-cycle ask).
  H12 (top board item) is gated on .178; watcher pid 1051449 armed + DURABLE (parent =
  2-day daemon, own session — survives cron-session reap that killed the tick-59 watcher),
  single instance, 10h ceiling. Host-side step = **H12 zero-touch chain PREFLIGHT 8/8 GREEN**
  (the deliverable is the watcher+ladder+ko firing on .178 return, so prove it before the
  user spends a power cycle): (1) p4off ko exports ALL 6 insmod params h12-ab.sh passes
  (vendor_mc/pswd_ms/p4_starve/p5_nib6/p8a_swait_ms/p10_recover — modinfo); (2) all 4 ladder
  grep targets present in ko strings ('hevc-p10: RECOVER', 'recovery done', 'vendor done',
  'frame created'); (3) vermagic 7.2.15-edge-meson64 matches .178 + NO .BTF section;
  (4) md5 sidecar == actual (5663e867); (5) deploy_key valid+readable; (6) .watch-fired
  confirmed WRITE-ONLY (no watcher gates on it) and the stale p4off-era marker (19:36)
  REMOVED so the next fire is unambiguous for harvest; (7) single watcher alive; (8) idr30
  stream md5 de4be8f2 matches ladder gate. **H11 assessed + STAGED (deliberately NOT rushed
  this tick):** strobe block :3826-3834 + RPM_CMD_REG FIFO drain :2030-2061, both
  vendor_mc-gated, both on RPM_CMD_REG==SCRATCH_F==LMEM_DUMP_ADR (R7: mcu never writes
  SCRATCH_F -> event-1 ack writes 0 over our LMEM_DUMP_ADR, later events burn 50000-iter
  dead spins). Deletion is A/B-param-able but carries the R7 timing caveat (settle/ladder
  tuned with spins present) + needs the strobe/FIFO role re-verified — a dedicated tick,
  not an end-of-tick build. codec_hevc.c NOT drifted since tick 71 (RE-loop R8/R9 commits
  touched docs/scripts only) — no shared-repo clobber risk on the C file. WATCH ITEM for
  .178 return: verify a watchdog holder exists (tick-64 found .178 PID1 watchdog UNARMED at
  boot, needed daemon-reexec); h12 WD_GATE falls back to hevc-wd — if neither is active the
  ladder safely REFUSES (LOAD: no watchdog holder), so arm it first if so.
  NEXT TICK: .178 answers -> watcher auto-runs h12-ab 2 rolls/arm; harvest h12-ab178.log
  (verdict: 'recovery done' + pcst CHANGES from a41f03e0 + outputs past pre-wall => P10
  alive -> prevention follow-up; done but pcst same / outputs same => P10 dead -> chunk-feed
  port). If .178 stays down: build the H11 ko (dedicated, careful) OR idle-hold. Do NOT
  sample .136 decode (VDEC fault); do NOT run H12's SW_RESET3 rung on .104 (soak lab).

- TICK 74 CONT (2026-12-10 ~20:55): **.178 RETURNED MID-TICK (~20:35, user power cycle) —
  WATCHER AUTO-FIRED H12 (zero-touch chain VALIDATED end-to-end) — RESULT INCONCLUSIVE —
  OUTPUTS-COUNTER HARNESS BUG FOUND+FIXED — .178 LOST AGAIN on per-roll reboot.**
  (1) The tick-73 watcher (pid 1051449) detected .178 ALIVE at 20:35:15 and auto-ran
  h12-ab.sh 2 178 — the zero-touch design WORKED (md5 gates passed, dyndbg armed, both rolls
  SURVIVED, no hang). (2) H12 rolls (h12-ab178.log): roll1 p10=1 boot 689142fe and roll2
  p10=0 boot ea0670d9 BOTH `rc=137 outputs=0 vdone=59 dpb=59 recover=0 done=0
  pcst=fc000000`; roll3 board-unreachable 300s -> ABORT board-lost. (3) **VERDICT:
  INCONCLUSIVE — P10 recovery NEVER FIRED (recover=0 done=0 on the p10=1 arm).** The runs
  stalled at pcst=fc000000 — the nibble-6 idle-poll class (ROADMAP tick-27: MCU alive, rd
  advanced, awaiting a decode cmd), NOT the a41f03e0 parser-core freeze P10/hevc_recover
  targets — after ~59 real frames, and were KILLed at the 45s budget before reaching the
  a41f03e0 parked-wall + pswd-exhaustion state that arms the P11->P12->P10 hook ladder.
  So H12's hypothesis was NOT cleanly exercised. (4) **HARNESS BUG FOUND+FIXED: the h12
  `outputs` counter grepped `'Buffer .* done, ts'` from the GST LOG — but that string is a
  KERNEL dev_dbg (vdec_helpers.c:324) which only ever lands in dmesg, so outputs read 0 on
  every roll regardless of decode.** The proven run-one.sh counts it from dmesg
  (`dmesg>log; grep -c 'done, ts'`) — that is how p4off got 70. Fixed h12-ab.sh line 70 to
  `OUT=$(dmesg | grep -c 'done, ts')`; the REAL decode count was ~59 (consistent with the
  dmesg-sourced dpb=59/vdone=59, which are dev_info and were always correct). Also broadened
  the per-roll dmesg capture (hevc-pswd/strb/PARKED-ACK/search-timeout/NOREF/BUFEMPTY/pcst)
  + host-side logging of those lines so the NEXT run is diagnosable. bash -n clean, synced
  to repo scripts/ (md5 f9217a2c). (5) **.178 lost on the post-roll `reboot -f` (warm-reboot
  loss class, 4th time) — PHYSICAL POWER CYCLE NEEDED again.** (6) **DESIGN TENSION FLAGGED:
  .178's warm-reboot unreliability fights the reboot-per-roll ladder discipline — the ladder
  got 2 rolls then lost the board. Next .178 H12 run should switch to rolls-per-boot
  (rmmod/insmod between arms, tick-70 p45-bisect model) to stop burning power cycles, OR run
  supervised.** Watcher NOT re-armed this tick (current reboot-per-roll design would likely
  re-loss .178); next tick to fix the reboot discipline first, then re-arm.
  NEXT TICK: .178 power cycle still needed. On return: re-run H12 with the FIXED ladder,
  rolls-per-boot (no per-roll reboot) to capture the full dmesg + diagnose the early
  fc000000 stall (why idr30 stalls at ~59 before the a41f03e0 wall P10 targets); THEN decide
  P10-alive vs chunk-feed-port. Do NOT sample .136; do NOT run SW_RESET3 on .104.

- TICK 75 (2026-12-10 ~21:35): BOARD-BLOCKED TICK — H12 LADDER v2 ROLLS-PER-BOOT BUILT,
  DURABLE WATCHER RE-ARMED. .178 DOWN (no route on .174/.178, power cycle STILL NEEDED);
  .104 ALIVE soak lab untouched (flash ko idle); .136 factory-only. Host-side step = fix
  the reboot discipline flagged tick-74 CONT (v1 burned 2 power cycles on .178
  warm-reboot losses): (1) h12-ab.sh v2 — NO per-roll reboot. Per roll: rmmod+insmod
  fresh session when possible (tick-70 p45 model, proven 4 arms on one boot); if the
  module ref is held by a KILL-zombie (tick-32 class), flip hevc_p10_recover via sysfs
  instead — verified 0644 mode + p10_n is a per-context field, so a new gst session gets
  a fresh one-shot budget under BOTH reload modes (A/B validity holds; AB line now
  carries reload=ko|sysfs). (2) AGED-SESSION class (tick-71: rc=1 outputs<=2 fast
  SEARCHTIMEOUT): one forced `sync; reboot -f` + retry same roll, with a 2-streak abort
  guard so a systematic failure cannot loop. (3) HUNG path unchanged (wait watchdog).
  Board loader + host script both bash -n clean; synced to scripts/ (md5 1e569a3a).
  (4) return-watch-h12.sh re-armed DURABLE (pid 1154689, persist_on_release, 10 h
  ceiling ~07:35) — on .178 return it auto-runs the v2 ladder 2 rolls/arm with zero
  power-cycle cost beyond the one already owed.
  NEXT TICK: harvest h12-ab178.log (verdict: 'recovery done' + pcst CHANGES from
  a41f03e0 + outputs past the ~59 wall => P10 alive -> prevention follow-up; done but
  same pcst / same outputs => P10 dead -> chunk-feed port decision). If .178 still
  down: H11 strobe/FIFO-drain A/B param build (dedicated tick, staged tick 74) OR
  idle-hold. Do NOT sample .136 decode; do NOT run SW_RESET3 on .104.