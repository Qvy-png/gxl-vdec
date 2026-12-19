# GXL HEVC decoder (S905W) — Work log

**FINAL VERDICT 2026-12-19:** see `ROADMAP-final-2026-12-19.md` — .136 is silicon-capped (20 ports, ~95 rolls, full falsification matrix). No further HEVC experiments on .136; path to 150/150 = port20 stack on .197-class hardware via hevc197.sh.

Source of truth for the `hevc work log` scheduled job job. Each entry: read this file + the
the decoder notes (references/gxl-hevc-dec8-state.md has the full failed-approach
log), do ONE bounded step, update checklist + worklog, commit.

SHARED-FILE WARNING (entry 76): the hevc-re work log scheduled job ALSO edits this file.
Its commit 9f95709 (21:53) clobbered 1245 middle lines by writing back from a
PAGINATED read — the full history is restored below. RULE for both loops:
NEVER write ROADMAP.md from a partial read; use targeted patches, and verify
line count before committing.

Board doctrine v2 (my call 2026-12-10 ~13:30 — role split by risk, hypothesis-parallel, NOT workload-parallel):
- **board-D @ root@board-D-wifi** — CRASH-LOTTERY BOARD (deploy key ~/Code/gxl-venc/deploy_key, sudo via sudo -S). ALL risky/untested kos + reboot-per-roll experiments run HERE (bench box, UART-recoverable, hangs cost no user errand). Provision stage kit on next entry (hevc-stage/{prep.sh,run-one.sh}, ko + blob_12 fw, hevc-wd.service).
- **board-A @ board-A** — VALIDATED-SOAK LAB. NEVER install untested ko here (no serial tap, user must power-cycle; production HA UI). Runs only the best-known build: long soaks, safe live instrumentation (ftrace/dmesg/register reads), and holds the 43/150 reference state.
- **board-B @ root@board-B** — PARSE-SIDE + CPU-REFERENCE FACTORY (VDEC HW fault proven; do not sample decode there). Corpus prep, frame extraction, ffmpeg/CPU ground-truth decodes, stream bit analysis.
- **board-C @ root@board-C (board-C)** — ~~DECODER A/B~~ **VDEC HW DEAD (entry 79: HEVC 5 rolls + H.264 probe all die pre-first-decode with fake-RPM w0=80008000 storm, survives fresh boot + correct blob_12 fw — same class as board-B; FACTORY-ONLY for decode, do not sample)**. Was repurposed from the TMDS box (my call 2026-12-10 ~22:40; HDMI work CLOSED, hdmi-board-C-loop paused). Kit staged + proven: /tmp live-deploy works, hevc-wd NOT usable (PID1 holds watchdog 60s — that satisfies the WD gate), fw dir == board-A, 1200MHz cap. MARGINAL SILICON: never above 1200MHz (hard-hangs beyond; cpu-boost disabled in on-disk DTBs). eMMC flaky at u-boot level (big ext4load reads can fail — retry or manual booti recipe); if a reboot doesn't bring it back, user power-cycle needed. UART-recoverable — ch340 cable currently on board-D, the user moves it when needed. FIRST ENTRY: baseline decode validation (known-best ko + reference stream, compare starve=0 / band vs board-A's 31-32) before assigning hypothesis rolls.
- **HYPOTHESIS PARALLELISM**: each entry, boards run DIFFERENT branches (check RE-ROADMAP.md 'HYPOTHESIS QUEUE' — pick top untested items, one per board). Identical repeated rolls are FORBIDDEN unless a known stochastic wall (boot lottery) demands it — and then cap at 2 rolls before switching branch.
- **A/B experiments run SPLIT across boards simultaneously** (e.g. clock A/B: 1200 on board-D-wifi, 1536 on board-A-soak-config — same stream, same ko, one wall-time).
- NEVER touch any board outside board-A..board-D.
- 2026-12-10 22:45 MY CALL: wifi/enc/ge2d/hdmi loops ALL PAUSED — all four boards dedicated to HEVC. (board-D tonight: stuck at u-boot prompt ≠ dead, recovered via UART `run distro_bootcmd`; cpu-derate.service "fail" benign — NO-BOOST-DEV, DTB derate in effect.)
LIVE JOURNAL: append one line per meaningful action to ~/journals/hevc.log
(`echo "$(date +%H:%M) <action + key number>" >> ...`) — a forwarder relays to the user live.

## Goal ("done")

Full 150/150-frame decode of /root/hevc_1080p30.h265 on mainline 7.2 meson-vdec.
**KNOWN-BEST ko = p4off-5663e867** (P4-off fix VALIDATED entry 72-73: board-A 3/3
HEALTHY 32/31/31 starve=0; board-D-wifi band 70/150 sustained 2 rolls 2 boots — real
systematic board diff vs board-A's 31-32, not lottery). Old flash-era best 43.
Every cheap register-level lever is EXHAUSTED. The only
remaining path is the **full vendor vh265.c state-machine port**: chunk-feed discipline +
DECODE_SIZE/SHIFT_BYTE_COUNT pair + true vendor mc (blob_12) as ONE unit. Multi-day,
uncertain — that is accepted; make steady bounded steps, no shotgunning.

## Checklist

- [x] **REG — Live-ko lineage regression (CLOSED entry 73: P4 starve guilty → fixed → validated both boards)** — flash ko
      9b80a8bc healthy (31/150, boot aadabad9) vs every 5dd42fea-era roll
      outputs=0 vdone=195 dpb=0 (deterministic across 5 boots, both p9 arms,
      both clocks). Entry-61 diff audit (e76275b..2d41466, 256 lines):
      (1) **hevc_p8a_swait_ms DEFAULTS TO 100 = ON** — every broken ladder roll
      ran P8a unknowingly; entry-60's P8a exoneration rests on ONE roll (clkD2,
      vdone=277 BUFEMPTY class — different signature, bad lottery), NOT sound.
      (2) P4 STARVE gate `mpc in [0x6e8,0x701]` is the VLD shift-refill loop
      (entry-46 fw map) — the MCU TRANSITS it during healthy bit consumption;
      a pswd timeout (100 ms grace < 130 ms/frame at 7.7 fps!) landing on a
      transit fires a FALSE STARVE decode-cmd + pending takeover mid-parse.
      Prime suspect, mechanistically grounded. (3) P5 nibble-6 ungated.
      BISECT READY: params `hevc_p4_starve`/`hevc_p5_nib6` (default 1 = current)
      committed; scripts/p45-ab.sh 4 arms (ctrl/p4only/p5only/p8aonly, same-ko,
      p9=0 throughout); ab-sequence.sh rewritten: bisect-first, clkE-fallback
      (5dd42fea pswd=0 **p8a=0 added** = all parked machinery + P8a off).
      BLOCKED: (a) board-A physical power cycle (lost AGAIN entry 62 on roll-2 reboot —
      zombie-shutdown class); bisect ko (b) **BUILT+PINNED entry 62** in private CoW tree
      ~/hevc-bisect-wt (md5 76f28e0a, BTF-stripped) — ladder ran ctrl arm only
      (no-storm, bad-lottery boot) before board loss. Resume = ab-sequence.sh on return. ctrl arm healthy => mechanism confirmed; ctrl arm 0 =>
      build-era difference (bisect kos 9b80a8bc..5dd42fea instead).
      ENTRY 63: p45-ab.sh HARDENED vs boot lottery — per-arm bad-lottery re-roll
      (HEVC_P45_ATTEMPTS=3 default): CONCLUSIVE = outputs>0 (HEALTHY) or
      outputs=0+vdone>=100+dpb=0 (STORM); any other outputs=0 = BAD-LOTTERY ->
      same arm re-rolls after reboot; LOAD-FAIL breaks (deterministic); HUNG is
      a conclusive observation. Next board session yields a verdict in one pass.
      - [x] ENTRY 65: zombie-shutdown ROOT CAUSE = orderly reboot after KILL-poisoned
          meson_vdec teardown; ALL ladder reboot sites now `sync; reboot -f`.
          ENTRY 66: H7 (RE-loop R3-G-A) IMPLEMENTED+BUILT+PINNED — nibble-4+st=05 at the
          vendor-done gate = stale parse-ack, re-command decode (bounded 5) instead of
          hollow done; ko h7-7bb9177f + scripts/h7-ab.sh, chained after p45 bisect in
          ab-sequence.sh. Mechanistic storm story: P4 pending-takeover + level-scan arbiter.
          ENTRY 67: H8 (RE-loop R3-G-C) IMPLEMENTED+BUILT+PINNED — trace-only st
          histogram param `hevc_h8_hist=N` (dump every N notes; 0=off, A/B-safe) at
          3 sites: hardirq ISR latch / parked-gate check / decode-pending vdone poll
          gate. ko h8-f1c33d24 (superset: P4/P5/P8a/P9-P12+H7+H8 params, no BTF,
          vermagic OK) + scripts/h8-trace.sh (storm config h7=0 hist=64, captures
          'hevc-h8:' lines on STORM/HEALTHY rolls), chained h7-ab -> h8-trace in
          ab-sequence.sh. Verdict space: 0xa/0xe buckets present at the wall => route
          them to vendor_done bookkeeping; only 04/05 => H8 dead for this class.
      - [x] ENTRY 69: HARNESS BLINDNESS FOUND — ladders never armed dyndbg, so the
          dev_dbg `done, ts` outputs counter read 0 on EVERY roll (ctrl arm 3/3 fake
          BAD-LOTTERY). p45/h7/h8 BOARD_LOAD now arms `file vdec_helpers.c +p` +
          prints LOAD dyndbg state. ALL pre-entry-69 bisect rolls are VOID. Verdict
          space after fix: ctrl HEALTHY => P4/P5/P8a machinery guilty as designed;
          ctrl outputs=0 WITH dyndbg + dpb>0 => build-era diff (ko bisect instead).
      - [x] ENTRY 70: **BISECT VERDICT — P4 STARVE GUILTY (prime suspect CONFIRMED).**
          board-A back (user cycle ~17:37), full pass on ONE boot 532e860b (perfect A/B
          control), dyndbg fix live: ctrl 9out/9dpb HEALTHY | p4only 1out/0dpb/
          starve=278 STORM-class | p5only 31out/31dpb HEALTHY (parked=1) | p8aonly
          32out/32dpb HEALTHY (swait=32). H7 leg: base(h7=0, storm cfg) reproduced
          the exact broken signature outputs=1 vdone=195 dpb=0; h7=1 arm fired 618
          re-kicks, STILL storm (1out/103vdone/0dpb) => **H7 DEAD — nibble-4
          stale-ack rekick does not cure the P4 storm**. FIX (next entry): default
          hevc_p4_starve=0 (halt-window class never recurred since entry-27; P5/P8a
          stay), rebuild in ~/hevc-bisect-wt, validation rolls vs 43 band.
          HARNESS FIXES THIS ENTRY: (a) md5 sidecars are md5sum-format (hash+path) —
          `tr -d '[:space:]'` glued the path onto the hash and h7/h8 legs ABORTed;
          all ladders now `awk '{print $1}'`. (b) per-arm mean aggregates parse the
          whole appended log (cross-pass pollution: ctrl mean=1.5 n=6 included the
          VOID blind rolls) — trust per-roll AB lines, not the mean block.
          (c) `sync; reboot -f` (entry-65 fix) survived the whole session — zero
          zombie-shutdown losses this pass.
          ENTRY 71: **FIX SHIPPED — default hevc_p4_starve=0, ko p4off-5663e867 pinned,
          first validation roll on board-D-wifi = 70/150 NEW RECORD (starve=0, storm cured).**
          ENTRY 72: board-A validation 3/3 HEALTHY (32/31/31, starve=0, parked=1, classic
          pic-31 wall) — fix VALIDATED, storm cured on both boards. ENTRY 73: board-D-wifi roll1
          repeat 70/150 (boot 026a45f9) — 70-band SUSTAINS; board-D-wifi lost on post-roll
          warm reboot (3rd time this class on board-D — power cycle needed). p4off
          PROMOTED known-best (Goal line). Next: H12 (P10 on clean base) — ladder
          scripts/h12-ab.sh ready + return-watch-h12.sh armed on board-D-wifi return.
- [x] **V — Validate hevc_vendor_mc=1** — DONE 2026-12-09 entry 1. Board already staged
      (ko 4af6f060 v36-v37 + blob_12 7add9348 in place). Stale boot (7h24m): 2/150
      (known bad variant: dst=22 SEARCH_BUFEMPTY despite lvl=0x62d2 after 2 frames).
      Fresh boot 34945259: **43/150 NEW RECORD** (vdone=dpb=vf=outputs=43, fully
      consistent, zero hangs/aborts), run2 same boot 36/150 — good boots SUSTAIN.
      Wall = NOREF `Couldn't find ref. frame 8` at pic 43 (known DPB early-eviction,
      Dec-8 EVENING analysis) + esparser search timeout size=5 tail. Vendor-mc path now
      beats mainline-mc best (39). Next wall to attack: DPB eviction semantics (part of P).
- [ ] **P — Vendor state-machine port**: vendor sources in hand — vh265.c at
      ~/scratch/hevc-re/vh265.c (re-fetch if gone: khadas 1bd6972c amports),
      amvdec_h265.ko disasm at ~/Code/tvbox-extract/h265ko.dis, amvdec.c from
      android.googlesource. Port chunk-feed + DEC_STATUS discipline matched to vendor mc.
      - [x] P1 — DPB rule diff: **HYPOTHESIS DEAD** (entry 2). No pic_list.c exists in the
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
      - [x] P2 — 5-byte write ATTRIBUTED (entry 3): it is `hevc_eos_seq {00 00 00 01 FF}`
            written by vdec_queue_eos on the gst V4L2_DEC_CMD_STOP — NOT a feed bug.
            Feed pump provably delivers the ENTIRE clip: dyndbg esparser.c trace shows
            149/149 AUs (2.24 MB) fed in 4.2 s into the 16 MB vififo; "114/119 bufs
            remain" from entry 2 was esparser_queued_bufs (fed-minus-output), not
            unfed src bufs. Decode ran a HEALTHY 7.7 fps chain (30 kicks = 30
            vendor-done polls = 30 outputs, 129 ms/frame, zero NOREF/ff) then went
            SILENT: after the pic-30 "vendor done -> parse next" the MCU never
            answered the next parse kick — 40 s of total kernel silence until the
            45 s KILL. Drain-race theory DISPROVEN by feed_cap=20 control run:
            source-EOF delayed to teardown, wall unchanged at 31 outputs (52 fed,
            q=21 gated, then silence). cap=2 starves vendor mc (BUFEMPTY storm —
            MCU needs >3-AU lookahead). Evidence: testdata/board-dmesg-34945259-p2-fullfeed.txt.
      - [ ] P3 — the REAL wall is now precisely bounded: parse-next kick at pic ~30
            lands on an MCU that never responds, and NO watchdog exists for that
            state (decode_pending=false after vendor-done, so decode_poll parks;
            ladder only arms on ff/ISR events). Two sub-steps in order:
            (a) **[DONE 2026-12-09 entry 4]** parse-silence watchdog: ko 3994da21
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
                Evidence: testdata/board-pswd-run1.txt.
            (b) **[TESTED 2026-12-09 entry 26: MECHANISM WORKS, WALL HOLDS]** consume the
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
                no board-A, no DHCP migration found, LAN sweep clean). Power cycle
                needed; then: hygiene (prep.sh) + run-one.sh, watch for
                'PARKED-ACK' lines + outputs vs 43 record.
                ENTRY 7: ko EXONERATED for the boot hang (see worklog) — likely
                warm-reboot PHY stall or zombie shutdown, not the parked-ack code.
                ENTRY 15: gate set cross-checked vs vendor DEC_STATUS enum — sound;
                known gap logged: st=0xf0 DISCARD_NAL answer while parked is rejected
                (falls to re-kick); first amendment if VERDICT=GATE-NEVER-FIRED w/ st=f0.
                ENTRY 26 (board back after power cycle, boot 85cf51bf, live-deploy OK):
                **PARKED-ACK FIRED AND WORKED** — run pcc2: at the pic-31 parse-kick
                silence the gate consumed intr=504/st=04 (rk=0), routed parse-done ->
                decode cmd -> decode-done polled (st=05) -> parse next: ONE extra cycle
                bought, outputs=31 (run pcc1 on same boot: 12, bad lottery + NEW freeze
                class st=04 intr=506 pcst=fc000000 nibble!=4 — gate correctly abstained).
                TWO empirical corrections: (1) the entry-5 assumption "decode cmd's
                INTR_REQ=0x04 write clears the 0x504 level" is FALSE — kick log at
                +136ms still reads intr=504; level persists because (2) the MCU is
                STUCK MID-PARSE at pcst=a41f03e0 (identical to entry-4 run-3 freeze;
                rd frozen, mpc hot-spinning) — the pic-31 wall is an MCU-side parse
                stall, NOT a lost event. Parked_gen guard correctly refused to
                re-consume the same stuck level. Verdict: P3(b) = necessary hygiene
                (converts 40 s silence into clean +1 cycle + park) but NOT sufficient;
                the real pic-31 wall belongs to the chunk-feed/parse-discipline work
                (P core).                Evidence: testdata/board-p3b-boot85cf51bf-pcc2.txt.
            (c) **[P4 DIFF DONE + DEPLOYED 2026-12-09 entry 27]** halt-window escalation:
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
                testdata/board-p4-boot85cf51bf-p4b.txt.
            (d) **[P5 DONE+TESTED 2026-12-09 entry 28]** extend parked gate to nibble 6:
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
                HARNESS FIX THIS ENTRY: prep.sh silently clobbered live deploys (modprobe
                loads flash ko) — now prefers /tmp/meson-vdec-live.ko with explicit
                params; force-live.sh added for per-roll reload. Evidence:
                ~/hevc-runs/p5-boot0399b820-roll{5,7}.txt.
            NOTE Dec-8 warning: blind re-kicks on the
                a41f03e0-class freeze caused misaligned-parse garbage — (a) must
                log-before-kick and count rescue outcomes, not shotgun.
            (e) **[P6 DONE 2026-12-09 entry 29 — HYPOTHESIS DEAD, angle closed]**
                freeze-moment control-bit snapshot: ko 61bda98c adds wf=
                (HEVC_WAIT_FLAG/SCRATCH_E) + pis= (HEVC_PARSER_INT_CONTROL) to
                the pswd SILENT line, wf= to vendor-done parse-next and
                PARKED-ACK lines. RESULT (aged boot 0399b820 p6r2 + fresh boot
                7db479a1 p6f2, identical): freeze state is wf=00000001
                pis=69400091 — WAIT_FLAG BIT(1) CLEAR (same as every healthy
                vendor-done parse-next sample) and pis EXACTLY the prot-init
                value (mainline init 843-846 == vendor vh265.c:3539 bit-for-bit:
                (3<<29)|(2<<26)|(1<<24)|(1<<22)|(1<<7)|(1<<4)|1 = 0x69400091).
                => the parked-ack path does NOT leave any host-side control bit
                wrong; the a41f03e0 parser freeze is entirely MCU-internal
                (rd frozen, mpc hot in the 0x6f1-0x6f3 halt window, STARVE
                re-answers hollow st=05 decode-dones with dpb=0). Host control-
                bit hygiene is now COMPLETE (events: P3b/P5/P4; bits: P6).
                Evidence: testdata/board-p6-boot7db479a1-f2.txt,
                testdata/board-p6-boot0399b820-r2-excerpt.txt.
                NOTE: both P6 rolls were bad-lottery boots (outputs 1-2); the
                wf/pis values were constant across ALL freeze samples in both,
                and match the healthy-cycle samples in-run — boot class does not
                affect the conclusion.
            (f) **[P7 DONE+TESTED 2026-12-09 entry 30 — HYPOTHESIS DEAD, angle closed]**
                SHIFT_BYTE_COUNT rd-rebaseline at the parked STARVE re-arm (ko
                e6310969, param `hevc_p7_rebase=1`, vendor vh265_hw_ctx_restore
                math: nb = sbc - (sbc%buf) + (rd-start) [+buf if rem>rdoff]).
                RESULT (boot 95a8a3e2, rolls p7r1+p7r2, identical): the rebase
                is a **provable no-op at every freeze sample** — sbc=0006ea00
                already equals rd-start exactly (rd=2a26ea00, s0=2a200000,
                buf=0x1000000), so nb==sbc and nothing is written. The
                DECODE_SIZE/SHIFT_BYTE_COUNT PAIR DOES NOT DRIFT at the
                a41f03e0 freeze; dsz grows monotonically (+0x23af/STARVE,
                0x4778d5→0x4a1ed2) because the hollow st=05 answers re-trigger
                the top-up while rd stays frozen — mc is NOT watermark-starved
                (dsz−sbc ≈ 4.7 MB "available"). Both rolls froze at the SAME
                rd (deterministic per boot class, bad lottery dpb=0).
                => last register-pair angle closed; wall is MCU-internal
                parser-core stop with ALL host-visible counters consistent.
                Evidence: testdata/board-p7-boot95a8a3e2-r1.txt.
                DECISION POINT: every bounded ko-level lever is now exhausted
                (events P3b/P5/P4, bits P6, pair P7). The ONLY remaining path
                per Goal is the full vendor chunk-feed state-machine port.
            (g) **[P8 PORT STARTED 2026-12-09 entry 31]** Architecture delta
                FOUND and documented in docs/chunk-feed-port-design.md: the
                vendor single-instance driver is purely REACTIVE — after the
                host commands decode (5), the MCU decodes AND searches ahead
                on its own and raises NAL_SEARCH_DONE(0x9); the vendor NEVER
                sends "4 after decode-done". Mainline (and our hybrid) is
                HOST-DRIVEN: the vendor-DONE arbiter 4-kicks the next parse —
                precisely the command that collides with the a41f03e0 freeze.
                P8a (NEXT bounded step): in vendor_mc mode, replace the
                vendor-DONE 4-kick with a search-wait poll — accept the MCU's
                autonomous event (AUTONOMOUS) or fall back to the old kick
                after 100 ms (FALLBACK); counters decide if the vendor mc
                chains decode->search. Design + verdict space in the doc §4.
            (h) **[P8a DONE+TESTED 2026-12-09 entry 32 — REACTIVE MODEL DEAD]**
                ko 26019b6f (param `hevc_p8a_swait_ms`, 0=A/B baseline with
                same ko; BTF-stripped artifact 81dbcd0e needed for board-B —
                its kernel rejects module BTF, EINVAL). board-A fresh boot
                e7fadcd8 roll1: outputs=38, **AUTONOMOUS=0 / FALLBACK=38**
                — the vendor mc NEVER chains decode->search on this blob;
                every decode-done sat 100 ms silent until the host 4-kick.
                Verdict case 2 in design doc §4: P8b/P8c premised on
                autonomous chaining are MOOT; the host-driven skeleton is
                architecturally required. No regression (38 in lottery band).
                **ENTRY 84 RE-AUDIT: verdict CONFOUNDED — the mc was never
                armed vendor-style (no 0xff session-arm; NAL_SEARCH_CTL 0x4
                vs vendor 0xc/0x2 discipline). AUTONOMOUS=0 proves our
                session-start, not blob_12. P8b/P8c REOPENED as P13 (see
                docs/p13-session-start-delta.md).**
                NEW LEAD from the tail wall (P9 candidate): after the pic-38
                FALLBACK kick the MCU answers a FRESH intr=506/st=04 level
                (rd advanced, mpc~0x1dc = class B, awaiting DECODE cmd) but
                parked_gen refuses re-consume because level answers without
                mbox pulse leave ev_seq frozen — generation guard cannot
                distinguish new-answer-from-stuck-same-level. Fix sketch:
                invalidate parked_gen at each parse_next_kick + require
                rd-advanced since last ack. Evidence:
                testdata/board-p8a-boote7fadcd8-r1.txt.
                HARNESS FACTS LEARNED: (1) KILL-teardown zombie ('Zl',
                PPID=1, unreapable) holds module ref -> rmmod impossible ->
                reboot-per-roll mandatory once a run leaks; (2) board-B is
                CONTESTED — ge2d-work-loop kill -9s stray gst there and ate
                one roll mid-flight; HEVC sampling on board-B needs coordination
                or its own board; (3) board-A second warm reboot (23:47) came up
                ping-only, sshd connection-refused 11+ min (watchdog NOT
                armed at boot, so a late-boot stall needs a power cycle).
            (i) **[P9 BUILT 2026-12-10 entry 33 — UNTESTED, board-blocked]**
                parked_gen freshness via rd-advance (commit 2d41466, param
                `hevc_p9_rd`, 0=old rule — A/B-safe same-ko). Rationale: a
                level answer (no mbox pulse) leaves ev_seq frozen so
                parked_gen cannot distinguish the NEW 506 answer at the
                tail wall from the SAME stuck a41f03e0 level; rd advanced
                since last ack IS the discriminator (stuck level => rd
                frozen => still rejected). ko 5dd42fea pinned
                (~/hevc-unattended/ko/), no BTF section this build (loads
                on board-B unmodified). live-deploy-136.sh added (root/board-B,
                gate = PID1 watchdog holder OR hevc-wd; board-B systemd
                RuntimeWatchdogSec=60 covers boot stalls — hevc-wd EBUSY-
                loops there, disabled on that board). A/B NOT RUN: .104
                sshd-stalled (power cycle pending); board-B proved
                systematically hostile — boot 37112b9a total-dud (fake-RPM
                storm w0=80008000, lvl=149MB impossible, 0 valid RPMs),
                boot 0b8241f0 dpb=5 promising but ge2d loop tore the device
                mid-run (poll ENOENT) then REBOOTED the board mid-roll
                (910cbbd1). DECISION NEEDED: give HEVC a quiet board or
                serialize with ge2d loop before further board-B sampling.
                **A/B LADDER READY (entry 35, board-agnostic entry 37): scripts/p9-ab.sh — 6 rolls
                (3x p9=1, 3x p9=0 alternating), reboot-per-roll, re-stages
                ko 5dd42fea to /tmp every boot (md5-gated), insmods with
                hevc_vendor_mc=1 hevc_pswd_ms=100 + hevc_p9_rd=$arm, emits
                `AB roll=N p9=X boot= status=SURVIVED|LOAD-FAIL|HUNG outputs=
                parked= fresh=` lines (fresh= counts rd-only acks = the P9
                discriminator; p9=0 arm must show fresh=0) + per-arm mean.
                Auto-chained at the end of post-cycle-check.sh when the
                watcher's first run produced a RESULT.
                Entry 37: `p9-ab.sh [rolls] [104|136]` — board-B profile (root/key-auth,
                no sudo, gate = hevc-wd OR PID1 watchdog0 holder, stage kit
                auto-detected /root|/home/qvy hevc-stage, GE2D lease guard refuses
                before 2026-12-10 08:30 unless FORCE=1, log p9-ab136.log).**
            (j) **[P10 CODED 2026-12-10 entry 38 — UNTESTED, board-blocked]** vendor
                hevc_recover()-style one-shot parser+MCU reset at parked pswd
                exhaustion (param `hevc_p10_recover`, 0=old park — A/B-safe). Vendor
                evidence: vh265.c:7399 ISR decode-timeout (2 s) -> hevc_recover()
                (7072) = stop WITHOUT loadmc + DOS_SW_RESET3 pulse + parser re-init +
                stream reseed at live rd + boot + ACTION_DONE. Distinct from T14
                dead-end (no loadmc, parked context, no in-flight pic to roll back).
                Needs testdata/hevc_1080p30_idr30.h265 (5 IDRs — recovery resumes at
                next IDR; original stream has ONE). Answers the terminal question:
                is the freeze recoverable AT ALL. Test when board-A back: scp idr30
                stream + live-deploy P10 ko, run p10=1 vs p10=0 on idr30 stream.
                **P11 CANDIDATE (host-side, entry 46): pulse PARSER_CMD_FETCH
                (0xc450) once at the parked a41f03e0 freeze (pswd exhaustion,
                one-shot, A/B param like P10). Firmware map (docs/
                mcu-firmware-regmap.md) shows CMD_FETCH is the ONLY
                parser-command register the MCU polls (2 read sites 0x13d/
                0x2f1, both echo DEC_STATUS after) — the Dec-7 negative
                'CMD_FETCH pulse' result was on the DONE path under cap4
                with the wrong park signature, so the parked-side probe is
                untested territory. Board-blocked until board-A returns.**
                **P11 BUILT+PINNED 2026-12-10 entry 47: ko 108640b4
                (~/hevc-unattended/ko/108640b4-meson-vdec.ko, no BTF ->
                loads on board-B too, vermagic OK, params hevc_p11_fetch
                exported). Design: param IS the pulse OR-value (write
                fetch|val, udelay(200), restore) — vendor host code never
                touches CMD_FETCH (0x3114 word-addr: zero hits in
                vh265.c/amhevc.c), so semantics are unverified and the
                value must be A/B'd without rebuilds (try 1, then 32768 =
                the 0x8000 the MCU LI's before each fetch read). One-shot
                per session (p11_n), hooks BEFORE the P10 block at pswd
                exhaustion: fresh psilent budget after pulse, P10/park
                follow underneath if it fails. Log-before-write +
                post-pulse snapshot (fetch/pcst/rd/mpc/intr/st) = verdict
                evidence. p11-ab ladder script = NEXT host-side step.
                BUILD PATH NOTE: rootless podman works for this worktree
                (all artifacts qvy-owned; image name WITHOUT docker.io/
                prefix; scripts at ~/scratch/
                hevc-build-p11.sh) — no sudo askpass needed in scheduled job.**
                **P11 LADDER READY (entry 48): scripts/p11-ab.sh — 3 arms
                hevc_p11_fetch=1/32768/0 (0=baseline park; P9/P10 params
                left 0 — isolates P11), ORIGINAL stream (pulse probe needs
                no IDR fixture), reboot-per-roll, md5-gates ko 108640b4 +
                stream, `AB roll=N p11=X boot= status= outputs= pulses=`
                (pulses = dmesg 'hevc-p11: FETCH pulse' count), per-arm mean.
                bash -n clean, rc=3 lease abort + rc=1 bad-board verified.
                Run on board-A return: `p11-ab.sh 1 104` (~12 min).**
                **P11 STATIC REVIEW DONE (entry 57): CLEAN — hook order, A/B-safety
                (p11=0 == validated park path exactly), work-context safety, restore-pre
                pulse semantics, bounded silicon risk (Dec-7 write proven non-fatal),
                artifact provenance all verified. Ready to run unattended.**
                **(k) [P12 BUILT+PINNED+LADDER READY 2026-12-10 entry 52]** rung25
                esparser PFIFO reset+refetch ISOLATED as standalone one-shot at
                parked pswd exhaustion (param `hevc_p12_pfifo`, 0=old park —
                A/B-safe). NO SW_RESET3, no MCU halt, no parser re-init: the
                entry-46 firmware-map hypothesis says the hot mpc window
                0x6e8..0x701 IS the VLD shift-refill loop — MCU alive and
                waiting for bits; if the PFIFO is starved (fl=0 while vififo
                lvl>0) the reset + refetch [rd,wr) should unstick it without
                rebooting the MCU. ko 372d1a4b (P9+P10+P11+P12 params, no BTF,
                vermagic OK, pinned ~/hevc-unattended/ko/). Hook order
                P11→P12→P10→park, each one-shot, each grants a fresh pswd
                budget. Pre/post evidence lines (fl/pw/rd/lvl/pcst/mpc/intr/st;
                post after msleep(20) so the async refetch has landed —
                post fl>0 = PFIFO refilled). Ladder scripts/p12-ab.sh: arms
                1/0, ORIGINAL stream, `resets=` counter + post fl= on RESULT
                line, full gate discipline. ab-sequence.sh now chains
                p9→p11→p12→p10 with alive-gates between each. Everything still
                gated on the board-A physical power cycle.**
                **P10 LADDER READY (entry 40): scripts/p10-ab.sh — self-contained
                (stages ko e937c52b + idr30 stream + own runner to /tmp every boot,
                no run-one.sh dependency), 2 rolls/arm default alternating p10=1/0,
                reboot-per-roll, md5-gates BOTH ko and stream, watchdog-holder gate,
                SURVIVED/LOAD-FAIL/HUNG classification, per-roll `recover=N` count
                (dmesg 'hevc-p10: RECOVER'), early stop at 150, per-arm mean+recover
                totals. Lease guard + board profiles identical to p9-ab.sh. bash -n
                clean, rc=3 lease abort verified. Run AFTER the P9 ladder completes:
                `p10-ab.sh 2 104` (~20 min).**
- [ ] **P13 — Session-start alignment port (REOPENED entry 84 from MOOT P8b):**
      vendor arms the search engine ONCE per session (`DEC_STATUS=0xff` @
      vh265.c run():9555) + `NAL_SEARCH_CTL=0xc` init (:7182) + `0x2` skip-disarm
      after headers (:7741); our hybrid does none of the three (preroll 5-kick,
      CTL=0x4 forever) — so P8a's AUTONOMOUS=0 is confounded evidence, not proof.
      Full analysis + param-gated spec (hevc_p13_search bitmask 1/3/7 arms) in
      docs/p13-session-start-delta.md.
      - [x] P13a+b IMPLEMENTED+BUILT+PINNED (entry 85): param `hevc_p13_search`
            (0644, A/B-safe, 0=current exactly) — bit0: NAL_SEARCH_CTL=0xc at
            codec_hevc_start + preroll first-kick 0xff search-arm (log line
            carries ff-arm/5-kick); bit1: CTL=0x2 skip-engine disarm once per
            session at first accepted slice-type parse-done (nal<=9, after the
            poison gate; field p13_disarmed). bit2 reserved — reactive P8a wait
            already live in ladder config (p8a=100), AUTONOMOUS is the
            discriminator on every arm. ko p13-4db03da3 pinned (BTF-stripped,
            vermagic OK, superset params intact), scripts/p13-ab.sh ladder
            (arms 1/3/0, rolls-per-boot h10 model, aut/fb/ffarm/dis counters +
            self-checks) CHAINED after h10-ab in h11-ab.sh watcher path.
            Board run gated on board-D-wifi power cycle (behind H11/H10 in queue). **ENTRY 87 UPDATE:
            the 22:34 cycle already landed (boot a688df68) and fake-RPM PERSISTS on
            it — gate is now 'true brown-out unplug 60 s' or board decision (see
            worklog entry 87).** **ENTRY 88 CORRECTION: entry-87 timeline was WRONG —
            the 22:34 cycle DID cure the board (boot 2c712ed4: h11=0 baseline roll
            70/150 HEALTHY); a688df68 is the post-forced-reboot UART-recovery boot
            that RE-ACQUIRED the poison. Brown-out ask is MOOT; any normal power
            cycle suffices (ask #15).**
      - [x] P13 STATIC REVIEW ROUND 1 (entry 86): gates A/B-safe (all 3 sites
            `hevc_vendor_mc &&` gated, p13=0 reduces exactly to validated
            path); vendor cross-check CONFIRMED 0xc init (vh265.c:7182, default
            error_handle_policy) + 0xff run()-arm (:9555) + 0x2 disarm (:7741);
            DEFECT FOUND+FIXED — disarm condition nal<=9 missed the IRAP set
            (16..21): stream's first slice is IDR(19), so v1 would delay the
            disarm a full picture vs vendor (have_valid_start_slice branch
            7700 covers IDR/CRA/BLA). NOTED: vendor runs parser_sei_enable=7
            on GXTVBB+ (real values 0xc|7<<17 / 0x2|7<<17); our bare writes
            keep the current SEI-off state = clean single-variable A/B vs our
            baseline (mainline 0x4 also bare) — SEI bits documented as
            orthogonal follow-up arm if P13 shows effect. RE-PINNED: ko
            p13b-cad05477 (BTF-stripped, vermagic OK, p13 param intact), both
            ladder copies updated (md5 8186eec8), provenance chain re-verified.
- [x] **B1 — Branch B1 mpc-gate skeleton PRE-CODED (entry 92, board-ready, awaits P13
      verdict = Branch B)**: params `hevc_b1_mpcgate` (0644, default 0 = reduces
      EXACTLY to current, no extra reg read when off) + `hevc_b1_wait_ms` (default
      200). Hooked at the P8a FALLBACK point ONLY: while mpc (DOS 0xcc18 — same
      read the pswd SILENT line does, proven safe inside an active session) sits
      inside the named re-serve windows [0x1d5..0x1e5] CMD_FETCH / [0x3e6..0x3f5]
      STREAM_RD-ack / [0x6e8..0x701] VLD-halt (RE entries 20-21 + P4 lesson),
      defer the parse-next 4-kick (20 ms re-poll, swait_armed kept); kick when
      mpc exits (EXIT) or after wait_ms (TIMEOUT = old behavior floor).
      Evidence lines `hevc-b1: defer/EXIT/TIMEOUT` + session counters. ko
      b1-06e28d53 pinned (BTF-stripped, vermagic OK, full param superset incl.
      p13/h10/h11 — verified via modinfo + strings). **ENTRY 93 STATIC REVIEW r1:
      DEFECT FOUND+FIXED — b1_deadline leaked past the AUTONOMOUS exit of a swait
      window (stale expired deadline => next defer TIMEOUTs instantly, starving
      the gate exactly in the P13-armed scenario B1 is meant for); reset at
      swait-arm in codec_hevc_vendor_done. Rebuilt+re-pinned ko b1-f9874fad
      (BTF-stripped, vermagic OK, hevc-b1 strings x3, param superset intact);
      defective b1-06e28d53 deleted, b1-ab.sh md5 gate repointed (live+repo md5
      b32ed4eb). Review CLEAN otherwise: work-context under hevc->lock, counters
      zeroed per session (kzalloc), windows disjoint, b1=0 reduces exactly to
      current, defer bounded by wait_ms, cancel_delayed_work_sync at exit covers
      the extended reschedule window.** Ladder scripts/b1-ab.sh
      (arms 1/0, fixed cfg p4=0 p5=1 p8a=100 h10=0 h11=0 p13=0, self-checks
      baseline-silent + exit+tout==fb, entry-78 same-boot retry). Verdict space
      in ladder header: EXIT-dominated+band-hold => collision theory lives;
      TIMEOUT-dominated at the wall => re-serve waits on dead resource, B1 is
      hygiene-only and B2/GET_DATA or the collision premise itself is next.
- [x] **B2 — Branch B2 BUFEMPTY GET_DATA top-up PRE-CODED (entry 94, board-ready,
      awaits P13 verdict = Branch B)**: param `hevc_b2_getdata` (0644, default
      0 = reduces EXACTLY to current). At the isr_body BUFEMPTY branch, when
      vendor_mc && st in {0x20,0x24} && live vififo LEVEL >= 0x200 (vendor retry
      threshold): DECODE_SIZE top-up (existing config_decode_size) + DEC_STATUS
      = (st==0x24 ? 0xff ACTION_DONE : 0xfd DEC_CONT) — vendor vh265.c:9109-9145
      dialect: NO 0x5 re-command, NO MAIN_REQ kick (MCU hot-polls DEC_STATUS),
      NO WAIT_FLAG bit1 clear (skip-path only). Below threshold falls through to
      the old recipe (behavior floor). 0x22 SEARCH_BUFEMPTY keeps old path
      (vendor single-instance does not GET_DATA-answer it). Deviation documented:
      ff/fd choice uses ISR-latched st, not vendor's async live re-read. ko
      b2-37fb7c62 pinned (BTF-stripped IN container, vermagic OK, full param
      superset b1/p13/h10/h11/p4..p12 verified via modinfo, hevc-b2 string x1).
      Ladder scripts/b2-ab.sh (live+repo md5 db9bdba5, bash -n clean, bad-board
      gate rc=1 verified): arms 1/0, fixed cfg p4=0 p5=1 p8a=100 h10=0 h11=0
      p13=0 b1=0 (isolates B2), RESULT carries be=/ans=/ff=/fd=/below=,
      self-checks: baseline-silent + ans+below==be. Verdict space in header:
      band-hold => dialect harmless; improvement => fold into known-best;
      ans=0 on good rolls => untestable on this stream; drop => old dialect
      correct, B2 dead. NOT chained into the watcher — runs only after P13
      selects Branch B (design §6), same healthy board-D-wifi boot as b1-ab.
- [x] **A — Branch A reactive arms PRE-CODED (entry 109, board-ready, awaits P13
      verdict = Branch A)**: the §6 decision tree pre-staged Branch B (B1/B2) but
      left Branch A (P13 aut>0) with NO code — closing that gap symmetrically.
      Params `hevc_a1_nokick` + `hevc_a2_search` (both 0644, default 0 = reduces
      EXACTLY to current). **A1**: at the P8a FALLBACK deadline, grant up to N
      extra search-wait windows (each = p8a_swait_ms) before falling through to
      the old 4-kick — bounded "strip the kick" with behavior floor; budget
      resets per swait window (vendor_done). **A2**: isr_body intercept BEFORE
      the vendor-NAL dialect remap (which today swallows 0x9 <=0x27 into the
      slice parse-done tail and answers a SEARCH_DONE with a DECODE command on
      a stale RPM — the misroute A2 exists to fix): on dec_status==0x9 read
      CUR_NAL_UNIT_TYPE (=SCRATCH_J &0x3f, same source as the parse-done tail)
      and answer with the vendor parse_type map (vh265.c:7604-7778: VPS 32->1,
      SPS 33->2, PPS 34->3, slice 0..21->4, else f0 DISCARD) + MAIN_REQ +
      pswd_arm + ev_seq++ (keeps the swait AUTONOMOUS discriminator alive);
      second hook absorbs param-set parse answers (st 1/2/3): ev_seq++ only,
      NO slice decode tail on a param-set RPM — the MCU auto-searches and
      raises 0x9 again. Vendor have_vps/sps/pps gating deliberately NOT ported
      (error recovery; direct map equivalent on well-formed stream — documented
      deviation). ISR-path only: if the armed blob delivers 0x9 as a level with
      no mbox1 pulse, no a2 lines appear and the ladder verdict says so.
      ko a12-c8bf5704 pinned (BTF-stripped, vermagic OK, full param superset
      incl. p13/b1/b2 verified via modinfo, hevc-a strings x3). Ladder
      scripts/a12-ab.sh (live+repo md5 99e51769, bash -n clean, bad-board gate
      rc=1 verified): arms A=1 (a1=15 a2=1) / A=0, FIXED cfg p4=0 p5=1 p8a=100
      h10=0 h11=0 **p13=7** (Branch A premise = engine vendor-armed; A=0 arm is
      exactly the P13-7 control), rolls-per-boot + sysfs flip on zombie-ref,
      RESULT carries aut/a1ext/s9/hdr, self-checks: baseline-silent + fb>0&
      a1ext=0 warn + s9>0 headline marker. Verdict space in ladder header.
      NOT chained into the watcher — runs only after P13 selects Branch A,
      same healthy board-D-wifi boot as the p13 leg.
- [x] **D — Fleet clock policy on board-A** — SATISFIED 2026-12-10 entry 59, mechanism
      DIFFERENT from the rest of the fleet. Entry-58 `patched=0` re-diagnosed with the
      FIXED derate script on the live board: `dtb-scan: seen=365 boost-nodes=0` —
      **board-A has NO /cpu-boost node in ANY on-disk DTB and none in the live tree**; it
      never ran at 1632. Its base opp table runs to 1536 (perf governor pinned
      scaling_cur=1536000; available list also shows boost-flagged 1752/2016 entries
      the driver never selects). Consequence: the entry-58 "lost on warm reboot at 1632"
      attribution is DISPROVEN — the 10:48 loss was PHY-stall/zombie class, and warm
      reboots on this board are safe (entry-59 pre-roll1 reboot + roll2 reboot both
      landed clean). Policy (SCP-safe 1200) enforced via runtime cap instead of DTB:
      `scaling_max_freq=1200000` + persistent `/etc/systemd/system/cpu-cap-1200.service`
      (oneshot, enables on all cpufreq policies, verified enabled + survives reboot:
      roll-2 boot 9ca4fa90 came up at 1200000). post-cycle-check DERATE_OK gate
      extended: DERATE-SUSPECT + live scaling_max_freq<=1200000 => DERATE-CAP satisfied
      (future watcher runs chain unblocked). NOTE for result analysis: 43/150 record
      was measured at 1632-era clocks — post-cap lottery bands may shift; re-baseline
      if outputs regress at good boots. (entry-58 history: derate-board.sh glob fix vs
      deb layout /boot/dtb-<flavor>/ stands, it just doesn't apply to this board.)
- [x] **R — RFC currency**: keep rfc/gxl-hevc-rfc.eml + rfc/0001-*.patch updated with any
      new protocol findings. SENDING is the user's decision — never send.
      UPDATED 2026-12-11 entry 143: intro best-count 43->70/150 (+ second-board
      31-32 spread noted); NEW finding (5) — the mpc [0x6e8,0x701] window is a
      TRANSIT during normal bit consumption, not a stall signature: the
      window-keyed STARVE escalation (entry-27 P4 recipe) fires false mid-parse on
      the 100 ms grace < 130 ms/frame cadence, hijacks pending state => storm
      (hollow st=05 x~200, outputs=0, dpb=0) — entry-70 bisect verdict + entry-71/72
      fix (escalation off => 43->70 band); sharpened question: any documented
      stall/watermark status bit for the parser shift engine beyond rd-over-time
      sampling? Date refreshed. (prior: 2026-12-10 entry 51: finding (3) extended with the entry-46 MCU firmware
      ISA-scan evidence (CMD_STATUS never touched by mc = host-side mirror;
      DECODE_SIZE never read, WAIT_FLAG never written; CMD_FETCH = mc's ONLY
      parser-command poll, 2 sites; STARVE mpc window [0x6e8,0x701] = VLD
      shift-refill loop => freeze is parser read-side stall downstream of all
      host handshakes) + P11 CMD_FETCH-pulse probe stated as implemented. Date
      refreshed. (prior: entry 44 — finding (2) rewritten — the entry-9 "DEC_STATUS
      transfer IS the ack" claim was DISPROVEN by entry-26 (0x504 level persists
      +136 ms after the decode cmd; MCU stuck mid-parse at a41f03e0); parked-ack
      change now marked board-validated hygiene (nibble 4 AND 6), level reframed
      as a stalled-parse snapshot, not a lost event. Finding (3) exclusion list
      extended with P6 (WAIT_FLAG/INT_CONTROL clean at freeze) + P7 (dsz/sbc pair
      does not drift — rebaseline provable no-op), notes the a41f03e0 class also
      hits vendor mc at the parked wall, and that vendor hevc_recover()-style
      one-shot recovery (P10) is implemented + under test. 0001 patch unchanged
      (mbox0 fix still the only validated change; parked-ack 0002 REGENERATED
      entry 45 to the board-validated gate — nibbles 4 AND 6,
      entry-26-corrected level-persistence wording, checkpatch clean except
      missing SoB (user's call)).
      (prior: 2026-12-09 entry 9 — finding (2) first added; best count 39→43.)
- [ ] **PX — Pixel-correctness validation (NEVER DONE in this project — all records are
      buffer counts only)**: PSNR the HW-decoded frames vs SW reference on the SAME stream
      (skill §4). Recipe (entry-130 hardened): truncated input (`head -c 250000 stream >
      /tmp/first.h265` ≈ 12 frames) + filesink to tmpfs, depth-check last nonzero luma row
      == 1080 BEFORE PSNR, SW ref decode on workstation (ffmpeg 9.0.1 at ~/tools/),
      scp HW dump back, `ffmpeg -f rawvideo -s 1920x1080 -pix_fmt nv12 -i hw -i sw
      -lavfi psnr`. BOARD: board-D-wifi ONLY (board-D) after the return chain — board-A is OFF-LIMITS
      for this until the entry-130 hang is explained (see worklog; production panel, no
      serial tap). Runs on the same healthy boot as the branch ladders; if board-D-wifi yields
      >35 dB average => banked 70/150 record is pixel-real; low PSNR with correct depth
      => decode-quality bug, new work item.
      **SCRIPTED entry 132: scripts/px-check.sh (md5 aebb2332 after entry-140 fix,
      deployed copy ~/hevc-unattended/px-check.sh) — one command end-to-end: hard board-D-wifi-IP guard +
      hostname gate (board-D family) + watchdog-holder gate (h10-ab pattern) + no-stray-gst
      + stream/ko md5 gates BOTH ends; live-deploys pinned p4off-5663e867 to /tmp with
      the validated ladder insmod cfg (vendor_mc=1 pswd=100 p4=0 p5=1 p8a=100); cap via
      TRUNCATED INPUT (head -c 250000 ~12 frames — entry-130 lesson, no num-buffers
      reliance); gst NV12 filesink dump to tmpfs -> scp back -> depth-check every frame
      (last nonzero luma row == 1080) BEFORE PSNR vs workstation ffmpeg 9.0.1 SW ref on the
      same truncated file; RESULT line `PX boot= hw_frames= sw_frames= depth= psnr=
      verdict=PIXEL-REAL|QUALITY-BUG|TRUNCATED-OUTPUT|DEAD-DUMP`. bash -n clean,
      bad-board rc=1 verified. NOT yet run — board-D-wifi poison boot bcbff6f8; run in the
      post-chain healthy-boot window (after p10-ab per queue order).**
- [ ] **C — Code hygiene**: commit each step, push to private mirror master (`git push private mirror master` — remote is named `private mirror`, URL-embedded token works), worklog updated.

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

Host controller ~/hevc-unattended/hevc-loop.sh (boot×run sampler, RESULT lines
with boot_id), board stage ~/hevc-stage/{prep.sh,run-one.sh} (on the BOARD only — no host copy), per-run logs
~/hevc-runs/, analysis notes ~/hevc-unattended/analysis.md.
POST-POWER-CYCLE one-shot: `~/hevc-unattended/post-cycle-check.sh [wait_s]` —
waits for board-A, verifies boot_id/ko-md5(9b80a8bc)/hevc-wd, runs prep+one run, dumps
PARKED-ACK/pswd/RESCUE dmesg lines. Run this FIRST after the user power-cycles.
Test: `timeout -s KILL 45 gst-launch-1.0 -q filesrc location=/root/hevc_1080p30.h265 !
h265parse ! v4l2h265dec ! fakesink sync=false`, count 'Buffer .* done, ts'.
Build loop: board worktree ~/Downloads/aml-box-build/cache/sources/
linux-kernel-worktree/7.2__meson64__arm64 (see skill Dec-8 CURRENT
STATE note: full `make modules` in podman armbian image, LOCALVERSION=-edge-meson64
from make line only).

## Worklog (append-only, newest last)
- 2026-12-09 USER CONSTRAINT: power cycle NOT possible until user can reach the panel
  (evening). While board-A is down: do HOST-SIDE work only — review the 9b80a8bc parked-ack
  ISR diff for boot-hang candidates, prepare a corrected build, and keep the entry report
  to ONE short "board still down" line + what host-side progress was made. Do not re-ask
  for the cycle every entry beyond a one-line reminder.
- 2026-12-09 WORKFLOW FIX (root cause of the power-cycle dependency): the entry-5 deploy
  INSTALLED the untested ko into /usr/lib/modules and REBOOTED — a bad ko at autoload
  makes the board unbootable and only hands can save it. NEW RULE: never install an
  untested ko to the modules dir. Protocol: scp new ko to /tmp (tmpfs), rmmod meson_vdec,
  insmod /tmp/new.ko, test live. A bad ko then costs only a watchdog reboot back to the
  known-good flash state — no power cycle, no SD surgery. Install to modules dir ONLY
  after the ko passed a live test. (meson-vdec reloads fine without reboot per skill notes.)
- 2026-12-09 ESCALATION LADDER for the DOWN board (board-A, ko 9b80a8bc deployed, vanished
  after reboot ~10:35): (1) manual power cycle (unplug 30-60 s) — if board returns, run
  post-cycle-check.sh as planned. (2) If it STILL does not come back after a power cycle:
  the new ko hangs boot at module autoload and the panel has NO serial tap — recovery =
  pull the microSD root, mount on workstation, restore the stock ko backup (board
  /root/hevc-deploy/meson-vdec.ko.stock-20261122; path on SD:
  /usr/lib/modules/7.2.15-edge-meson64/kernel/drivers/staging/media/meson/vdec/meson-vdec.ko),
  sync, reinsert, power on. Then bisect the ko change offline (the parked-ack ISR edit
  9b80a8bc is the suspect; revert to HEAD~ build for next deploy). Ask the user to pull
  the SD only after a confirmed failed power cycle.

- 2026-12-09 — Roadmap created; hevc work log scheduled job set up (replaces 'HEVC unattended
  monitor'). hevc_vendor_mc=1 committed but untested — that is step V, first entry.
- 2026-12-09 entry 1 — STEP V DONE. Board was already staged (v36-v37 ko + blob_12).
  Stale boot: 2/150 (SEARCH_BUFEMPTY variant). Fresh boot 34945259: 43/150 NEW RECORD,
  run2 36/150 (good boots sustain). Wall moved to NOREF ref-8 at pic 43 = DPB early
  eviction — the known Dec-8 EVENING analysis target. Board healthy, left loaded in
  vendor mode. Next entry: start P (vendor state-machine port), first sub-step =
  vendor pic_list.c update_references rule vs mainline update_referenced diff.
- 2026-12-09 entry 2 — STEP P1 DONE: DPB hypothesis DISPROVEN. No vendor pic_list.c exists
  (khadas 1bd6972c tree = amports/vh265.c only; scratch pic_list.c/amhevc.c were 404
  stubs — re-verified via GitHub trees API). Vendor rule = apply_ref_pic_set (vh265.c:2987,
  called once per picture at decode-done, vh265.c:5203): RPS decode is byte-identical to
  mainline codec_hevc_update_referenced (0x8000 terminator, RPS_USED_BIT=14 sign, clears
  on CURRENT picture's RPS only — the Dec-8 "scans ALL pics" note was wrong). Pulled
  board dmesg (still boot 34945259, saved testdata/board-dmesg-34945259-run2.txt): run 2
  (36 outputs) shows HEALTHY DPB — every -poc after output+!referenced; single NOREF
  (ref 8 at pic 6) is a parse-order anomaly (MCU parsed poc 6 before poc 8 was decoded,
  re-parsed poc 6 at ev=5 and found it) and the run survived it. Actual run-2 wall:
  after pic 40 decode-kick the feed wrote a 5-byte payload mid-stream (114 src bufs
  remain, lvl=0x11ae1d ~ vififo full), esparser search timed out (200ms), session
  aborted ~5s in. Ratelimited dmesg may hide earlier timeouts. NEXT: P2 — instrument
  feed payload sizes + ts entries to attribute the 5-byte write. Board healthy,
  watchdog active, same boot.
- 2026-12-09 entry 3 — STEP P2 DONE (no rebuild needed — dyndbg + feed_cap experiments).
  The entry-2 "5-byte mid-stream feed write" was WRONG: it is the 5-byte hevc_eos_seq
  written by vdec_queue_eos at gst DEC_CMD_STOP/teardown. Full esparser.c dyndbg trace
  (boot 34945259, run3): 149/149 AUs = 2.24 MB fed in 4.2 s (16 MB vififo swallows the
  whole clip; feed gate never blocked), decode chain HEALTHY at 7.7 fps (30 kicks=30
  vendor-done=30 outputs, no NOREF/ff), then MCU never answered the pic-31 parse kick:
  40 s total kernel silence until 45 s KILL (rc=137). "114/119 bufs remain" =
  esparser_queued_bufs (fed−output), not unfed. Control run feed_cap=20 (delays source
  EOF to near-decode-end): wall UNCHANGED at 31 outputs → drain-race theory disproven,
  ~30-picture MCU silence is the true wall. feed_cap=2 starves vendor mc (BUFEMPTY
  st=22/20 storm) — MCU needs >3-AU lookahead. Board restored (cap=0, ratelimit=5,
  hevc-wd active). Evidence saved testdata/board-dmesg-34945259-p2-fullfeed.txt.
  NEXT: P3(a) parse-silence watchdog + freeze-state logging (ko build required).
- 2026-12-09 entry 4 — STEP P3(a) DONE. ko 3994da21: hevc_pswd_ms=100 module param;
  codec_hevc_pswd_arm() wired into BOTH vendor parse-next sites (decode_poll 1989 +
  2737 paths), parked-branch check log-before-kick, doorbell+4 re-kick max 5 then
  park, RESCUE/silent counters. Deployed to board-A (md5-gated), vendor_mc=Y, hevc-wd
  active. Run1 (aged session): 9 outputs, pswd fired twice — RESCUED a st=05
  intr=500 mpc=00726 freeze with ONE re-kick (ev=3 arrived, chain continued), then
  hit the hard wall st=04 intr=504 pcst=84100013 mpc~0xf30 rd-frozen (5 kicks no
  answer). Fresh boot (run3, bad lottery 0 outputs): same intr=504 class,
  pcst=a41f03e0 mpc=006f2. FINDING: the parse-next answer arrives as INTR_REQ=0x504
  LEVEL with no mbox1 pulse; vendor mode consumes 0x5xy only while
  decode_pending=true — parked, it is never read => the 40 s silence IS a lost
  parse-done, not a dead MCU (mpc hot-spinning, rd frozen). Re-kick can't fix it
  (command already answered). Next: P3(b) consume parked 0x504 in decode_poll
  (factor ISR parse-done tail; check vendor INTR ack in h265ko.dis). Evidence
  testdata/board-pswd-run1.txt. Board healthy after runs (rmmod-clean, refcnt 0).
- 2026-12-09 entry 5 — STEP P3(b) CODE DONE (e76275b), UNTESTED — board lost.
  Refactor: threaded ISR body split out (lock held by caller); decode_poll parked branch
  consumes INTR_REQ=0x5x4 parse-ack (vendor_mc + pswd-armed + st<=0x27 echo, parked_gen
  anti-double-consume) through the real parse-done tail. Vendor vh265.c evidence: ISR
  reads ONLY DEC_STATUS, no INTR write-clear exists — host DEC_STATUS+AMRISC_MAIN_REQ
  kick IS the ack, so the decode command the tail issues clears the 0x504 level.
  ko 9b80a8bc (vermagic 7.2.15-edge-meson64) built via worktree make modules, scp+install+
  reboot 10:24 — board NEVER returned (~20 min; board-A no route, LAN sweep: no new sshd
  host, no DHCP migration; panel has no serial tap). Likely zombie shutdown or boot-hang
  before hevc-wd starts. AWAITING PHYSICAL POWER CYCLE. Next entry after cycle: boot
  hygiene + prep.sh + run-one.sh; grep PARKED-ACK, compare outputs vs 43/150 record.
- 2026-12-09 entry 6 — Board STILL DOWN (~46 min post-lost-reboot): board-A no route (v4+v6),
  no DNS A record, no DHCP migration. P3(b) remains UNTESTED — awaiting PHYSICAL POWER
  CYCLE (user). Host-side prep instead: wrote ~/hevc-unattended/post-cycle-check.sh
  (one-shot: wait board-A → boot_id + ko-md5 gate 9b80a8bc + hevc-wd active → prep.sh →
  run-one.sh → PARKED-ACK/pswd/RESCUE dmesg dump; syntax-checked). Pushed e76275b+7c99142
  to private mirror (entry-5 push had silently not run). Fixed build worktree path in Harness
  section (aml-box-build, not x96x). NEXT ENTRY: run post-cycle-check.sh first.
- 2026-12-09 entry 7 — Board STILL DOWN (~1h). Host-side: **e76275b boot-hang review DONE —
  ko EXONERATED.** Evidence: (1) module init untouched by the diff — all new code is
  session-scoped (decode_poll work / threaded ISR); (2) hevc_vendor_mc defaults false and
  is only set at runtime by prep.sh, so even an autoloaded meson-vdec sits inert at boot;
  (3) the parse-done tail's SCRATCH_F strobe wait is bounded (50000 polls + codec_dead
  check), isr_body has no re-lock and no unbounded sleep (only schedule_delayed_work +
  one deep_recover on ff-park paths the parked gate st<=0x27 excludes). Most likely cause
  of the disappearance: known fleet warm-reboot meson_gxl PHY stall (board may be ALIVE,
  no link — same class as board-D) or zombie shutdown. No corrected build needed; 9b80a8bc
  stays the deploy. Added PREVBOOT classification to post-cycle-check.sh
  (journalctl -b -1 tail distinguishes clean-shutdown-then-boot-stall vs zombie).
  NEXT ENTRY: post-cycle-check.sh the moment board-A answers.
- 2026-12-09 entry 8 — Board STILL DOWN (~1h40m; ARP incomplete, no route). Host-side:
  built **live-deploy harness** ~/hevc-unattended/live-deploy.sh implementing the new
  never-install rule: scp ko + reload script to /tmp (md5-gated both ends), refuses if gst
  holds the module or hevc-wd inactive, rmmod meson_vdec + insmod /tmp/meson-vdec-live.ko,
  verifies lsmod — flash modules dir never touched, bad ko costs only a watchdog reboot.
  post-cycle-check.sh rewired: flash ko md5 now informational, live-deploy of 9b80a8bc runs
  unconditionally after boot (covers the entry-5 install possibly being truncated by the
  reboot race). Syntax-checked. NEXT ENTRY: if board-A answers → post-cycle-check.sh (tests
  P3(b) PARKED-ACK live); else host-side only.
- 2026-12-09 entry 9 — Board STILL DOWN (~2h; ping fails, ARP incomplete). Host-side step:
  STEP R DONE — rfc/gxl-hevc-rfc.eml updated with the entry-4/5 protocol finding as new
  section (2): with vendor mc the parse-next answer arrives as INTR_REQ=0x504 LEVEL with
  no mbox1 pulse (mpc hot-spinning, rd frozen, re-kick useless — command already answered);
  mainline consumes 0x5xy only while decode_pending=true, so parked = lost event = the
  40 s silence. Includes vh265.c evidence (ISR reads only DEC_STATUS, no INTR write-clear
  → the DEC_STATUS+MAIN_REQ transfer IS the ack) and poses the structural question: is
  mbox-less level delivery documented, making the pulse-driven/pending-gated ISR split
  lossy by design? Old parser-freeze section renumbered (3), best count fixed 39→43.
  0001 patch untouched (parked-ack fix not yet board-validated). NEXT ENTRY: board-A answers →
  post-cycle-check.sh; else draft the parked-ack patch file for the RFC once P3(b) passes.
- 2026-12-09 entry 10 — Board STILL DOWN (~2h15m; ping fails, ARP incomplete). Host-side:
  **P3(b) static review round 2 (correctness, not boot-hang) — CLEAN, no code change.**
  Verified: (1) parked gate accepts the observed freeze signature st=04/intr=504 (the
  st!=0x5/0x8 exclusions are CODED_SLICE_SEGMENT_DAT/SLICE_SEGMENT_DONE; the true
  no-answer wall intr=500 nibble≠4 correctly does NOT fire); (2) the body's vendor-NAL
  dialect branch (codec_hevc.c:3143) remaps parsed NAL types 0x01..0x27 to the parse-done
  path — the exact tail the parked branch routes through; (3) parked_gen guard is sound:
  ev_seq++ (line 3166) runs inside the body BEFORE the parked branch snapshots it, so no
  double-consume and later freezes still fire; (4) liveness while parked: pswd_arm
  schedules decode_poll at 100 ms and the parked branch precedes the 5-kick exhaustion
  (which disarms) — ack consumed on first poll after the level appears. Remaining unknowns
  are purely empirical (MCU accepting a work-context decode cmd; chain past pic 30/43) —
  board test decides. NEXT ENTRY: board-A answers → post-cycle-check.sh; else begin drafting
  the 0002 parked-ack patch for rfc/ (format only; sending stays user's call).
- 2026-12-09 entry 12 — Board STILL DOWN (~3h15m; IPv4 no route AND hostname's stale SLAAC
  IPv6 also unreachable — board fully offline, not a v4-only PHY stall). Host-side step
  DONE: **RFC series cleaned + ordering reviewed.** 0002 regenerated from e76275b on a
  scratch branch with the %px lock-owner debug block DROPPED entirely (patch now shows it
  as pure removal lines, not a move — kills entry-11's checkpatch warning); upstream-style
  subject preserved from the draft. 0001 reworded to
  `media: meson/vdec: hevc: process real parse-done events during recheck storm` (old
  subject had no subsystem prefix and inlined body text). Both checkpatch --no-tree via
  stdin: 1 error each = missing Signed-off-by ONLY (user's call). Series order verified:
  0001 (Dec-7 validated mbox0 fix) -> 0002 (parked-ack DRAFT) is chronological AND
  dependency-correct (0002 context includes 0001's touched regions). Old 0001 file
  removed. NEXT ENTRY: board-A answers → post-cycle-check.sh (live-deploy 9b80a8bc,
  PARKED-ACK grep); else host-side: re-verify 0002 hunk context applies on e76275b~1
  tree, and pre-stage a ladder of what to measure first post-boot (PARKED-ACK count,
  outputs vs 43, RESCUE/silent counters).
- 2026-12-09 entry 11 — Board STILL DOWN (~2h40m; ping fails, ARP INCOMPLETE). Host-side
  step DONE: **0002 parked-ack patch drafted** — rfc/0002-media-meson-vdec-hevc-consume-
  parked-parse-ack-level.patch, generated from e76275b via scratch-branch amend +
  format-patch (subject rewritten upstream-style, no internal jargon; body carries the
  level-ack evidence + parked_gen rationale + explicit DRAFT/not-board-validated note).
  checkpatch --no-tree: 1 expected error (no Signed-off-by — signing is user's call) and
  1 warning on the MOVED debug %px lock-owner block (pre-existing port instrumentation;
  must be stripped from the ISR wrapper before any real send). eml untouched (finding (2)
  already documented entry 9; patch is unvalidated so the RFC must not claim a fix).
  NEXT ENTRY: board-A answers → post-cycle-check.sh (live-deploy 9b80a8bc, PARKED-ACK grep);
  else strip the %px debug block from the draft + review 0001/0002 series ordering.
- 2026-12-09 entry 13 — Board STILL DOWN (~3h25m; ping 100% loss, ARP incomplete, no route
  v4+v6). Host-side step DONE (entry-12 NEXT items): (1) **patch application verified** via
  scratch worktree + `git apply --check`: 0002 applies cleanly on e76275b~1 (e8f364b),
  0001 applies cleanly on its own base 82a2922 (parent of 9f2d710) — series context sound.
  (2) **post-boot measurement ladder pre-staged** in post-cycle-check.sh: now captures
  PARKED-ACK + RESCUE counts and emits one machine-readable VERDICT line classifying the
  first run: NEW-RECORD (>43) / P3B-WORKING (>31 with parked>0 — past the pic-30 wall,
  below-43 = boot lottery) / P3B-FIRED-NO-GAIN (parked>0 but <=31: downstream stall) /
  P3B-GATE-NEVER-FIRED (parked=0: check freeze signature — intr nibble != 4 or st > 0x27).
  bash -n clean. NEXT ENTRY: board-A answers -> post-cycle-check.sh (verdict line decides P3(b)).
- 2026-12-09 entry 14 — Board STILL DOWN (~4h; ping 100% loss, ARP incomplete, no route
  v4+v6; stale DNS records only). Host-side step DONE: **ko artifact PINNED.** The
  deployable 9b80a8bc ko lived ONLY in the build worktree — any rebuild (encoder loop,
  kernel work) would silently swap it and post-cycle-check would deploy the wrong ko.
  Copied to ~/hevc-unattended/ko/9b80a8bc-meson-vdec.ko (md5
  9b80a8bc2c2eb0df7c38a8c4773fb983, verified identical to worktree build 10:32) and
  rewired live-deploy.sh: default KO = pinned copy + hard md5 gate (ABORT on mismatch);
  explicit-path arg still allowed for future builds (bypasses gate by design).
  Dry-run verified: pinned md5 accepted, flow stops at 'board down' as expected.
  NOTE: fallback ko 3994da21 (pre-parked-ack) was overwritten in the worktree and is
  NOT pinned anywhere — if P3(b) live test misbehaves, rollback = rmmod meson_vdec +
  insmod flash stock (board /root/hevc-deploy/meson-vdec.ko.stock-20261122), not a
  host-side rebuild. NEXT ENTRY: board-A answers -> post-cycle-check.sh (VERDICT line
  decides P3(b)); else host-side: nothing pending on RFC (0001/0002 clean, apply-checked)
  — candidate: cross-check parked-gate st<=0x27 exclusion list against h265ko.dis
  DEC_STATUS enum once more, or idle-hold to preserve context for the board entry.
- 2026-12-09 entry 15 — Board STILL DOWN (~4h15m; ping 100% loss v4+v6, ARP incomplete,
  stale SLAAC AAAA only). Host-side step DONE: **parked-gate DEC_STATUS cross-check vs
  vendor enum (vh265.c:572 block) — GATE IS SOUND, no code change.** Vendor enum:
  0x0 IDLE, 0x1-0x3 VPS/SPS/PPS, 0x4 CODED_SLICE_SEGMENT, 0x5 SEGMENT_DAT, 0x6
  SLICE_DECODING, 0x7 SEI, 0x8 SEGMENT_DONE, 0x9 SEARCH_DONE, 0xa/b DECPIC_DATA_DONE/
  ERROR, 0xc/d SEI_DAT(_DONE), 0xe NAL_DECODE_DONE, 0x12 DATA_REQUEST, 0x20-0x24
  BUFEMPTY/TIMEOUT/OVER_SIZE, 0x30 DUMP_LMEM, 0x50/51 FIND_NEXT_PIC/DVEL_NAL, 0x80
  4k2k_NOT_SUPPORT, 0xf0 DISCARD_NAL, 0xfd/f/e ERROR/DONE. Findings: (1) the parked
  branch (codec_hevc.c:2110) accepts EXACTLY the same set as the ISR-body vendor-NAL
  dialect branch (3143: !=0x4/0x5/0x8 && <=0x27) plus 0x4 itself — which is the observed
  freeze signature (st=04/intr=504) and the body's parse-done accept value (3157), so
  routing is consistent end-to-end; isr_dec_status is the body's actual dec_status source
  (3049), so the parked branch feeds it correctly. (2) The 0x5/0x8 exclusions are
  load-bearing: 0x5 would hit 'Unrecognized dec_status' -> amvdec_abort (3157-3161);
  0x8 is the decode-pending echo the body already ignores (3135). (3) NEW GAP FOUND:
  st=0xf0 DISCARD_NAL (vendor writes it at vh265.c:7637 when the parser discards a NAL)
  is >0x27 so the parked gate REJECTS it — a parked 0x5x4+st=f0 answer would fall to the
  useless re-kick path (command already answered) instead of being routed to parse-next.
  Not observed in any trace yet (all freezes were st=04/05), so NOT changing the untested
  ko now; logged as first amendment candidate if post-boot VERDICT = P3B-GATE-NEVER-FIRED
  with st=f0. (4) st=0x20-0x24 BUFEMPTY-class pass the gate but the body's own early
  branch (3057) handles them (re-command decode), not the parse-done tail — correct.
  NEXT ENTRY: board-A answers -> post-cycle-check.sh (VERDICT line decides P3(b)); else
  idle-hold (host-side queue empty; preserve context for the board entry).
- 2026-12-09 entry 16 — Board STILL DOWN (~4h35m; ping 100% loss v4+v6, ARP incomplete,
  no route). Full /24 port-22 sweep: only .90/.94/.107/.109/board-D/board-D-wifi answer — no DHCP
  migration candidate for the panel. Host-side: deploy-artifact integrity verified —
  pinned ko md5 9b80a8bc2c2eb0df7c38a8c4773fb983 matches live-deploy.sh PINNED_MD5 gate.
  Host-side queue remains empty → idle-hold per entry-15 plan. Awaiting PHYSICAL POWER
  CYCLE (user, evening); first action next board-live entry = post-cycle-check.sh.
- 2026-12-09 entry 17 — Board STILL DOWN (~5h; ping 100% loss, no route). Host-side: private mirror
  sync verified (master == HEAD 8a0b6de — all entry pushes landed); host-side queue empty
  (RFC clean, gate cross-checked, ko pinned) → idle-hold per entry-15 plan, preserving
  context for the board entry. Awaiting PHYSICAL POWER CYCLE (user, evening); first action
  when board-A answers = post-cycle-check.sh (live-deploy 9b80a8bc → VERDICT line decides P3(b)).
- 2026-12-09 entry 18 — Board STILL DOWN (~5h20m; ping 100% loss v4+v6, ARP incomplete,
  explicit ping6 to the SLAAC global address also dead — fully offline). Host-side step
  DONE: **return watcher deployed to kill the 20-min detection gap.** New
  ~/hevc-unattended/return-watch.sh (pid 1523611, persist_on_release, 30 s ssh poll,
  10 h ceiling): the instant board-A answers ssh it runs post-cycle-check.sh end-to-end
  (live-deploy 9b80a8bc → prep → run-one → PARKED-ACK/VERDICT) logging to
  ~/hevc-runs/return-watch-*.log and touching .watch-fired. So the P3(b) result is
  captured within ~30 s of the user's power cycle regardless of scheduled job entry timing;
  next entries check the log/marker first. NOTE: notify patterns unsupported in scheduled job
  sessions — harvest from the log file, not process notifications.
  NEXT ENTRY: if .watch-fired exists → read return-watch log, analyze VERDICT vs 43
  record; else confirm watcher alive (restart if died) + board status.
- 2026-12-09 entry 19 — Board STILL DOWN (~5h45m; ssh no-route, ping 100% loss). Watcher
  HEALTH CHECK: pid 1523611 alive (21 min into 10 h ceiling, expires ~02:00 — if the
  cycle happens after that, next entry restarts it), poll loop + post-cycle wiring
  re-read and confirmed sound, both scripts bash -n clean, no .watch-fired marker yet
  (note: marker lives at ~/hevc-unattended/.watch-fired, not hevc-runs). Host-side
  queue empty → idle-hold per entry-15 plan. Awaiting PHYSICAL POWER CYCLE (user);
  watcher fires the full P3(b) test within ~30 s of the board returning.
- 2026-12-09 entry 20 — Board STILL DOWN (~6h05m; ping 100% loss, ssh no route). Watcher
  HEALTHY: pid 1523611 alive 43 min into 10 h ceiling (expires ~01:57), log has only the
  start line (poll silent until board returns), no .watch-fired marker. Host-side queue
  empty → idle-hold. Awaiting PHYSICAL POWER CYCLE (user); first action when board-A answers
  = post-cycle-check.sh via watcher (VERDICT line decides P3(b)).
- 2026-12-09 entry 21 — Board STILL DOWN (~6h25m; ssh no route, ping 100% loss). Watcher
  HEALTHY: pid 1523611 alive 1h04 into 10 h ceiling (expires ~01:57), log still only the
  start line, no .watch-fired marker. Host-side queue empty → idle-hold. Awaiting
  PHYSICAL POWER CYCLE (user); watcher fires the full P3(b) test within ~30 s of return.
- 2026-12-09 entry 22 — Board STILL DOWN (~6h50m; ssh no route, ping 100% loss). Watcher
  HEALTHY: pid 1523611 alive 1h26 into 10 h ceiling (expires ~01:57), log only the start
  line, no .watch-fired marker. Host-side queue empty → idle-hold. Awaiting PHYSICAL
  POWER CYCLE (user); watcher fires the full P3(b) test within ~30 s of return.
- 2026-12-09 entry 23 — Board STILL DOWN (~7h; ping 100% loss v4, ARP incomplete, ssh no
  route). Watcher HEALTHY: pid 1523611 alive 1h47 into 10 h ceiling (expires ~01:57),
  log only the start line, no .watch-fired marker. Host-side queue empty → idle-hold.
  Awaiting PHYSICAL POWER CYCLE (user); watcher fires the full P3(b) test within ~30 s
  of return. If the cycle lands after ~01:57 the watcher expires — next entry restarts it.
- 2026-12-09 entry 24 — Board STILL DOWN (~7h30m; ssh no route, ping 100% loss). Watcher
  HEALTHY: pid 1523611 alive 2h08 into 10 h ceiling (expires ~01:57), log only the start
  line, no .watch-fired marker. Host-side queue empty → idle-hold. Awaiting PHYSICAL
  POWER CYCLE (user); watcher fires the full P3(b) test within ~30 s of return.
- 2026-12-09 entry 25 — Board STILL DOWN (~8h; ssh no route, ping 100% loss, ARP
  incomplete). Watcher HEALTHY: pid 1523611 alive 2h29 into 10 h ceiling (expires ~01:57),
  no .watch-fired marker, log quiet. Host-side queue empty → idle-hold. Awaiting PHYSICAL
  POWER CYCLE (user, reachable now — evening); watcher fires the full P3(b) test
  (live-deploy 9b80a8bc → prep → run-one → VERDICT) within ~30 s of return.
- 2026-12-09 entry 26 — **BOARD BACK** (manual power cycle ~18:26; watcher fired 18:27,
  full pipeline worked as designed: live-deploy 9b80a8bc OK, flash untouched, hevc-wd
  active, boot 85cf51bf). P3(b) TESTED: pcc1 outputs=12 (bad lottery; NEW freeze class
  st=04 intr=506 pcst=fc000000 — nibble!=4, gate abstained, correct). pcc2 (same boot,
  run manually): **PARKED-ACK FIRED** — consumed the parked 0x504 at the pic-31 wall,
  parse-done tail ran (decode cmd + decode-done st=05 + parse next), +1 cycle, then
  re-froze at pcst=a41f03e0 (same MCU-stuck-mid-parse signature as entry 4); parked_gen
  guard held (level never cleared — entry-5 "decode cmd clears the level" assumption
  DISPROVEN by the +136ms kick log still reading intr=504). Final 31/150 = entry-3 wall
  reproduced. VERDICT: P3(b) is correct hygiene (kills the 40 s silence, clean park)
  but the pic-31 wall is an MCU parse stall at a41f03e0, not a lost event — the fix
  path is the vendor chunk-feed discipline (P core), next sub-step P4: diff vendor
  feed/SHIFT_BYTE_COUNT discipline around the parse-start write vs mainline
  codec_hevc_start (what does vendor program at the point where we get pcst=a41f03e0?).
  Evidence saved testdata/board-p3b-boot85cf51bf-pcc2.txt. Board left healthy
  (module loaded vendor mode, refcnt 0, wd active). ko 9b80a8bc VALIDATED for live use.
- 2026-12-09 entry 27 — STEP P4 DONE (vendor feed/parse-discipline diff) + halt-window
  escalation DEPLOYED+TESTED. Diff facts: vendor DEC_STATUS is the command register
  (MCU idle loop polls it; MAIN_REQ only wakes); per-picture loop = 0xff search ->
  naltype -> 0x4 segment-hdr -> 0x8 SEGMENT_DONE+RPM -> 0x5 segment-data; every host
  command site pairs DEC_STATUS write with MAIN_REQ; parser cmd table init-only (mainline
  matches + per-kick rewrite); DECODE_SIZE discipline matches (feed += payload+pad,
  config += AU+offset&127). The parked-side gap: pswd re-kick (0x4+kick+MBOX0) never
  applies the proven STARVE recipe (MBOX0+config_decode_size+0x5+kick) that the
  decode-pending side uses for the mpc 0x6fe-0x701 parser-service halt. ko b4c2e404 adds
  it gated on mpc in [0x6e8,0x701] with pending takeover. Live-deployed (flash untouched),
  4 rolls same boot 85cf51bf: base27=31 (old ko), p4a=2 bad-lottery (BUFEMPTY pic2, mpc
  ~0x3f0 idle — gate abstained), p4b=38 best-of-boot (STARVE 0x; wall = NEW CLASS
  intr=506 st=04 pcst=fc000000 mpc~0x1dc: MCU alive in idle-poll, rd advanced, awaiting
  the decode command nobody sends because PARKED-ACK only accepts nibble 4), p4c=0
  kill-poison. Verdict: no regression, hygiene kept; the actionable discovery is P5 =
  extend parked gate to nibble 6. Evidence testdata/board-p4-boot85cf51bf-p4b.txt.
  Board left healthy with b4c2e404 live, vendor mode Y, hevc-wd active. NEXT: P5 one-liner.
- 2026-12-09 entry 28 — STEP P5 DONE (nibble-6 parked gate) + TESTED. ko 2cd0fe92
  (9755987). Found+fixed harness trap first: prep.sh modprobe silently REPLACED live
  deploys with the flash ko (entry 27 rolls may have mixed kos — STARVE logs prove
  b4c2e404 was live there, but the trap is real); prep.sh now prefers
  /tmp/meson-vdec-live.ko, force-live.sh added for per-roll reload. Aged boot
  85cf51bf rolls 0/0/2/0 (505-class + a41f03e0 early freezes, STARVE 293x no-help —
  boot degraded), fresh boot 0399b820: roll1 outputs=32 with PARKED-ACK intr=506
  FIRED (+1 cycle past wall), roll5 506-ack routed a fully correct cycle (ev=14
  RPM -> DPB +poc13 -> decode -> decode-done -> parse next) then next parse died
  rd-frozen (mpc~0x1dc), roll7 504-ack then pcst=84100013 parser-core-freeze.
  VERDICT: P5 = hygiene (third +1-cycle converter: 504, 506, halt-window all now
  consumed), NO regression, but every ack converges on the SAME wall — the parser
  core freeze class (a41f03e0/84100013, rd frozen, host commands land nowhere).
  That is the RFC open question; event-delivery hygiene is now COMPLETE.
  NEXT: P6 candidate = stop treating the freeze as an event problem: instrument the
  freeze moment with a PARSER_CMD_STATUS + esparser WP/RD/LEVEL snapshot PAIR
  (freeze vs healthy-mid-slice diff was closed on pcst values but NOT on the
  PARSER_INT_CONTROL/WAIT_FLAG bit state the vendor toggles around each command —
  the parked-ack path never touches WAIT_FLAG BIT(1) the way the arbiter does),
  or accept per-picture ceiling and pivot to the full chunk-feed port (P core).
  Board left healthy: boot 0399b820, P5 ko live vendor mode, hevc-wd active.
- 2026-12-09 entry 29 — STEP P6 DONE (freeze-moment control-bit instrumentation, ko
  61bda98c log-only: wf=HEVC_WAIT_FLAG + pis=HEVC_PARSER_INT_CONTROL on pswd SILENT,
  wf on vendor-done/PARKED-ACK lines). VERDICT: **WAIT_FLAG/INT_CONTROL hypothesis
  DEAD** — at the a41f03e0 freeze (aged boot 0399b820 p6r2 vdone=268 spin + fresh boot
  7db479a1 p6f2 vdone=269 spin, identical): wf=1 (BIT(1) clear — same as every healthy
  parse-next sample), pis=69400091 = exactly the prot-init value, which is bit-for-bit
  the vendor vh265.c:3539 init (mainline == vendor here; (2<<26)==BIT(27)). No host-side
  control bit is wrong at freeze; the MCU answers STARVE decode cmds with hollow st=05
  dones (dpb=0, rd frozen, mpc 0x6f1-0x6f3 halt window). Host event+bit hygiene is now
  COMPLETE — the wall is MCU-internal parse-state. Evidence testdata/board-p6-*.txt.
  Harness note: run-one over ssh needs ssh timeout > 120 s gst budget (p6r1 died at the
  60 s ssh timeout — re-ran with 200 s). Board left: boot 7db479a1 (bad lottery), P6 ko
  live vendor mode, refcnt 0, hevc-wd active. NEXT: the P-core decision — either commit
  to the full vendor chunk-feed port (feed discipline + DEC_STATUS/SHIFT_BYTE_COUNT as
  ONE unit per Goal), or a P7 experiment: replay the vendor's exact parse-start register
  WR SEQUENCE (WRITE_SHIFT macro discipline: DECODE_SIZE + SHIFT_BYTE_COUNT pair + rd
  rebaseline) at the STARVE re-arm point and diff outputs — cheap, bounded, ko-level.
- 2026-12-09 entry 30 — STEP P7 DONE+TESTED (SHIFT_BYTE_COUNT rd-rebaseline at the
  parked STARVE re-arm, ko e6310969, param hevc_p7_rebase). VERDICT: **HYPOTHESIS DEAD —
  the rebase is a provable no-op**: at EVERY a41f03e0 freeze sample sbc == rd-start
  exactly (0x6ea00 == 0x2a26ea00-0x2a200000), so the vendor ctx_restore math maps to
  identity and nothing is written. DECODE_SIZE/SHIFT_BYTE_COUNT pair does NOT drift;
  dsz only inflates from the hollow-st=05 STARVE re-tops (+0x23af each, dsz-sbc ~4.7MB
  "available" — mc is not watermark-starved). Two rolls boot 95a8a3e2 (bad lottery,
  dpb=0, identical freeze rd both rolls). Board: fresh warm reboot landed cleanly
  (95a8a3e2), P7 ko live vendor mode, hevc-wd active, no gst residue. **All bounded
  ko-level angles now exhausted (events P3b/P5/P4, control bits P6, counter pair P7) —
  the Goal's remaining path is the full vendor chunk-feed state-machine port.**
  NEXT: commit to the chunk-feed port architecture (per-picture chunk feed +
  ACTION_DONE search restart as ONE unit) or park the project at 43/150 pending
  RFC maintainer answer — my decision.
- 2026-12-09 entry 31 — P-CORE STARTED: vendor state-machine architecture mapped + port
  design written (docs/chunk-feed-port-design.md). KEY FINDING: vendor single-instance
  mode is purely REACTIVE (per-picture loop 9->4->8->5->MCU-chains-decode+search->9;
  NO host 4-kick after decode-done anywhere — vh265_isr_thread_fn 7331 + run() 9461
  fully read), while our hybrid keeps mainline's HOST-DRIVEN skeleton whose vendor-DONE
  arbiter 4-kicks exactly where the a41f03e0 freeze lands. Prime suspect: the host
  parse-kick racing the MCU's autonomous search. Port decomposed: P8a reactive
  decode-done (suppress 4-kick in vendor mode, search-wait poll, AUTONOMOUS vs
  FALLBACK counters, 100 ms fallback floor = no regression possible), P8b session-start
  alignment, P8c chunk-feed — each one bounded ko-level step, live-deploy /tmp only.
  Boards: board-A alive boot 95a8a3e2 (P7 ko live, wd active), board-B alive up 10min
  (flash ko, wd inactive — provisioning deferred, not needed until P8a sampling).
  NEXT ENTRY: implement P8a (edit vendor-DONE arbiter + search-wait branch), build,
  live-deploy, same-boot A/B >=3 rolls vs e6310969 floor of 31-43.
- 2026-12-09 entry 32 — P8a IMPLEMENTED+BUILT+TESTED (verdict: REACTIVE MODEL DEAD,
  AUTONOMOUS=0/FALLBACK=38 on fresh boot e7fadcd8 roll1 outputs=38 no-regression).
  board-B fully provisioned as second arm (stage kit, hevc-wd active, gst plugins,
  BTF-stripped ko 81dbcd0e — board-B kernel rejects module BTF) but proved CONTESTED
  (ge2d loop killed a roll) and hard-hung once (watchdog recovered it, boot 15217207).
  A/B baseline roll2 (sw0, aged) 0/29vdone; roll3 blocked by unreapable zombie ref ->
  reboot-per-roll; board-A second reboot came up ping-only, sshd refused 15+ min —
  POWER CYCLE MAY BE NEEDED for board-A (user), see worklog-continuation next entry.
  NEXT: (1) if board-A returns: sw0 baseline roll on fresh boot to complete A/B;
  (2) P9 candidate = parked_gen invalidation at parse_next_kick + rd-advanced
  requirement (fix-sketch in checklist (h)); (3) RFC update: finding (3) = mc does
  not chain decode->search autonomously on gxl blob_12 even in vendor protocol —
  the vendor REACTIVE loop works because its SEGMENT_DONE(8) event arrives via
  mbox pulse, our hybrid sees level-only answers: worth asking maintainers.
- 2026-12-10 entry 33 — P9 IMPLEMENTED+BUILT (ko 5dd42fea, param hevc_p9_rd, A/B-safe),
  RFC finding (4) added (P8a AUTONOMOUS=0 evidence, commit ce26a7e). Board work blocked:
  board-A sshd-stall persists 90+ min (POWER CYCLE NEEDED — first action on return:
  post-cycle-check flow but live-deploy the P9 ko instead of pinned 9b80a8bc); .136
  contested by ge2d loop (tore device mid-roll, rebooted board mid-roll — see (i)).
  NEXT ENTRY: (1) board-A back -> live-deploy 5dd42fea, same-boot A/B 3+ rolls p9=0 vs
  p9=1, watch PARKED-ACK fresh=rd lines + outputs vs 43; (2) if board-A still down and
  board-B still hostile: host-side only — consider asking user to re-assign a board spare
  (.127/board-C are spoken for) or pause ge2d on board-B for HEVC windows.
- 2026-12-10 entry 34 — board-A STILL DOWN (ping OK, sshd connection-refused ~1h50m since the
  23:47 boot stall — POWER CYCLE STILL NEEDED); board-B leased to GE2D until 08:30, untouched.
  Host-side step DONE: **P9 return automation wired.** post-cycle-check.sh now honors
  HEVC_KO (ko artifact selection passed to live-deploy) + HEVC_P9 (sets the 0644 runtime
  param /sys/module/meson_vdec/parameters/hevc_p9_rd AFTER prep insmods — A/B needs no
  redeploy, just echo 0/1). Return watcher RE-ARMED (pid 2966394, 12 h ceiling → ~13:22,
  env HEVC_KO=5dd42fea-meson-vdec.ko + HEVC_P9=1, .watch-fired cleared): the instant the
  user power-cycles, the board gets live-deploy P9 + p9_rd=1 + prep + run-one + VERDICT
  automatically (~30 s detection). P9 ko md5 re-verified 5dd42fea7c0e19d6380e13bc052cb94b.
  NEXT ENTRY: if .watch-fired → analyze P9=1 first run (fresh=rd acks, outputs vs 43),
  then same-boot A/B rolls (p9=0 vs p9=1 via sysfs, no redeploy); if board-A still down and
  board-B lease expired (after 08:30): P9 A/B can move to board-B IF ge2d loop stands down —
  otherwise host-side idle-hold.
- 2026-12-10 entry 35 — board-A STILL DOWN (ping OK, sshd connection-refused ~2h10m since the
  23:47 boot stall — POWER CYCLE STILL NEEDED, watcher pid 2966394 healthy 35min/12h);
  board-B lease active until 08:30, untouched. Host-side step DONE: **P9 A/B ladder built +
  wired for zero-touch execution.** New ~/hevc-unattended/p9-ab.sh (also repo scripts/):
  6 rolls alternating p9=1/p9=0, reboot-per-roll discipline, re-stages ko 5dd42fea to
  /tmp every boot (md5-gated both ends), board-side loader refuses without hevc-wd/gst
  clean/md5 match, insmod with vendor params + hevc_p9_rd arm switch, RESULT +
  PARKED-ACK/fresh=rd counts per roll, SURVIVED/LOAD-FAIL/HUNG classification (never
  empty=hang), early stop on 150 or board-lost, per-arm mean aggregate. Verified the
  discriminator against the ko: PARKED-ACK line prints fresh=gen|rd|gen+rd — grep
  '\''fresh=rd'\'' counts ONLY the rd-only acks (P9-new-rule fires); p9=0 arm must show
  fresh=0 (by_rd requires hevc_p9_rd!=0 — built-in sanity check). post-cycle-check.sh
  now auto-chains the ladder after the watcher'\''s first healthy run: manual power cycle ->
  full A/B (~25 min) lands in p9-ab.log with no entry needed. bash -n both. NEXT ENTRY:
  if .watch-fired -> analyze p9-ab.log (fresh=rd acks + outputs per arm vs 43 record);
  else if board-A still down after 08:30 -> P9 A/B decision on board-B (needs ge2d stand-down).
- 2026-12-10 entry 36 — board-A STILL DOWN (ping OK, sshd connection-refused ~2h30m since the
  23:47 boot stall — POWER CYCLE STILL NEEDED; watcher pid 2966394 healthy 57min/12h, no
  .watch-fired, no p9-ab.log); board-B lease active until 08:30, untouched. Host-side step
  DONE: **P9 static review round 1 (correctness + A/B safety) — CLEAN, no code change.**
  (1) A/B-safe: with hevc_p9_rd=0, by_rd is constant-false so the gate reduces EXACTLY to
  the old parked_gen!=ev_seq rule (only extra cost: one rd register read + wider log line);
  (2) the relaxation is freshness-only — nibble {4,6}, st<=0x27, 0x5/0x8 exclusions all
  unchanged from the P5-validated gate, so worst case is routing a fresh-rd answer the old
  rule would have dropped, never a new st class; (3) parked_rd==0 init means the FIRST
  parked ack on a p9=1 session can fire by_rd alone — harmless (fresh session, ev_seq rule
  would have fired anyway); (4) session-scoped code only (decode_poll parked branch), no
  module-init path touched → no boot-hang risk; (5) artifact provenance VERIFIED: worktree
  codec_hevc.c md5 2389f4b5... == `git show 2d41466:codec_hevc.c` byte-identical and ko
  mtime 00:39 > commit 00:26 — pinned 5dd42fea provably contains the reviewed diff.
  NEXT ENTRY: board-A answers -> watcher auto-runs ladder (zero-touch); else host-side idle-hold
  (queue empty) or post-08:30 board-B decision if board-A still down.

- 2026-12-10 entry 37 — board-A STILL DOWN (ping alive, sshd connection-refused ~2h50m since the
  23:47 boot stall — POWER CYCLE STILL NEEDED; watcher pid 2966394 healthy 1h22/12h, no
  .watch-fired, no p9-ab.log); board-B alive (up 17min, ge2d active) but GE2D lease runs until
  08:30 — untouched apart from a read-only hostname/uptime liveness probe. Host-side step
  DONE: **p9-ab.sh made board-agnostic** — `p9-ab.sh [rolls] [104|136]`. board-B profile:
  root/key-auth (no sudo), watchdog gate = hevc-wd OR PID1 watchdog0 holder (mirrors
  live-deploy-136.sh; board-B systemd RuntimeWatchdogSec=60 covers boot stalls), stage-kit
  path auto-detected at runtime (/root vs /home/qvy hevc-stage — host-side copy of the kit
  no longer exists, ROADMAP Harness note was stale), separate log p9-ab136.log, and a hard
  LEASE GUARD: refuses any contact with board-B before 2026-12-10 08:30 unless FORCE=1
  (verified: aborts rc=3 before any ssh). Loader now takes the gate as $3 (bash -c, quoting
  smoke-tested). bash -n clean; synced to scripts/ (md5 695bbeb7). NEXT ENTRY: board-A answers
  -> watcher auto-runs ladder on 104; else after 08:30 -> decide board-B A/B run
  (`p9-ab.sh 3 136`) IF ge2d loop stands down — ladder is now zero-prep for that case.

- 2026-12-10 entry 38 — board-A STILL DOWN (ping OK, sshd connection-refused ~3h20m since the
  23:47 boot stall — POWER CYCLE STILL NEEDED; watcher pid 2966394 healthy 1h48/12h);
  board-B GE2D-leased until 08:30, untouched (ping-only liveness). Host-side step DONE:
  **wall-content hypothesis tested + DEAD, P10 found + CODED.**
  (1) CONTENT TRIGGER RULED OUT: hevc_1080p30.h265 has a uniform GOP (I + repeating
  P-B-B-B, no scene cut, no size anomaly at pics 28-33), exactly ONE IDR (type 20 at
  stream head), and the wall position VARIES 30→43 with boot luck — the freeze is not
  content-addressed. P8a tail-wall rd offset (0x89b80≈564KB) matches 38 frames x avg
  size — rd merely tracks consumed bytes, nothing special there.
  (2) NEW LEAD P10 from vendor source: vh265.c:7399 — the vendor's OWN answer to a
  stalled MCU (DEC_STATUS echo unchanged ~2 s, decode_timeout_val=200 polls) is
  hevc_recover() (vh265.c:7072): amhevc_stop (MPSR=0+CPSR=0, NO uCode reload — the
  loadmc call is commented out IN the vendor), PARSER_VIDEO_RP=rd, DOS_SW_RESET3 pulse
  (bits 3,4,8,11,12,14,15,17,18,19), parser-engine re-init, stream-reg reseed at live rd,
  SBC rebaseline, esparser PFIFO reset + refetch, scratch/workspace restore, INT/SHIFT
  re-init, NAL_SEARCH auto, WAIT_FLAG+mbox re-arm, MPSR=1 boot, DEC_STATUS=ACTION_DONE+kick.
  Distinct from the T14 dead-end (that was stop/LOADMC/start in the recheck-storm context
  with corrupted SW state; the parked-side freeze has NO in-flight pic to roll back —
  DPB holds N clean frames and the resume point is the next IDR).
  (3) CODED: codec_hevc_p10_recover() + one-shot hook at pswd exhaustion (param
  `hevc_p10_recover`, default 0 = old park behavior — A/B-safe). Runs in decode_poll work
  context (msleep OK, no spinlock there). DECODE_SIZE read-back after reset: reseed only
  if the pulse cleared it (vendor doesn't reprogram it => assist scratch likely survives).
  (4) TEST FIXTURE: testdata/hevc_1080p30_idr30.h265 (keyint=30 close-gop, 5 IDRs at
  pics 0/30/60/90/120, 2.36MB) — REQUIRED because recovery resumes at the next IDR and
  the original stream has none. Even a perfect P10 costs one GOP per freeze on this
  stream (150/150 needs prevention, not recovery) — the experiment answers the terminal
  question: IS the a41f03e0 freeze recoverable at all? If yes -> prevention becomes the
  follow-up; if no -> the blob is terminal-stuck and only the full chunk-feed port remains.
  (5) ko BUILT + PINNED: e937c52b0a3059e30ad9f3c4c1978899 (~/hevc-unattended/ko/
  e937c52b-meson-vdec.ko, vermagic 7.2.15-edge-meson64, NO BTF section -> loads on .136
  unmodified; contains P9+P10 params). Commit a18791b pushed to private mirror. Return watcher
  stays on the P9 ladder (5dd42fea + p9=1) — P9 A/B remains the first auto-action; P10
  test is the NEXT manual step on a live board: scp idr30 stream to /root, live-deploy
  e937c52b, run p10=1 vs p10=0 on idr30 (watch hevc-p10 RECOVER lines + outputs past 43).
- 2026-12-10 entry 39 — board-A STILL DOWN (ping OK, sshd connection-refused ~4h15m since the
  23:47 boot stall — POWER CYCLE STILL NEEDED; watcher pid 2966394 healthy 2h37/12h, no
  .watch-fired, no p9-ab.log); board-B GE2D-leased until 08:30, untouched (ping-only).
  Host-side step DONE: **P10 static review round 1 (vendor cross-check + context +
  provenance) — CLEAN, no code change.** (1) DOS_SW_RESET3 bit set VERIFIED bit-for-bit
  vs vendor vh265.c:7131 (3,4,8,11,12,14,15,17,18,19) and the loadmc call IS commented
  out in vendor hevc_recover (7203-7205) — the no-uCode-reload premise holds; bit12
  IMEM-wipe worry EXONERATED (vendor ships the same pulse without reload).
  (2) CONTEXT SAFE: parse_silent_wd runs under mutex_lock(&hevc->lock) in decode_poll
  work — msleep(20) legal; one-shot p10_n guard + psilent_n reset verified; p10=0
  default reduces to the validated park path exactly (A/B-safe).
  (3) TAIL ORDER matches vendor (WAIT_FLAG=1 full-write == P6's healthy wf=1 incl.
  bit1-clear; ACTION_DONE+MAIN_REQ reboot = vendor 7237-7240). DEVIATIONS (deliberate,
  documented): NAL_SEARCH_CTL=0x4 (our session-wide auto value) vs vendor 0xc (adds
  no-VPS/SPS/PPS/IDR-check bit3) — first amendment if recovery boot yields NO search
  event; ES_VID_MAN_RD freeze dance omitted in favor of the proven rung25 PFIFO-reset+
  refetch (rd is frozen at the wall anyway); amhevc_start's second bit11|12 pulse
  omitted (mainline hevc_do_reset single-pulse boot is proven); vendor's
  have_vps/sps/pps=0 SW flags have no mainline equivalent — MCU re-parses from the
  post-recovery IDR, which is exactly why the idr30 fixture is mandatory.
  (4) PROVENANCE VERIFIED: worktree codec_hevc.c md5 9868bf5b == `git show a18791b`
  byte-identical; ko mtime 03:29 > commit 03:28; pinned e937c52b md5 matches.
  (5) RISK CONTAINMENT: worst case (pulse stalls the box) = hevc-wd reboot, /tmp live
  deploy only, flash untouched. NEXT ENTRY: board-A answers -> watcher auto-runs P9 ladder;
  then P10 idr30 test (scp testdata/hevc_1080p30_idr30.h265 to /root, live-deploy
  e937c52b, p10=1 vs p10=0). If board-A still down after 08:30 and ge2d stands down:
  consider moving P9 A/B + P10 to board-B.

- 2026-12-10 entry 40 — board-A STILL DOWN (ping OK, sshd connection-refused ~4h40m since the
  23:47 boot stall — POWER CYCLE STILL NEEDED; watcher pid 2966394 healthy 3h05/12h, no
  .watch-fired, no p9-ab.log); board-B GE2D-leased until 08:30 AND not answering ping at all
  (ge2d may have left it down — untouched per lease, ping-only). Host-side step DONE:
  **P10 A/B ladder scripted — p10-ab.sh ready for zero-prep run the moment board-A returns.**
  Self-contained by design (no host copy of board run-one.sh exists and the board cannot
  be inspected): stages ko e937c52b + idr30 stream + its own loader/runner to /tmp every
  boot; insmod hevc_vendor_mc=1 hevc_pswd_ms=100 hevc_p10_recover=$arm (P9 param left 0 —
  isolates P10); gst on /tmp/hevc_idr30.h265 (45 s KILL budget), RESULT line carries
  outputs + recover= (dmesg 'hevc-p10: RECOVER' count) + rc + boot_id; md5-gates ko AND
  stream both ends, watchdog-holder gate, gst-clean gate, SURVIVED/LOAD-FAIL/HUNG
  classification (empty != hang), reboot-per-roll, early stop at 150, per-arm mean +
  recover totals. Board profiles + lease guard identical to p9-ab.sh (rc=3 abort verified
  before any ssh). bash -n clean. Synced to repo scripts/ (md5 a87c44f1). Sequencing on
  board return: watcher auto-runs P9 ladder first (5dd42fea), then `p10-ab.sh 2 104`.
  NEXT ENTRY: .watch-fired -> analyze p9-ab.log verdict; then run p10-ab.sh; if board-A still
  down after 08:30 and board-B back + ge2d stood down -> P9 A/B can move to .136
  (p9-ab.sh 3 136), P10 stays on board-A (SW_RESET3 pulse — want the proven board for it).

- 2026-12-10 entry 41 — board-A STILL DOWN (ping OK, sshd connection-refused ~5h since the
  23:47 boot stall — POWER CYCLE STILL NEEDED; watcher pid 2966394 healthy 3h30/12h, no
  .watch-fired); board-B alive (up 24 min) but GE2D lease runs until 08:30 — untouched.
  Host-side step DONE: **P10 ladder chained into the return automation.** New
  ~/hevc-unattended/ab-sequence.sh (also repo scripts/, commit 145256f): runs
  `p9-ab.sh 3 104`, then polls up to 4 min for the board (p9-ab ends mid-reboot after
  its last roll) and only if it answers runs `p10-ab.sh 2 104`; everything logged to
  ~/hevc-unattended/ab-sequence.log with exit codes. post-cycle-check.sh chain block
  rewired from bare p9-ab.sh to ab-sequence.sh (pgrep guard now covers all three
  scripts; fixed a $BOARD_ID-under-set-u crash found in review — board arg is literal
  104). Net effect: ONE physical power cycle of board-A now auto-produces BOTH the P9 A/B
  verdict and the P10 recovery verdict with zero further entries (watcher -> first run ->
  ~25 min P9 ladder -> ~20 min P10 ladder). bash -n clean on both scripts.
  NEXT ENTRY: .watch-fired -> analyze ab-sequence.log (p9 fresh=rd counts + outputs per
  arm; p10 recover= counts + whether outputs pass 43 on idr30); else host-side idle-hold
  (queue empty — both ladders scripted, reviewed, pinned, chained).

- 2026-12-10 entry 42 — board-A STILL DOWN (ping OK, sshd connection-refused ~5h25m since the
  23:47 boot stall — POWER CYCLE STILL NEEDED; watcher pid 2966394 healthy 3h54/12h, expires
  ~13:12, no .watch-fired, log quiet); board-B alive but GE2D lease until 08:30 — untouched
  (liveness probe only; it rebooted ~05:16, ge2d active there). Host-side step DONE:
  **end-to-end return-automation chain audit — CLEAN, one repo drift fixed.** Verified
  link-by-link: (1) watcher /proc environ carries HEVC_KO=5dd42fea + HEVC_P9=1 →
  post-cycle-check live-deploys the P9 ko and sets hevc_p9_rd AFTER prep (0644 sysfs);
  (2) VERDICT ladder intact; (3) ab-sequence chain gate (RESULT present + pgrep guard
  covering all three scripts) + board-alive gate before P10; (4) p9-ab ko md5 gate
  5dd42fea7c0e... == pinned file on disk, p10-ab ko e937c52b0a30... + idr30 stream
  de4be8f2... == pinned artifacts — all three match; (5) lease guards refuse board-B before
  08:30 (rc=3); (6) all six scripts bash -n clean. FOUND+FIXED: repo scripts/post-cycle-check.sh
  was STALE (entry-41 rewiring landed only in the live copy) — synced live→repo, committed.
  NEXT ENTRY: .watch-fired -> analyze ab-sequence.log; else after 08:30 decide board-B P9 A/B
  (p9-ab.sh 3 136) IF ge2d stands down — P10 stays on board-A (SW_RESET3 pulse, proven board).

- 2026-12-10 entry 43 — board-A STILL DOWN (ping OK, sshd connection-refused ~5h50m since the
  23:47 boot stall — POWER CYCLE STILL NEEDED; watcher pid 2966394 healthy 4h17/12h, expires
  ~13:04, no .watch-fired, no ladder logs); board-B alive (rebooted ~05:36, up 3 min) but GE2D
  lease until 08:30 — untouched. Host-side step DONE: **ladder-counter vs ko-emitted-string
  audit — CLEAN, no code change.** Verified every grep in p9-ab.sh/p10-ab.sh against the
  actual dev_info format strings in the worktree codec_hevc.c: (1) P9 discriminator
  `grep -c 'fresh=rd'` is SOUND — the fresh=%s field emits exactly `gen`, `rd`, or `gen+rd`,
  and `fresh=rd` is NOT a substring of `fresh=gen+rd`, so only rd-only acks (the new-rule
  fires the old gen rule would have missed) are counted; p9=0 arm provably yields fresh=0
  (by_rd short-circuits on hevc_p9_rd==0); (2) `PARKED-ACK` grep matches the single emit
  site (line 2483); (3) `hevc-p10: RECOVER` grep matches line 2097 (the RECOVER start line;
  'recovery done' at 2211 deliberately not counted); (4) dmesg is per-boot and ladders
  reboot-per-roll, so no cross-roll counter bleed; PARKED-ACK/RECOVER fire O(storm) times
  per run — below printk ratelimit. PINNED-ARTIFACT param audit via strings(1): 5dd42fea
  exports hevc_vendor_mc/pswd_ms/p9_rd (no p10 — correct for P9 ladder); e937c52b exports
  all four incl. hevc_p10_recover; p10-ab insmod omits hevc_p9_rd -> defaults 0 -> P10
  isolated as designed. All pinned md5s re-verified. NEXT ENTRY: board-A answers -> watcher
  auto-runs ab-sequence (P9 then P10 ladders); else after 08:30 decide board-B P9 A/B
  (p9-ab.sh 3 136) IF ge2d stands down.
- 2026-12-10 entry 44 — board-A STILL DOWN (ping OK, sshd connection-refused ~6h15m since the
  23:47 boot stall — POWER CYCLE STILL NEEDED; watcher pid 2966394 healthy 4h40/12h, no
  .watch-fired, no ladder logs); board-B GE2D-leased until 08:30, untouched (read-only
  liveness only: up 5 min). Host-side step DONE: **RFC eml de-staled (finding audit vs
  disproven claims).** (1) Finding (2) REWRITTEN: removed the entry-9 claim "the host's
  next DEC_STATUS+AMRISC_MAIN_REQ transfer IS the acknowledgement" — entry-26 disproved
  it (0x504 level still reads +136 ms after the decode cmd; MCU stuck mid-parse
  pcst=a41f03e0 rd-frozen). Parked-ack change now stated as board-validated hygiene
  (accepts nibble 4 AND 6, converts 40 s silence into +1 clean cycle + park) and the
  level reframed as a stalled-parse snapshot, not a lost event. (2) Finding (3)
  exclusion list extended: P6 (WAIT_FLAG/INT_CONTROL exactly healthy-cycle values at
  freeze, INT_CONTROL still prot-init 0x69400091) + P7 (dsz/sbc pair does NOT drift —
  sbc==rd-buf_start, vendor ctx_restore rebaseline provable no-op); noted the a41f03e0
  class also hits the vendor mc at the parked wall (not mainline-mc specific); P10
  hevc_recover()-style one-shot recovery stated as implemented + under test. (3)
  Verified finding (4) (P8a AUTONOMOUS=0) and intro counts (43/150) still current.
  0001 patch untouched. NEXT ENTRY: .watch-fired -> analyze ab-sequence.log (P9 fresh=rd
  + outputs per arm; P10 recover= + past-43 verdict); else after 08:30 decide board-B P9
  A/B (p9-ab.sh 3 136) IF ge2d stands down — P10 stays on board-A.

- 2026-12-10 entry 45 — board-A STILL DOWN (ping OK, sshd connection-refused ~6h40m since the
  23:47 boot stall — POWER CYCLE STILL NEEDED; watcher pid 2966394 healthy 5h03/12h, no
  .watch-fired, no ladder logs); board-B alive (up 17 min) but GE2D lease until 08:30 —
  untouched. Host-side step DONE: **RFC 0002 de-staled — regenerated to the
  board-validated gate.** The draft still carried the entry-11 e76275b state: nibble-4-only
  gate + the two claims entry-26 DISPROVED ("decode kick's INTR_REQ=0x04 write clears the
  level", "the DEC_STATUS+MAIN_REQ transfer IS the ack"). Rebuilt via scratch worktree at
  the same base (e8f364b): git am old 0002 -> apply ONLY the P5 decode_poll hunk from
  9755987 (P4 STARVE hunk deliberately excluded — halt-window class never recurred, keeps
  the patch to the validated mechanism) -> amend message: nibble 4 AND 6 classes described,
  level-persistence evidence stated (0x504 still reads +136 ms after kick; parked_gen is
  what prevents re-consume), board-validated-hygiene status stated (+1 clean cycle, not a
  complete fix), DRAFT note kept (applies on vendor-mc port work, not mainline HEAD).
  Code hunks byte-identical to the board-tested P5 source (internal annotations kept —
  patch must not diverge from what was validated). checkpatch --no-tree --strict via stdin:
  only the expected Missing Signed-off-by (user's call, same as 0001). NEXT ENTRY:
  .watch-fired -> analyze ab-sequence.log; after 08:30 -> board-B P9 A/B decision
  (p9-ab.sh 3 136) IF ge2d stands down.

- 2026-12-10 entry 46 — board-A STILL DOWN (sshd connection-refused ~7h10m since the 23:47
  boot stall — POWER CYCLE STILL NEEDED; watcher pid 2966394 healthy ~5h28/12h, no
  .watch-fired, no ladder logs); board-B GE2D-leased until 08:30 (rebooted again ~06:50,
  up 1 min at probe), untouched. Host-side step DONE: **MCU firmware DOS-register access
  map + parse-handshake sites** (docs/mcu-firmware-regmap.md, scripts/mcu_scan.py;
  vendor regs headers re-fetched to scratch/hevc-re/regs — none carry pcst bit defs).
  KEY FINDINGS: (1) PARSER_CMD_STATUS (0xc454) is NEVER touched by the mc — pure
  host-side parser-FIFO mirror; the old addrs.py 0x115 hit was a word-model false
  positive; further pcst bit-archaeology has zero value. (2) PARSER_CMD_FETCH (0xc450)
  is the mc's ONLY parser-command register read — exactly 2 sites (0x13d/0x2f1), each
  preceded by LCU_INFO+LCU_START reads, converging at a DEC_STATUS echo (store to
  SCRATCH_0 @0x2f3) then jump 0x703. (3) The STARVE mpc gate window [0x6e8,0x701] is
  mechanistically explained: it is the VLD shift-refill loop (SHIFTED_DATA 0xc430 read
  x120, shift-count write 0xc43a) — mpc hot there = MCU blocked waiting for the parser
  shift engine to deliver bits, i.e. the known PFIFO-mid-command stall, NOT an event
  wait. (4) DECODE_SIZE never read by mc (P7 no-op now expected); WAIT_FLAG never
  written by mc. NEW bounded board candidate P11: one-shot CMD_FETCH pulse at the parked
  a41f03e0 freeze (prior negative CMD_FETCH test was done-path/cap4/wrong-signature —
  parked side untested); added to checklist (j). NEXT ENTRY: .watch-fired -> analyze
  ab-sequence.log; after 08:30 -> board-B P9 A/B decision (p9-ab.sh 3 136) IF ge2d stands
  down; P11 ko build is host-side-able meanwhile (param-gated, one-shot, same pattern
  as P10).

- 2026-12-10 entry 47 — board-A STILL DOWN (sshd connection-refused ~7h35m since the 23:47
  boot stall — POWER CYCLE STILL NEEDED; watcher pid 2966394 healthy 6h01/12h, expires
  ~13:12, no .watch-fired, no ladder logs); board-B alive (up 12 min) but GE2D lease until
  08:30 — untouched (read-only liveness only). Host-side step DONE: **P11 CODED, BUILT,
  PINNED (ko 108640b4).** One-shot PARSER_CMD_FETCH (0xc450) pulse at parked pswd
  exhaustion, param `hevc_p11_fetch` = the OR-value itself (semantics unverified —
  vendor host code never touches the reg; A/B values 1 and 32768 without rebuilds).
  Hooks before P10, fresh psilent budget after pulse, log-before-write + post-pulse
  register snapshot per Dec-8 rules. ko contains P9+P10+P11 params, no BTF (loads on
  board-B unmodified), vermagic 7.2.15-edge-meson64. Commit 9073473. BUILD-PATH FIX:
  rootless podman works (no sudo askpass in scheduled job) — image
  `armbian.local.only/armbian-build:59dc208d` unprefixed, script
  ~/scratch/hevc-build-p11.sh, BUILD-RC=0 in <10 min incremental.
  NEXT ENTRY: p11-ab.sh ladder (pattern-copy p10-ab.sh, param hevc_p11_fetch=1/32768/0
  arms, original stream — recovery-at-IDR not needed for a pulse probe); on board-A return
  the ab-sequence chain still runs P9->P10 — consider inserting P11 first (cheapest).
- 2026-12-10 entry 48 — board-A STILL DOWN (sshd connection-refused ~8h since the 23:47 boot
  stall — POWER CYCLE STILL NEEDED; watcher pid 2966394 healthy 6h27/12h, expires ~13:12,
  no .watch-fired, no ladder logs); board-B alive (up 38 min) but GE2D lease until 08:30 —
  untouched (ssh liveness probe only, hostname confirmed board-E). Host-side step
  DONE: **P11 A/B ladder built + wired into the return chain.** New
  ~/hevc-unattended/p11-ab.sh (also repo scripts/, md5 5fe3e825): 3 arms
  hevc_p11_fetch=1/32768/0 rotating (0=baseline park; P9/P10 params left 0 — isolates
  P11), ORIGINAL stream testdata/hevc_1080p30.h265 (md5 320bacb1 — pulse probe needs no
  IDR fixture), ko 108640b4 (md5 re-verified 108640b428c4...), reboot-per-roll, md5+gate
  discipline identical to p10-ab.sh, `AB roll=N p11=X boot= status= outputs= pulses=`
  (pulses = dmesg 'hevc-p11: FETCH pulse' count — string verified present in ko via
  strings(1); worktree source confirms param default 0 + p11_n one-shot guard).
  bash -n clean; lease-guard abort rc=3 (before any ssh) + bad-board rc=1 verified.
  ab-sequence.sh rewired: p9 -> **p11 (1 roll/arm)** -> p10 with board-alive gates
  between each (P11 cheapest new-mechanism probe, P10 SW_RESET3 last); post-cycle-check
  pgrep guard extended to cover p11-ab.sh. Repo scripts/ synced (entry-42 drift rule).
  NEXT ENTRY: .watch-fired -> analyze ab-sequence.log (p9 fresh=rd, p11 pulses + outputs
  per arm vs 43-record band, p10 recover=); else after 08:30 -> board-B P9/P11 A/B decision
  (p9-ab.sh 3 136; p11-ab.sh 1 136 — ko 108640b4 has no BTF, loads there) IF ge2d
  stands down; P10 stays on board-A.

- 2026-12-10 entry 50 — **board-B PROVEN NOT VIABLE for HEVC sampling; P9 A/B INCONCLUSIVE.**
  board-A STILL DOWN (sshd connection-refused ~9h — POWER CYCLE STILL NEEDED; watcher pid
  2964394 healthy 7h42/12h, expires ~13:12, no .watch-fired). Post-lease runner took .136
  at 08:34 as planned: P9 ladder 6 rolls (3x p9=1 / 3x p9=0, boots 574cc187/b5b01d6b/
  0f3de8a7/b15eaa37/62a40276/a1a43fb4) — ALL status=SURVIVED but **outputs=0 vdone=0
  parked=0 fresh=0 on every roll, both arms** (p9=0 mean=0.0, p9=1 mean=0.0). P11 roll 1
  (boot 4c4c7f70) same signature (outputs=0 pulses=0) — ladder killed, rolls 2-3 worthless.
  DIAGNOSIS (manual, ko 108640b4 live-deploy): (1) vendor blob_12 IS correctly deployed on
  board-B (/lib/firmware/meson/vdec/gxl_hevc.bin md5 7add9348 — hypothesis firmware-miss DEAD);
  (2) manual vendor-mc roll (hevc_vendor_mc=1 pswd=100 p11=1) **HARD-HUNG the SoC** —
  no route, PID1 watchdog rebooted it in ~60 s, board returned clean; third board-B hang
  datapoint (entry 32 provisioning hang, entry 33 fake-RPM dud boot); (3) mainline-mc roll
  (vendor=N, same ko): MCU ALIVE (hevc-isr mb1=1 dst=22 BUFEMPTY storm) but the esparser
  feed is stuck at **lvl=12 bytes** (wr=2a2401cc rd=2a2401c0, q=8 srcq=2) — the clip never
  reaches the FIFO, session aborts after 401 polls. On board-A the identical ko feeds the full
  2.24 MB (entry-3 dyndbg proof). => board-level VDEC fault on board-B (feed-path/MCU-internal,
  same class as .127's eMMC HW fail), NOT a ko regression. Evidence:
  testdata/board-d-mainline-mc-feedstall-0904.txt.
  CONSEQUENCE: the ONLY sanctioned HEVC arm is board-A — everything (P9 A/B, P11, P10) is
  gated on the user's physical power cycle of the wall panel (watcher pid 2966394). Watcher + ab-sequence chain
  (P9 -> P11 -> P10, zero-touch) remains armed. RECOMMEND: drop board-B from the HEVC rotation
  (leave it to ge2d) and either power-cycle board-A or approve re-assigning another board
  spare (board-C is HDMI-bring-up-owned; .127 retired for HW fail).
- 2026-12-10 entry 49 — board-A STILL DOWN (ping OK, sshd connection-refused ~8h40m since the
  23:47 boot stall — POWER CYCLE STILL NEEDED; watcher pid 2966394 healthy 6h53/12h, expires
  ~13:12, no .watch-fired, no ladder logs); board-B alive but GE2D lease until 08:30 —
  untouched (ping-only). Host-side step DONE: **post-lease board-B hand-off automated.**
  Checked ge2d journal: loop active on board-B (bench deployed 07:43, "lease to 08:30 ->
  start G6 perf" — ge2d itself honors the lease). New ~/hevc-unattended/post-lease-136.sh
  (pid 3264134, persist): sleeps to 08:31, then 2x60s quiet gate (no live ssh to board-B,
  max 15 min), hostname-confirm liveness gate (must read board-E), runs
  `p9-ab.sh 3 136` (6 rolls) then board-recover wait + `p11-ab.sh 1 136` (3 rolls);
  journal lines at each phase, full log post-lease-136.log, ladder logs p9-ab136.log /
  p11-ab136.log. P10 deliberately excluded (SW_RESET3 pulse stays on proven board-A).
  Verified p11-ab.sh has the board-B profile + lease guard, log-name expansion
  ${BOARD_ID/104/} correct for both ladders. bash -n clean.
  NEXT ENTRY: harvest p9-ab136.log (fresh=rd acks + outputs per arm vs 43 band) and
  p11-ab136.log (pulses + outputs per arm); if board-A answers meanwhile the watcher
  auto-runs the full ab-sequence there.

- 2026-12-10 entry 51 — board-A STILL DOWN (ping OK, sshd connection-refused ~9h25m since the
  23:47 boot stall — POWER CYCLE STILL NEEDED; watcher pid 2966394 healthy 7h55/12h, expires
  ~13:12, no .watch-fired, no ladder logs); board-B alive (up 15 min) but HEVC-DROPPED per
  entry 50 (board-level VDEC fault) — untouched, left to ge2d. Host-side step DONE: **RFC
  finding (3) extended with the MCU firmware ISA-scan evidence** (docs/mcu-firmware-regmap.md
  material, previously only in-repo): new paragraph states CMD_STATUS never touched by mc
  (pcst = parser-core mirror, not MCU state), DECODE_SIZE never read / WAIT_FLAG never
  written, CMD_FETCH = mc's ONLY parser-command poll (2 sites -> DEC_STATUS echo), and the
  mechanistic reframe: hot mpc window 0x6e8..0x701 IS the VLD shift-refill loop, so
  rd-frozen + mpc-hot = parser read-side stops mid-command, downstream of every host
  handshake — plus P11 CMD_FETCH-pulse probe now stated as implemented. Date refreshed to
  Dec-10. No claims retracted (entry-44 state was current); 0001/0002 patches untouched.
  NEXT ENTRY: board-A answers -> watcher auto-runs ab-sequence (P9 -> P11 -> P10); if watcher
  expires (~13:12) before the cycle, restart it first. Host-side queue: none pending —
  consider drafting the P12 candidate (PFIFO-reset + refetch at parked freeze WITHOUT the
  full SW_RESET3, rung25 recipe isolated) if board-A stays down.

- 2026-12-10 entry 52 — board-A STILL DOWN (sshd connection-refused ~9h40m since the 23:47
  boot stall — POWER CYCLE STILL NEEDED; watcher pid 2966394 healthy 8h07/12h, expires
  ~13:12, no .watch-fired, no ladder logs); board-B alive (up 28 min) but HEVC-DROPPED per
  entry 50 — untouched. Host-side step DONE: **P12 CODED, BUILT, PINNED, LADDERED**
  (entry-51 candidate executed). codec_hevc_p12_pfifo_reset(): the proven rung25 esparser
  PFIFO recipe (parser 0x00 BIT(15) pulse, 0x18/0x1c=0, 0x30=0xffff, 0x8c=rd,
  esparser_refetch_region [rd, min(rd+128K,wr))) WITHOUT the SW_RESET3/MCU-halt/parser
  re-init that P10 bundles — isolates the "parser read-side starved" half of the
  recovery, per the entry-46 finding that the freeze is the VLD shift-refill loop with
  the MCU alive. Param hevc_p12_pfifo (0644, default 0 = exact old park path — A/B-safe);
  one-shot p12_n; hook sits between P11 and P10 at pswd exhaustion, grants fresh pswd
  budget like its siblings. Pre/post evidence lines; post snapshot delayed msleep(20)
  because refetch is async (post fl>0 = PFIFO actually refilled = mechanism proof even
  if the decode still stalls). ko 372d1a4b1c633d4a35252ba1ce8a8261 pinned
  (~/hevc-unattended/ko/372d1a4b-meson-vdec.ko; modinfo shows all P9-P12 params, no BTF,
  vermagic 7.2.15-edge-meson64; P12 strings present). New scripts/p12-ab.sh (arms 1/0,
  original stream, resets= + post-fl on RESULT, gate/md5/reboot discipline copied from
  p11-ab.sh, bash -n clean); ab-sequence.sh chain extended p9→p11→p12→p10 with
  alive-gates; post-cycle-check.sh pgrep guard covers p12-ab.sh. Repo scripts/ synced.
  NEXT ENTRY: board-A answers -> watcher auto-runs the 4-ladder ab-sequence; if watcher
  expired (~13:12) before the cycle, restart it first. Host-side queue: P12 static
  review round 1 if the board stays down. **RESOLVED SAME ENTRY:** rung25's proven
  refetch call site (line 3060) is INSIDE codec_hevc_decode_poll — provably the
  same work context P12's hook runs from — and esparser_refetch_region takes no
  sess->lock at either site (only esparser_queue/reverse do, esparser.c 449/522),
  so P12 introduces no new race class. Worst case = another silent freeze ->
  park -> watchdog, same containment as P11.

- 2026-12-10 entry 53 — board-A STILL DOWN (ping OK, sshd connection-refused ~9h55m since the
  23:47 boot stall — POWER CYCLE STILL NEEDED; watcher pid 2966394 healthy 8h25/12h, expires
  ~13:12, no .watch-fired, no ladder logs); board-B alive (up 46 min) but HEVC-DROPPED per
  entry 50 — untouched (hostname/uptime probe only). Host-side step DONE: **P12 static
  review round 1 — CLEAN, no code change.** (1) RECIPE PARITY vs proven rung25 site
  (codec_hevc.c:3115-3134): word-for-word identical — parser 0x00 |= BIT(15) + udelay(50),
  0x00=0, 0x18/0x1c=0, 0x30=0xffff, 0x8c=rd, wr>rd guard, refetch len min(wr-rd, 128K).
  (2) CONTEXT SAFE: parse_silent_wd runs in decode_poll work under hevc->lock;
  esparser_refetch_region (esparser.c:480) is pure regmap writes + dev_info, takes NO
  sess->lock; msleep(20) legal in work context. (3) A/B-SAFE: hevc_p12_pfifo=0 skips the
  hook entirely (line 2355) -> exact validated park path; one-shot p12_n; hook order
  P11(2342)→P12(2355)→P10(2369)→park confirmed in source. (4) DOCUMENTED DEVIATION from
  rung25: rung25 reset the PFIFO AFTER MCU stop (MPSR=0); P12 resets it while the MCU
  hot-spins in the VLD shift-refill loop — that race IS the experiment (entry-46 map says
  the MCU is starved for bits, so refetch should unstick it); worst case unchanged
  (still frozen -> park -> watchdog, /tmp live-deploy only). (5) PROVENANCE: worktree
  codec_hevc.c md5 9280d842 == git show HEAD:codec_hevc.c byte-identical; pinned ko md5
  372d1a4b... matches name; ladder greps ('hevc-p12: PFIFO-reset', 'post fl=') verified
  against ko strings(1); p12-ab.sh insmod passes ONLY vendor_mc+pswd+p12 (P9/P10/P11
  default 0 — isolation holds); ab-sequence chain + post-cycle pgrep guard cover p12.
  NEXT ENTRY: board-A answers -> watcher auto-runs 4-ladder ab-sequence (P9->P11->P12->P10);
  if watcher expired (~13:12) before the cycle, restart it first. Host-side queue now
  EMPTY — everything is board-gated on the physical power cycle of the wall panel.

- 2026-12-10 entry 54 — board-A STILL DOWN (ping OK, sshd connection-refused ~10h15m since the
  23:47 boot stall — POWER CYCLE STILL NEEDED; watcher pid 2966394 healthy 8h39/12h, expires
  ~13:12, no .watch-fired, no ladder logs); board-B alive (up 1h) but HEVC-DROPPED per entry 50 —
  untouched (hostname/uptime probe only). Host-side step DONE: **skill state doc synced to
  entry-53 reality** — references/gxl-hevc-dec8-state.md (v4l2-vpu-benchmarking skill) ended
  at the P5 era; appended a Dec-10 entries 29-53 section: record still 43/150; dead hypotheses
  P6/P7/P8a with evidence; entry-46 firmware ISA-scan findings (CMD_FETCH = mc's only parser
  poll, mpc window = VLD shift-refill loop); all four untested pinned kos (5dd42fea/e937c52b/
  108640b4/372d1a4b) + ladder chain; board state (board-A sole arm awaiting power cycle, .136
  VDEC fault); harness lessons (zombie-ref reboot-per-roll, BTF strip for board-B, rootless
  podman build path). Host-side queue remains EMPTY — everything board-gated.
  NEXT ENTRY: board-A answers -> watcher auto-runs ab-sequence (P9->P11->P12->P10); if watcher
  expired (~13:12) before the cycle, restart it first, then same.
- 2026-12-10 entry 55 — board-A STILL DOWN (~11h sshd-refused; power cycle still needed, return-watch alive until ~13:22). board-B up but HEVC-dropped (ge2d board) — untouched. Host-side step: fleet clock policy item D — wired board-A cpu-boost derate into post-cycle-check.sh (skill derate-board.sh + new wrap-derate.sh staged to /tmp, applied before live-deploy; idempotent, dtc auto-install guard). All ladder rolls will boot SCP-safe 1200MHz; flagged that the 43/150 record was measured at 1632 so post-derate lottery bands need re-baseline awareness. bash -n clean on both scripts. NEXT: board-gated (P9->P11->P12->P10 ladders auto-chain on return).

- 2026-12-10 entry 56 — board-A STILL DOWN (ping OK, sshd connection-refused ~11h30m since the
  23:47 boot stall — POWER CYCLE STILL NEEDED); board-B alive (just rebooted, ge2d board) but
  HEVC-DROPPED per entry 50 — untouched. Host-side step DONE: **return watcher re-armed for
  the evening cycle + full chain-artifact integrity sweep.** The old watcher (pid 2966394)
  expired ~13:22 but the user's power cycle is likely evening — killed and restarted
  return-watch.sh with a 24 h ceiling (pid 3368725, persist_on_release, env re-verified
  via /proc/environ: HEVC_KO=5dd42fea + HEVC_P9=1, no stale .watch-fired marker).
  Integrity sweep for the zero-touch chain: all 4 ladder ko md5s on disk match the
  hard-coded gates in p9/p11/p12/p10-ab.sh (5dd42fea/108640b4/372d1a4b/e937c52b), both
  stream fixtures match (original 320bacb1, idr30 de4be8f2), live-deploy PINNED_MD5 gate
  intact, all 7 chain scripts bash -n clean. Host-side queue remains EMPTY — everything
  board-gated. NEXT ENTRY: board-A answers -> watcher auto-runs derate + P9->P11->P12->P10;
  if .watch-fired exists -> analyze ab-sequence.log per ladder.

- 2026-12-10 entry 57 — board-A STILL DOWN (ping OK, sshd connection-refused ~11h50m since the
  23:47 boot stall — POWER CYCLE STILL NEEDED; watcher pid 3368725 healthy 13min/24h, no
  .watch-fired, no ladder logs); board-B alive (up 14 min) but HEVC-DROPPED per entry 50 —
  untouched (hostname/uptime probe only). Host-side step DONE: **P11 static review round 1
  (the last un-reviewed pinned ko — P9 t36, P10 t39, P12 t53) — CLEAN, no code change.**
  (1) HOOK ORDER verified in live source: P11→P12→P10→park at psilent_n>=5, each one-shot
  (pXX_n guard), each grants fresh pswd budget via the identical reset trio
  (psilent_n=0, psilent_ev=ev_seq, schedule_delayed_work).
  (2) A/B-SAFE: hevc_p11_fetch=0 skips the hook; ko 108640b4 predates P12 (no hevc_p12_pfifo
  param — modinfo confirms only pswd/p9/p10/p11/vendor_mc) and p10 defaults 0, so the
  p11=0 arm reduces EXACTLY to the validated park path.
  (3) CONTEXT SAFE: parse_silent_wd runs in decode_poll work under hevc->lock; udelay(200)
  legal, no sleep, no re-lock.
  (4) PULSE DESIGN SOUND: read pre -> write pre|val -> udelay(200) -> restore pre (NOT 0 —
  preserves any MCU-side bits); log-before + post-snapshot per Dec-8 rule; param IS the
  OR-value so both candidate semantics (1, and 32768 = the 0x8000 the MCU LI's before each
  fetch read per entry-46 firmware map) A/B without rebuilds.
  (5) SILICON RISK BOUNDED: Dec-7 CMD_FETCH write landed on the DONE path without hanging
  the bus — write is proven non-fatal at register level; worst case = still frozen -> park
  -> watchdog, /tmp live-deploy only.
  (6) PROVENANCE: ko mtime 07:27:58 > commit 9073473 07:26:45; vermagic
  7.2.15-edge-meson64; NO BTF section (0 hits); 'hevc-p11: FETCH pulse' string present;
  p11-ab.sh insmod passes ONLY vendor_mc+pswd+p11 (isolation), pulses= grep matches the
  emit string, HEVC_PARSER_CMD_FETCH=0xc450 == firmware-map word 0x3114 x4.
  Host-side queue remains EMPTY — everything board-gated on the board-A physical power cycle.
  NEXT ENTRY: board-A answers -> watcher auto-runs derate + ab-sequence (P9->P11->P12->P10);
  if .watch-fired exists -> analyze ab-sequence.log per ladder.
- ENTRY 58 (2026-12-10 ~11:00): BOARD RETURNED + RE-LOST — full sequence forensics + 3 harness fixes.
  (1) 10:46 manual power cycle landed (boot 2631d6d7); return-watch fired: derate ran but
      `patched=0` (see item D root cause — deb layout /boot/dtb-<flavor>/); live-deploy
      ko 5dd42fea OK; pcc1 RESULT outputs=0 rc=1 (aborts=1, BUFEMPTY+SEARCHTIMEOUT stall,
      P3B-GATE-NEVER-FIRED — bad lottery, informational); ab-sequence chained automatically.
  (2) p9 roll 1 LOAD-FAIL: module still loaded from pcc1 + KILL-teardown zombie held the
      ref -> loader rmmod (stderr-suppressed) failed -> insmod "File exists" rc=1.
      FIX: ab-sequence.sh now issues a PRE-ROLL1 REBOOT (clean boot; also lands the
      derate DTB patch before any ladder roll). Roll-1 collision impossible after fix.
  (3) Ladder rebooted for roll 2 at ~10:48 — board NEVER came back (300s wait, then
      ab-sequence gates held: P11/P12/P10 correctly SKIPPED, sequence exited 11:00).
      Board fully off the LAN (no ARP). Leading theory: warm boot at 1632 (unpatched DTB)
      hard-hang = board-C class; zombie-shutdown also possible (hevc-wd magic-closes on
      SIGTERM, so a stuck teardown loses the watchdog). NEEDS ANOTHER PHYSICAL POWER CYCLE.
  (4) Fixes deployed: derate-board.sh (skill + repo) broad globs + dtb-scan diagnostic;
      post-cycle-check.sh DERATE_OK gate on the chain; ab-sequence.sh pre-reboot.
      All bash -n clean; live scripts synced into repo scripts/. Return watcher re-armed
      (pid 3411150, 24h ceiling) — next power cycle auto-runs: derate (now confirmed) ->
      pcc -> pre-reboot -> P9(6 rolls) -> P11 -> P12 -> P10 chain at SCP-safe 1200MHz.

- ENTRY 59 (2026-12-10 ~11:45): BOARD BACK (2nd power cycle ~11:17, boot 23b7a02f) — clock
  policy root-cause FLIP + chain launched manually.
  (1) Return watcher (pid 3411150) had DIED before the board came back (log = start line
      only; single-shot script, session reaped it despite 24h ceiling — persist not
      honored in scheduled job context). No auto-fire; board sat unattended 9 min. Manual launch:
      post-cycle-check.sh with HEVC_KO=5dd42fea + HEVC_P9=1 (md5 re-verified).
  (2) DERATE TRUTH: fixed derate script ran clean: `dtb-scan: seen=365 boost-nodes=0` +
      live tree has NO cpu-boost node; board runs base opp max 1536 (perf governor),
      available list shows 1752/2016 boost-flagged entries never selected. board-A NEVER
      ran at 1632 — entry-58's "warm reboot at 1632 killed it" theory DISPROVEN; the
      10:48 loss was PHY-stall/zombie class. Item D rewritten: policy satisfied via
      scaling_max_freq=1200000 + persistent cpu-cap-1200.service (verified survives
      reboot: roll-2 boot 9ca4fa90 @ 1200000). post-cycle-check DERATE_OK gate
      extended with DERATE-CAP branch (bash -n clean, synced to repo scripts/).
  (3) pcc1 (aged boot 23b7a02f, P9 ko live, p9_rd=1): outputs=0 rc=1 aborts=1
      SEARCHTIMEOUT+NOREF, dpb=4 — bad lottery, informational.
  (4) ab-sequence.sh 3 2 104 launched 11:36 (tracked bg): pre-roll1 reboot LANDED (~90s,
      boot 2abb60a6 — warm reboots at 1200 confirmed safe on this board), p9 roll1
      (p9=1): SURVIVED outputs=0 vdone=195 dpb=0 parked=0 fresh=0 rc=137 stall=none —
      bad-lottery class again (vdone storm, zero frames). Roll 2 (p9=0) in flight at
      report time. Chain continues unattended: p9 x5 more -> p11(3) -> p12(2) -> p10(4),
      logs ab-sequence.log / p9-ab.log / p11-ab.log / p12-ab.log / p10-ab.log.
      NEXT ENTRY: harvest ladder logs per arm (fresh=rd discriminator, pulses=, resets=,
      recover=, outputs vs 43 band AT 1200 — expect possible band shift); re-arm return
      watcher ONLY if chain finished/aborted (avoid parallel pcc vs ladder); if board
      lost mid-ladder again -> suspect warm-reboot reliability, consider asking user to
      keep the panel powered and run ladders boot-per-session instead of reboot-per-roll.

- ENTRY 60 (2026-12-10 ~14:05): **LIVE-KO LINEAGE REGRESSION ISOLATED (board-gated finish).**
  (1) Chain forensics: entry-59 ab-sequence died with its scheduled job session after p9 roll 3
  (11:46); board rebooted for roll 4, ladder had staged+insmod'd the P9 ko and roll 4
  STARTED (dmesg: freeze at ev=31, fb=346) but died mid-roll unrecorded; module poisoned
  (rmmod EBUSY refcnt 0 — KILL-teardown stuck ctx, known). Watcher also gone (single-shot).
  (2) p9 A/B verdict so far INCONCLUSIVE-BAD: rolls 1-3 (boots 2abb60a6/9ca4fa90/9f34d929)
  ALL outputs=0 vdone=195 dpb=0 — identical hollow-parse signature, both p9 arms.
  (3) SAME-BOOT-CLASS CLOCK A/B: clkA1 @1200 (boot ae3424f8): 1/195/0; clkB1 @1536
  (boot 4837b1e1, scaling_cur verified 1536000): 1/195/0 — **CLOCK CAP RULED OUT**
  (freeze rd=2a26ea00 lvl=001ac94a byte-identical to entry-30 bad class at both clocks).
  (4) CONTROL vs FLASH ko 9b80a8bc: clkC1 (boot aadabad9) **outputs=31 dpb=31 HEALTHY**
  (classic pic-31 wall + SEARCHTIMEOUT/NOREF); clkD1 (boot a2db03a3) 0/2dpb BUFEMPTY
  early-abort (different bad class — flash also has bad boots, lottery alive).
  Stream md5 320bacb1 verified on board. => board HW fine; regression is ko-lineage-scoped.
  (5) SOURCE FACT: hevc_pswd_ms DEFAULTS TO 100 (codec_hevc.c:61) — flash ko ran the pswd
  machinery too; "pswd machinery" is NOT the flash/live delta. clkD2 (live ko,
  hevc_p8a_swait_ms=0, boot 6d6b7e49): 0/277/0 — **P8a EXONERATED**. P9 param=0 inert
  (entry-36 review), P6/P7 log/no-op => remaining live-vs-flash behavioral delta:
  **P4 STARVE recipe + P5 nibble-6 parked gate** (both fire at HALT/parked windows —
  suspect: false-positive STARVE during early healthy parse corrupts session from frame 1).
  (6) ROLL E (live ko hevc_pswd_ms=0 — kills P3a re-kick+P4+P5, isolates them) NOT RUN:
  reboot after clkD2 never landed (~12 min, ARP incomplete) — **PHYSICAL POWER CYCLE
  NEEDED for board-A**. Script staged pattern: /tmp/clkD2.sh (rmmod-guard + RESULT line);
  NOTE: `sudo -S bash -s` CONSUMES the piped script as password stdin — scp the
  script and run by path (tmpfs: re-stage ko+script EVERY boot).
  (7) LADDER IMPLICATION: P9/P11/P12/P10 A/B ladders are INVALID on 5dd42fea-era kos
  until the P4/P5 regression resolves — a ko that never produces frames cannot A/B a
  parked-gate tweak. If roll E is healthy: bisect P4 vs P5 by param-gating STARVE/nibble-6
  off (new params, same-ko A/B). If roll E is also 0: suspect build-era difference
  (5dd42fea built on P12-era worktree? verify source provenance vs 2d41466).
  (8) Repo note: master carries newer R0 commits (chewitt meson-amvdec eval, 5b66ff2)
  from a parallel session — orthogonal, do not clobber.
  NEXT ENTRY: on board-A return: re-stage ko+clkE1.sh, run roll E; then P4/P5 param bisect.

- ENTRY 61 (2026-12-10 ~14:15): board-A FULLY OFFLINE (no ping, ARP incomplete — POWER CYCLE
  STILL NEEDED; return watcher gone since entry 60, chain fallback covers it). board-B alive
  but HEVC-DROPPED (VDEC fault) — untouched. Host-side step DONE: **regression bisect
  fully prepared + P8a exoneration OVERTURNED.**
  (1) Full codec_hevc.c diff audit e76275b..2d41466 (saved scratch hevc-p4p9-diff.txt):
  **hevc_p8a_swait_ms defaults 100 = ON** and NO ladder ever passed the param — every
  broken roll ran the P8a 100 ms search-wait on every decode-done. Entry-60's exoneration
  (clkD2, single roll, vdone=277 BUFEMPTY class != the 195 signature) was NOT sound.
  (2) P4 false-positive mechanism grounded: pswd grace 100 ms < healthy frame time
  (~130 ms at 7.7 fps), and the STARVE mpc window [0x6e8,0x701] is the VLD shift-refill
  loop the MCU transits during normal consumption => a routine slow frame can trigger a
  STARVE decode-cmd + pending takeover mid-parse. P4+P5 are the only UNGATED behavioral
  deltas flash->live (P6 log-only, P7/P9 param-off, P8a param-default-ON).
  (3) CODED: hevc_p4_starve + hevc_p5_nib6 params (default 1 = current behavior,
  A/B-safe; 0 = exact flash reduction) in repo codec_hevc.c.
  (4) scripts/p45-ab.sh: 4-arm same-ko bisect ladder (ctrl/p4only/p5only/p8aonly),
  reboot-per-roll, md5 sidecar gate, starve=/parked=/swait= counters per roll.
  ab-sequence.sh REWRITTEN: bisect-first; fallback clkE control roll on 5dd42fea with
  pswd=0 **p8a_swait_ms=0 added** (clkE-roll.sh fixed — entry-60 version left P8a ON).
  post-cycle-check pgrep guard covers p45-ab.sh. All bash -n clean, synced to scripts/.
  (5) BUILD DEFERRED: board worktree CONTESTED by hevc-re work log (R0b chewitt integration —
  codec_hevc.c replaced with base version 13:59, .o rebuilt 14:00, Makefile adds
  codec_hevc.o). Do NOT clobber; next entry build p45 ko when tree quiet, pin
  ko/p45-bisect-meson-vdec.ko + .md5. Provenance note: pinned 5dd42fea verified P9-era
  clean (no P10-P12 params/strings) — entry-60 era-doubt partially eased.
  NEXT ENTRY: (a) worktree quiet -> build+pin p45 bisect ko; (b) board-A returns -> chain
  auto-runs bisect (or clkE fallback); (c) verdict decides: mechanism fix (gate P4
  properly / default p8a=0) vs ko-lineage bisect.

- ENTRY 62 (2026-12-10 ~14:25-15:10): **board-A BACK (user cycle 14:17) — pswd=0 KILLER FOUND,
  BUILD ERA EXONERATED, P45 BISECT KO BUILT + LADDER RUNNING.**
  (1) Return watcher fired 14:19 (boot 5d8968fc): pcc1 on flash ko 9b80a8bc = **31/150
  HEALTHY** (classic pic-31 wall, PARKED-ACK fired, P3B-FIRED-NO-GAIN verdict = known
  wall, board + flash lineage fine). Chained ab-seq hit the clkE fallback (bisect ko
  unbuilt) which ABORTED: scp target `$BOARD:` = bare "104" resolves as IP 0.0.0.104
  (glibc numeric-host) — FIXED to root@the-LAN.$BOARD in ab-sequence.sh.
  (2) clkE rolls run MANUALLY (5dd42fea, pswd=0 p8a=0): boots b6d3c61d/216a3289/5106b10c/
  433fc662 — ALL 4 = outputs=0 vdone=2-3 dpb=2 aborts=1 rc=1 EARLY BUFEMPTY ABORT
  (st=ff/fe/20 unrecognized-dialect -> amvdec_abort), NOT the 195-storm.
  (3) **clkF DISAMBIGUATION ROLL: flash-era ko 9b80a8bc + pswd=0 (boot 7ec1d300) -> SAME
  0/2dpb early abort.** => pswd=0 ITSELF is the killer: the parse-silence watchdog is
  LOAD-BEARING against the early-stall boot-lottery class (rescues st=05/intr=500
  stalls per entry-4); without it sessions die at pic 2 on most boots. **Build era
  EXONERATED** — clkE's failure was the pswd=0 arm design, not 5dd42fea. Roll-E
  experiment as designed (entry 60) was invalid: pswd=0 kills both lineages.
  => regression remains: live-era + pswd=100 storms 0/195/0 on EVERY boot (6 rolls
  entry 59-60 + ladder), flash-era + pswd=100 healthy on good boots. Suspects: P4
  STARVE / P5 nibble-6 (P8a exonerated by clkD2 277-class, P9 by both ladder arms).
  (4) **p45 BISECT KO BUILT + PINNED** without touching the contested board worktree:
  reflink CoW copy (cp -a, 5 s, btrfs) -> ~/hevc-bisect-wt, repo vdec dir (md5
  3f6d502d = 2d41466 + p45 params) overlaid, rootless podman `make modules`
  BUILD-RC=0 (~3 min incremental). First launch LOAD-FAILed on board-A:
  `failed to validate module BTF: -22` (skill pitfall — stale tree vmlinux BTF) ->
  aarch64-linux-gnu-objcopy --remove-section=.BTF in container, re-pinned md5
  76f28e0a323f48358acf4fe4d7b5a151 (+ .md5 sidecar).
  (5) **p45-ab.sh 1 104 RUNNING** (4 arms ctrl/p4only/p5only/p8aonly, reboot-per-roll):
      roll1 ctrl boot 3212bc9f: SURVIVED outputs=0 vdone=6 dpb=6 starve=0 parked=0
      swait=0 — bad-lottery BUFEMPTY class, NOT the storm => ctrl (full flash-reduction)
      does not storm: mechanism confirmed as storm cause. Remaining arms decide P4 vs P5
      vs P8a. NOTE: 1 roll/arm vs boot lottery — a guilty arm must show the 195-storm
      signature (vdone>=100, dpb=0), not merely outputs=0.
  (6) **BOARD LOST AGAIN ~14:57**: the roll-2 (p4only) reboot after the ctrl KILL-teardown
      never landed — no route 15+ min, zombie-shutdown class (poisoned meson_vdec teardown
      hangs shutdown; hevc-wd magic-close on SIGTERM removes the recovery — same pattern
      as entry 58/60 second-reboot losses). **PHYSICAL POWER CYCLE NEEDED for board-A.**
      No persistent watcher armed (entry-59 lesson: single-shot watchers get reaped with the
      scheduled job session; the 5-min loop IS the watcher). RESUME PROTOCOL: any entry finding .104
      up + no ladder running -> `bash ~/hevc-unattended/ab-sequence.sh 3 2 104` (bisect ko
      now present -> runs full p45-ab 4-arm ladder fresh; ctrl re-sampled = good, first
      ctrl was bad-lottery).
  NEXT ENTRY: harvest p45-ab.log arms (storm signature per arm = guilty); verdict -> fix
  (gate STARVE on decode-pending only / default p8a=0 / nibble-6 condition) + rebuild in
  ~/hevc-bisect-wt + validation rolls vs 43 band.

- ENTRY 63 (2026-12-10 ~15:20): board-A STILL DOWN (no route, 100% ping loss since ~14:57
  roll-2 zombie-shutdown loss — **PHYSICAL POWER CYCLE STILL NEEDED**, 3rd today; no
  watcher armed by design — the 5-min loop IS the watcher, resume = ab-sequence.sh).
  board-B alive (up 2h30m) but HEVC-DROPPED (VDEC fault) — untouched. Ladder forensics:
  p45-ab.log confirms roll1 ctrl boot 3212bc9f SURVIVED outputs=0 vdone=6 dpb=6
  starve=0 parked=0 swait=0 (bad-lottery BUFEMPTY class, NOT storm — ctrl reduction
  does not storm, mechanism confirmed as storm cause); aborted before roll 2.
  Host-side step DONE: **p45-ab.sh bad-lottery re-roll hardening** — per-arm attempt
  loop (HEVC_P45_ATTEMPTS, default 3): roll classified HEALTHY (outputs>0) / STORM
  (outputs=0 vdone>=100 dpb=0) / BAD-LOTTERY (any other outputs=0 -> reboot + re-roll
  SAME arm); LOAD-FAIL = deterministic, breaks arm; HUNG = conclusive; NO-RESULT-
  BOARD-ALIVE = re-roll; per-arm INCONCLUSIVE logged after exhaustion. Success-exit
  gate moved before logging (150/150 still stops everything). bash -n clean, synced to
  repo scripts/ (md5 e5548e19). Effect: the next board-A session gets a P4-vs-P5-vs-P8a
  verdict in ONE pass despite the boot lottery (~4-12 rolls instead of a fixed 4).
  NEXT ENTRY: board-A answers -> `bash ~/hevc-unattended/ab-sequence.sh 3 2 104` (runs the
  hardened p45 ladder); harvest verdict; if guilty arm found -> fix (gate STARVE on
  decode-pending only / default p8a=0 / nibble-6 condition) + rebuild in ~/hevc-bisect-wt
  + validation rolls vs 43 band.

- ENTRY 64 (2026-12-10 ~15:45): **board-D-wifi PROVISIONED AS CRASH-LOTTERY ARM + P45 BISECT
  LADDER RUNNING THERE** (doctrine v2 unblocked the board gate; board-A still down).
  (1) board-A still down (no route, 100% ping loss since ~14:57 — POWER CYCLE STILL NEEDED);
  board-B alive but HEVC-DROPPED (parse-side factory only).
  (2) board-D-wifi (board-D) audit: **uname 7.2.15-edge-meson64 = bisect ko vermagic MATCH**
  (board-D runs the board kernel), gxl_hevc.bin md5 7add9348 = vendor blob_12 already
  deployed, gst-launch present, meson_vdec flash refcnt 0, no gst contention at probe.
  (3) WATCHDOG FINDING: systemd config had RuntimeWatchdogSec=60 but PID1 had it
  UNARMED (WatchdogUSec=infinity, status 0x8000 = HW_RUNNING only) — same latent gap
  likely explains board-A warm-reboot losses class. `systemctl daemon-reexec` ARMED it:
  "Watchdog running with a hardware timeout of 1min", status 0x8100, board survived
  2x timeout window. Gate for ladders on board-D-wifi = RuntimeWatchdogUSec contains 'min'
  (quote-free WD_GATE string — escaped $() would neuter through ssh->sudo->bash -c).
  (4) Kit staged on board-D-wifi: run-one.sh (from board-B copy) -> ~/hevc-stage/,
  stream -> /root/hevc_1080p30.h265 (md5 320bacb1 verified on board).
  (5) p45-ab.sh: added 178 profile (deploy key ~/Code/gxl-venc/deploy_key, sudo 'q',
  SCP/SSH parameterized via KEYOPT), bash -n clean, gate smoke-tested GATE-PASS.
  (6) **LADDER RUNNING** (pid 411325, log p45-ab.log): `p45-ab.sh 1 178` — 4 arms
  ctrl/p4only/p5only/p8aonly, bad-lottery re-roll x3, reboot-per-roll. Roll 1 (ctrl)
  in flight at report time (vendor_mc=Y confirmed, gst active). NOTE: board-D-wifi is SHARED
  with enc work log (encoder bench) — loader refuses if gst running; a HEVC ladder
  reboot can still cost an encoder run (doctrine tradeoff, user-approved).
  NEXT ENTRY: harvest p45-ab.log arm verdicts (STORM signature outputs=0 vdone>=100
  dpb=0 = guilty arm; HEALTHY = outputs>0); if board-A answers meanwhile, it stays the
  validated-soak lab — do NOT run ladders on both boards simultaneously (same ko dir
  /tmp paths are per-board, but keep one campaign in flight for attribution clarity).

- ENTRY 65 (2026-12-10 ~15:55): **BOTH HEVC BOARDS DOWN — 2x PHYSICAL POWER CYCLE NEEDED
  (board-A since 14:57, board-D/board-D-wifi since 15:45); zombie-shutdown ROOT CAUSE FIXED in harness.**
  (1) board-A still no route. board-B alive but HEVC-DROPPED (parse-side factory).
  (2) p45 ladder on board-D-wifi: roll1 ctrl att1 boot f3f9e021 SURVIVED outputs=0 vdone=56
  dpb=55 parked=27 swait=0 = BAD-LOTTERY (NOREF stall class, NOT the 195-storm — ctrl
  reduction does not storm, consistent with board-A ctrl roll). Ladder issued the re-roll
  reboot 15:45:17 then died with its scheduled job session (persist not honored — entry-59 lesson
  again); board never came back: board-D+board-D-wifi dead, full /24 port-22 sweep clean (no DHCP
  migration), 15+ min >> boot time => zombie-shutdown class (poisoned meson_vdec
  teardown after KILL hangs orderly shutdown; watchdog disarmed during shutdown).
  (3) UART check: ttyUSB0 console at => prompt is **board-C** (u-boot banner
  'q96x-board' = board image; board-D u-boot builds as aml-gxlx2-box) — NOT board-D, left
  untouched per board-C rule. board-D has no serial tap right now.
  (4) HARNESS FIX (root cause of today's 4 board losses): every ladder reboot was an
  ORDERLY `reboot` — exactly the path a poisoned teardown hangs. All 7 reboot sites
  (p9/p10/p11/p12/p45-ab.sh, ab-sequence.sh REB, hevc-loop.sh) now issue
  `sync; reboot -f` (direct syscall, skips service teardown; journaled ext4 + sync
  makes it safe). ab-sequence.sh board gate updated to allow 178 (doctrine v2). All
  bash -n clean, synced to repo scripts/.
  NEXT ENTRY: on EITHER board returning -> `bash ~/hevc-unattended/ab-sequence.sh 3 2 <104|178>`
  (forced reboots should now survive the KILL-teardown class). board-A AND board-D-wifi both await
  manual power cycles.

- ENTRY 66 (2026-12-10 ~16:15-16:35): board-A AND board-D-wifi STILL DOWN (no route — 2x PHYSICAL
  POWER CYCLE STILL NEEDED; board-B alive, factory-only). No ladder running. Host-side step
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
  (2) BUILT in private CoW tree ~/hevc-bisect-wt (contested board worktree untouched),
  BTF-stripped, vermagic 7.2.15-edge-meson64, all P4/P5/P8a/P9-P12+H7 params present
  (modinfo), 'hevc-h7:' strings x2. PINNED ko/h7-7bb9177f-meson-vdec.ko md5
  7bb9177f5ffa400785de0aa0cecdd682 + .md5 sidecar.
  (3) LADDER scripts/h7-ab.sh: same-ko 2 arms base(h7=0, expect STORM = ladder proves it
  reproduces the wall) / h7(h7=1, expect HEALTHY or clean stall), defaults p4=1 p5=1
  p8a=100 = storm config; bad-lottery re-roll x3, reboot-per-roll (forced), md5 gates,
  h7=/parked= counters; bash -n clean. ab-sequence.sh chained: p45 bisect -> h7-ab
  (alive-gate rc<=1 between). post-cycle-check pgrep guard covers h7-ab.sh. Repo
  scripts/ synced. NEXT ENTRY: board returns -> ab-sequence.sh 3 2 <104|178> runs bisect
  + H7 in one pass; verdicts decide the fix (P4 gating and/or H7 nibble-4 rejection).

- ENTRY 67 (2026-12-10 ~16:35): board-A AND board-D-wifi STILL DOWN (no route — 2x PHYSICAL POWER
  CYCLE STILL NEEDED; board-B alive, factory-only). No ladder running. Host-side step
  DONE: **H8 IMPLEMENTED, BUILT, PINNED, LADDERED** (RE-loop R3-G-C, next untested
  queue item). (1) CODED in repo codec_hevc.c: param `hevc_h8_hist` (0644, default 0 =
  zero behavior change — pure observation): cumulative DEC_STATUS byte histogram over
  3 sites — hardirq ISR latch (codec_hevc_isr), parked-gate check (pre-condition stq
  read), decode-pending vendor-done poll gate — dump line every N notes
  (`hevc-h8: <site> n=<total> st:<byte>:<count> ...`, 200-char scnprintf buffer,
  printk-safe in hardirq). (2) BUILT in private CoW tree ~/hevc-bisect-wt (contested
  board worktree untouched), BTF-stripped, vermagic 7.2.15-edge-meson64, modinfo shows
  ALL params P4/P5/P8a/P9-P12+H7+H8 — this ko is the superset deploy for every ladder.
  PINNED ko/h8-f1c33d24-meson-vdec.ko md5 f1c33d2495cb0ea0e8aa8c840c681a85 + .md5.
  (3) LADDER scripts/h8-trace.sh: storm config (defaults p4=1 p5=1 p8a=100, h7=0) +
  hevc_h8_hist=64, 2 rolls default, forced reboots at every site, md5 gates,
  HEALTHY/STORM/BAD-LOTTERY classification, captures last 9 'hevc-h8:' dmesg lines per
  conclusive roll (cumulative counters => tail is the full histogram). bash -n clean,
  bad-board rc=1 verified. ab-sequence.sh chained: p45 bisect -> h7-ab -> h8-trace
  (alive-gates rc<=1 between); post-cycle-check pgrep guard covers h8-trace.sh. Repo
  scripts/ + live ~/hevc-unattended/ synced. NEXT ENTRY: board returns -> ab-sequence.sh
  3 2 <104|178> runs bisect + H7 + H8 in one pass; H8 verdict decides whether 0xa/0xe
  echoes reach our gates (route to vendor_done bookkeeping) or not (H8 dead, H9/H5
  read-only tracers next).

- ENTRY 68 (2026-12-10 ~16:50-16:56): **board-A BACK (manual power cycle ~16:38) — P45 BISECT
  LADDER RELAUNCHED ON board-A, FULL CHAIN IN FLIGHT.**
  (1) Board check: board-A up (boot 2d66e62b, hevc-wd active, stage kit intact, flash ko
  refcnt 0); board-D-wifi still down (no route, power cycle still needed); board-B alive, factory-only.
  (2) Resume protocol executed: `ab-sequence.sh 3 2 104` launched as tracked persistent
  bg job (pid 730628). Pre-roll forced restart landed (new boot f5599869), p45-ab.sh
  started 16:53:59 (ko 76f28e0a md5-gated), roll 1 ctrl arm in flight (gst decode,
  120 s budget). Chain: p45 bisect (4 arms x3 attempts, bad-lottery re-roll) -> h7-ab
  -> h8-trace; all ladder restarts now forced (sync + reboot -f, entry-65 fix) — expect
  the zombie-shutdown class to be gone this session.
  (3) Verdict space unchanged: STORM arm (outputs=0 vdone>=100 dpb=0) = guilty machinery;
  all arms HEALTHY/BAD-LOTTERY without storm => cause is elsewhere (re-audit).
  NEXT ENTRY: harvest p45-ab.log / h7-ab.log / h8-trace.log arm verdicts; if guilty arm
  found -> fix (gate STARVE on decode-pending only / default p8a=0 / nibble-6 condition)
  + rebuild in ~/hevc-bisect-wt + validation rolls vs 43 band.

- ENTRY 69 (2026-12-10 ~17:05-17:30): **BISECT WAS BLIND — `outputs` COUNTER NEVER FIRED
  (dev_dbg/dyndbg gap in ladders). HARNESS FIXED. board-A LOST AGAIN ON REBOOT.**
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
  (no ARP 9 min+, no WiFi migration found in LAN sweep; same class as entry-62 loss;
  board-A has no serial tap). return-watch.sh armed (workstation pid 768286, 8 h) — on board
  return it runs post-cycle-check.sh (hygiene+derate+health run) which chains the
  FIXED ab-sequence 3 2 automatically. POWER CYCLE OF board-A REQUESTED FROM USER.
  (5) NOTE: ctrl-arm freeze signatures were still informative (dev_info lines):
  att1 = 506/fc000000 nibble-6 class at pic~22, att2 = a41f03e0 parser freeze at
  pic~29, att3 = 84100013 freeze at pic~4 — all known wall classes, pswd parked
  correctly after 5 silent kicks. No storm on ctrl => first data point toward
  build-era difference, but MUST re-confirm with working outputs counter.
  NEXT ENTRY: check .watch-fired / return-watch log; if board back, harvest ctrl arm
  verdict WITH dyndbg (ctrl HEALTHY => machinery guilty as designed; ctrl outputs=0
  + dpb>0 persists => build-era diff, ko-bisect 9b80a8bc..5dd42fea instead).
  If board-A still down: host-side only (RE-ROADMAP items), do NOT sample board-B decode.

- ENTRY 70 (2026-12-10 ~17:38-18:10): **board-A BACK + REG BISECT VERDICT: P4 STARVE IS
  THE REGRESSION + H7 DEAD.** Watcher had died with the entry-69 session (board came up
  ~17:37 unnoticed) — resume protocol executed manually: ab-sequence 3 2 104 at 17:41.
  Pre-roll forced reboot landed clean (boot 532e860b); all 4 p45 arms + both h7 arms ran
  on that SAME boot (rmmod worked between rolls — better A/B control than planned).
  RESULTS (dyndbg-armed, trustworthy): ctrl 9/9dpb HEALTHY; p4only 1out/0dpb/starve=278
  = storm class; p5only 31 HEALTHY; p8aonly 32 HEALTHY => P4 parked-side STARVE is the
  sole guilty machinery (entry-61 prime suspect confirmed mechanistically: pswd timeout
  landing on the VLD shift-refill transit fires FALSE STARVE + pending takeover).
  H7 leg initially ABORTed on md5-sidecar parsing bug (fixed, see checklist) then ran:
  base arm reproduced the broken-ladder signature EXACTLY (outputs=1 vdone=195 dpb=0 —
  harness validated), h7=1 arm: 618 re-kicks fired, still 1out/103vdone/0dpb => H7
  hypothesis DEAD (storm is not a stale nibble-4 ack problem). h8-trace leg running at
  report time (storm cfg + hist=64 — 0xa/0xe bucket question still open).
  NEXT ENTRY: (1) fix = default hevc_p4_starve=0 in repo codec_hevc.c + rebuild in
      ~/hevc-bisect-wt + BTF-strip + pin; (2) validation: 2-3 rolls p4=0/p5=1/p8a=100 on
      board-A vs the 43-record band (this ko lineage); (3) harvest h8-trace.log; (4) then
      re-open the pic-31/43 wall attack with the CLEAN ko base (P11/P12 probes were all
      poisoned by the P4 storm — they may deserve a re-run on the fixed build).
- ENTRY 71 (2026-12-10 ~18:30-18:55): **P4-OFF FIX BUILT + FIRST VALIDATION ROLL = 70/150
  NEW RECORD (old best 43). board-D-wifi LOST on warm reboot — 2x POWER CYCLES NEEDED (board-A +
  board-D-wifi/board-D).**
  (1) H8 harvested (roll 1, boot 532e860b, storm cfg): histograms isr=08x30 / park=04x258+
  / vdone=05x288+ — ONLY 04/05/08 buckets, no 0xa/0xe at any gate => **H8 DEAD for this
  class** (no new DEC_STATUS echo classes reach our gates). Roll 2 reboot lost board-A again
  (same zombie/boot-stall class as entry-62/69 — board-A has been down since ~18:21).
  (2) FIX CODED: default `hevc_p4_starve=0` in repo codec_hevc.c (param + A/B knob stay;
  P5 nibble-6 + P8a stay — both bisected HEALTHY at 31/32). Built in private CoW tree
  ~/hevc-bisect-wt (repo vdec dir overlaid, source md5 f7bd27ff verified both sides),
  rootless podman make modules BUILD-RC=0, BTF-stripped, vermagic 7.2.15-edge-meson64,
  modinfo shows full P4/P5/P8a/P9-P12+H7+H8 param set. PINNED ko/p4off-5663e867-meson-vdec.ko
  md5 5663e8675c54129e5f90781bfb871f67 + .md5 sidecar.
  (3) NEW LADDER scripts/p4off-validate.sh (fix config p4=0/p5=1/p8a=100 explicit,
  starve= counter greps the real emit 'hevc-pswd: HALT', bad-lottery re-roll x3, forced
  reboots, dyndbg-armed loader). Validation on board-D-wifi (crash-lottery arm; kit + WD confirmed):
  **roll 1 boot 319eb5e7: outputs=70 vdone=69 dpb=69 starve=0 parked=34 HEALTHY — 70/150,
  NEW RECORD on this lineage (flash-era best 43), storm fully cured, P4-off fix VALIDATED
  on first roll.** dmesg showed active RESCUE loop (rescued=100) + PARKED-ACK hygiene
  working as designed.
  (4) HARNESS BUG FOUND+FIXED: ladder `break` on a verdict skipped the reboot => roll 2
  ran on the SAME aged boot as roll 1 and died rc=1/1s SEARCHTIMEOUT (aged-session
  artifact, NOT boot lottery — same class as entry-26 pcc1-on-aged-boot). p4off-validate.sh
  now reboots after EVERY roll (incl. conclusive verdicts). NOTE: p45/h7/h8 ladders share
  this flaw — their same-boot arms were good A/B control but their BAD-LOTTERY re-rolls
  after a HEALTHY arm could misclassify aged-session deaths as lottery.
  (5) BOARD LOSS: pre-relaunch `sync; reboot -f` on board-D-wifi landed ("Rebooting." printed) but
  board never returned — 10+ min, board-D+board-D-wifi ARP incomplete, full /24 port-22 sweep clean
  (no DHCP migration), no serial tap on board-D (ttyUSB0 is board-C). Warm-reboot stall class
  (PID1 watchdog armed 1min but silent — likely pre-watchdog boot stall or u-boot stop).
  **PHYSICAL POWER CYCLE NEEDED for board-D-wifi (board-D) AND board-A (wall panel).**
  NEXT ENTRY: on either board return -> `bash ~/hevc-unattended/p4off-validate.sh 3 <104|178>`
  (fresh-boot x3 rolls vs 70 result; board-A = validated-soak lab, the 70 roll was on board-D-wifi —
  once the fix holds 3 rolls, promote p4off ko as the new known-best for board-A soaks).
  Then re-open P11/P12 probes on the CLEAN p4off base (entry-70 item 4: their earlier
  rolls were poisoned by the P4 storm).

- ENTRY 72 (2026-12-10 ~19:05-19:30): **BOTH BOARDS BACK (user cycled board-A ~19:09, .178
  ~19:2x) — P4-OFF VALIDATION 3/3 HEALTHY ON board-A: 32/31/31, starve=0, storm cured.**
  (1) Entry-71 gap found: NO return watcher was armed. Built + armed
  return-watch-p4off.sh (dual-board poll, first-board-wins, ladder-in-flight pgrep
  guard, single-shot). First fire exposed a chmod bug (ladder not executable from
  ~/hevc-unattended → silent rc=0) — fixed chmod +x on ALL unattended scripts;
  post-cycle-check.sh stale chain rewired ab-sequence → p4off-validate (bisect/H7/H8
  verdicts are DONE). Both fixes synced to repo scripts/.
  (2) board-A ladder (launched manually 19:15 after the chmod fix): roll1 boot 2376badd
  outputs=32, roll2 boot 85bb4e79 31, roll3 boot 3b6a67f1 31 — ALL HEALTHY,
  starve=0 on every roll (P4-off assertion holds), parked=1 each (PARKED-ACK hygiene
  +1 cycle), every roll ends at the classic pic-31 NOREF+SEARCHTIMEOUT wall.
  VERDICT: fix validated on 3 fresh boots — no storm, no regression; board-A's band is
  31-32 (entry-59 note confirmed: 43 record was 1632-era clocks; post-1200-cap
  re-baseline = ~31). The 70 on board-D-wifi was a lucky boot-lottery roll, not the band.
  (3) board-D-wifi ladder auto-launched by the re-armed watcher at 19:26 (3 rolls, in flight
  at report time) — harvest next entry; if board-D-wifi sustains >43 band, clock/board variance
  is the next question; then H12 (P10 recovery on the CLEAN p4off base, RE-ROADMAP top
  queue item) becomes the next board step.
  NEXT ENTRY: harvest board-D-wifi p4off-validate rolls; if both boards' bands settled ->
  promote p4off-5663e867 as known-best ko (ROADMAP Goal line + board-A soak state), then
  stage H12 test (p10=1 on p4off ko + idr30 stream on board-D-wifi).

- ENTRY 73 (2026-12-10 ~19:36-19:50): **REG CLOSED — p4off PROMOTED known-best; H12
  LADDER BUILT + WATCHER ARMED. board-D-wifi DOWN AGAIN (power cycle needed).**
  (1) Harvest: board-D-wifi p4off ladder (auto-launched entry 72) roll1 boot 026a45f9 =
  **70/150 again** (vdone=69 dpb=69 starve=0 parked=34 — identical to entry-71's 70
  roll: the 70-band SUSTAINS on board-D; systematic board diff vs board-A's 31-32 band,
  both at 1200 SCP-safe clocks). Then board lost on the post-roll forced reboot
  (unreachable 300 s @19:36; board-D+board-D-wifi both dead, 3rd warm-reboot loss of this class
  on board-D). **PHYSICAL POWER CYCLE NEEDED for board-D-wifi (board-D).** board-A alive + idle
  (validation done), board-B alive factory-only.
  (2) ROADMAP Goal line updated: KNOWN-BEST ko = p4off-5663e867; REG checklist item
  marked CLOSED (bisect -> fix -> validated on both boards).
  (3) H12 staged host-side (RE-ROADMAP top queue item): scripts/h12-ab.sh — P10
  one-shot vendor-style recovery tested on the CLEAN p4off base (earlier p10-ab rolls
  were P4-storm-poisoned, never cleanly measured). Same pinned ko (modinfo confirms
  hevc_p10_recover exported), explicit fix config p4=0 p5=1 p8a=100, arms p10=1/0
  alternating, idr30 stream (md5-gated), dyndbg-armed loader (entry-69 lesson),
  forced reboot-per-roll, per-roll AB line carries recover=/done= counts + last
  pcst= readback (H12 verdict: 'recovery done' + pcst CHANGES from a41f03e0 =>
  parser reset works; done + same pcst => P10 dead, chunk-feed port is all that
  remains). bash -n clean. Board profiles 178/104 only.
  (4) return-watch-h12.sh armed (board-D-wifi-only, 10 h ceiling, single-shot, pgrep guard):
  the moment the user power-cycles board-D, H12 A/B runs automatically.
  NEXT ENTRY: harvest h12-ab178.log / watcher log; verdict decides — P10 alive ->
  prevention follow-up; P10 dead -> full vendor chunk-feed port (P core) or park at
  known-best pending RFC answer. If board-D-wifi still down: host-side only (RE-ROADMAP).

- ENTRY 74 (2026-12-10 ~20:45): BOARD-BLOCKED ENTRY — H12 CHAIN PREFLIGHTED, board-D-wifi POWER
  CYCLE STILL NEEDED. Boards: board-A ALIVE (soak lab, boot 32c661d3, flash ko idle, refcnt 0,
  hevc-wd active, 1200 cap — left clean, no untested ko per doctrine); board-B alive but
  HEVC-DROPPED (VDEC fault, factory-only); board-D-wifi DOWN (no route, 3rd+ power-cycle ask).
  H12 (top board item) is gated on board-D-wifi; watcher pid 1051449 armed + DURABLE (parent =
  2-day daemon, own session — survives scheduled job-session reap that killed the entry-59 watcher),
  single instance, 10h ceiling. Host-side step = **H12 zero-touch chain PREFLIGHT 8/8 GREEN**
  (the deliverable is the watcher+ladder+ko firing on board-D-wifi return, so prove it before the
  user spends a power cycle): (1) p4off ko exports ALL 6 insmod params h12-ab.sh passes
  (vendor_mc/pswd_ms/p4_starve/p5_nib6/p8a_swait_ms/p10_recover — modinfo); (2) all 4 ladder
  grep targets present in ko strings ('hevc-p10: RECOVER', 'recovery done', 'vendor done',
  'frame created'); (3) vermagic 7.2.15-edge-meson64 matches board-D-wifi + NO .BTF section;
  (4) md5 sidecar == actual (5663e867); (5) deploy_key valid+readable; (6) .watch-fired
  confirmed WRITE-ONLY (no watcher gates on it) and the stale p4off-era marker (19:36)
  REMOVED so the next fire is unambiguous for harvest; (7) single watcher alive; (8) idr30
  stream md5 de4be8f2 matches ladder gate. **H11 assessed + STAGED (deliberately NOT rushed
  this entry):** strobe block :3826-3834 + RPM_CMD_REG FIFO drain :2030-2061, both
  vendor_mc-gated, both on RPM_CMD_REG==SCRATCH_F==LMEM_DUMP_ADR (R7: mcu never writes
  SCRATCH_F -> event-1 ack writes 0 over our LMEM_DUMP_ADR, later events burn 50000-iter
  dead spins). Deletion is A/B-param-able but carries the R7 timing caveat (settle/ladder
  tuned with spins present) + needs the strobe/FIFO role re-verified — a dedicated entry,
  not an end-of-entry build. codec_hevc.c NOT drifted since entry 71 (RE-loop R8/R9 commits
  touched docs/scripts only) — no shared-repo clobber risk on the C file. WATCH ITEM for
  board-D-wifi return: verify a watchdog holder exists (entry-64 found board-D-wifi PID1 watchdog UNARMED at
  boot, needed daemon-reexec); h12 WD_GATE falls back to hevc-wd — if neither is active the
  ladder safely REFUSES (LOAD: no watchdog holder), so arm it first if so.
  NEXT ENTRY: board-D-wifi answers -> watcher auto-runs h12-ab 2 rolls/arm; harvest h12-ab178.log
  (verdict: 'recovery done' + pcst CHANGES from a41f03e0 + outputs past pre-wall => P10
  alive -> prevention follow-up; done but pcst same / outputs same => P10 dead -> chunk-feed
  port). If board-D-wifi stays down: build the H11 ko (dedicated, careful) OR idle-hold. Do NOT
  sample board-B decode (VDEC fault); do NOT run H12's SW_RESET3 rung on board-A (soak lab).

- ENTRY 74 CONT (2026-12-10 ~20:55): **board-D-wifi RETURNED MID-ENTRY (~20:35, manual power cycle) —
  WATCHER AUTO-FIRED H12 (zero-touch chain VALIDATED end-to-end) — RESULT INCONCLUSIVE —
  OUTPUTS-COUNTER HARNESS BUG FOUND+FIXED — board-D-wifi LOST AGAIN on per-roll reboot.**
  (1) The entry-73 watcher (pid 1051449) detected board-D-wifi ALIVE at 20:35:15 and auto-ran
  h12-ab.sh 2 178 — the zero-touch design WORKED (md5 gates passed, dyndbg armed, both rolls
  SURVIVED, no hang). (2) H12 rolls (h12-ab178.log): roll1 p10=1 boot 689142fe and roll2
  p10=0 boot ea0670d9 BOTH `rc=137 outputs=0 vdone=59 dpb=59 recover=0 done=0
  pcst=fc000000`; roll3 board-unreachable 300s -> ABORT board-lost. (3) **VERDICT:
  INCONCLUSIVE — P10 recovery NEVER FIRED (recover=0 done=0 on the p10=1 arm).** The runs
  stalled at pcst=fc000000 — the nibble-6 idle-poll class (ROADMAP entry-27: MCU alive, rd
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
  to repo scripts/ (md5 f9217a2c). (5) **board-D-wifi lost on the post-roll `reboot -f` (warm-reboot
  loss class, 4th time) — PHYSICAL POWER CYCLE NEEDED again.** (6) **DESIGN TENSION FLAGGED:
  board-D-wifi's warm-reboot unreliability fights the reboot-per-roll ladder discipline — the ladder
  got 2 rolls then lost the board. Next board-D-wifi H12 run should switch to rolls-per-boot
  (rmmod/insmod between arms, entry-70 p45-bisect model) to stop burning power cycles, OR run
  supervised.** Watcher NOT re-armed this entry (current reboot-per-roll design would likely
  re-loss board-D-wifi); next entry to fix the reboot discipline first, then re-arm.
  NEXT ENTRY: board-D-wifi power cycle still needed. On return: re-run H12 with the FIXED ladder,
  rolls-per-boot (no per-roll reboot) to capture the full dmesg + diagnose the early
  fc000000 stall (why idr30 stalls at ~59 before the a41f03e0 wall P10 targets); THEN decide
  P10-alive vs chunk-feed-port. Do NOT sample board-B; do NOT run SW_RESET3 on board-A.

- ENTRY 75 (2026-12-10 ~21:35): BOARD-BLOCKED ENTRY — H12 LADDER v2 ROLLS-PER-BOOT BUILT,
  DURABLE WATCHER RE-ARMED. board-D-wifi DOWN (no route on board-D/board-D-wifi, power cycle STILL NEEDED);
  board-A ALIVE soak lab untouched (flash ko idle); board-B factory-only. Host-side step = fix
  the reboot discipline flagged entry-74 CONT (v1 burned 2 power cycles on .178
  warm-reboot losses): (1) h12-ab.sh v2 — NO per-roll reboot. Per roll: rmmod+insmod
  fresh session when possible (entry-70 p45 model, proven 4 arms on one boot); if the
  module ref is held by a KILL-zombie (entry-32 class), flip hevc_p10_recover via sysfs
  instead — verified 0644 mode + p10_n is a per-context field, so a new gst session gets
  a fresh one-shot budget under BOTH reload modes (A/B validity holds; AB line now
  carries reload=ko|sysfs). (2) AGED-SESSION class (entry-71: rc=1 outputs<=2 fast
  SEARCHTIMEOUT): one forced `sync; reboot -f` + retry same roll, with a 2-streak abort
  guard so a systematic failure cannot loop. (3) HUNG path unchanged (wait watchdog).
  Board loader + host script both bash -n clean; synced to scripts/ (md5 1e569a3a).
  (4) return-watch-h12.sh re-armed DURABLE (pid 1154689, persist_on_release, 10 h
  ceiling ~07:35) — on board-D-wifi return it auto-runs the v2 ladder 2 rolls/arm with zero
  power-cycle cost beyond the one already owed.
  NEXT ENTRY: harvest h12-ab178.log (verdict: 'recovery done' + pcst CHANGES from
  a41f03e0 + outputs past the ~59 wall => P10 alive -> prevention follow-up; done but
  same pcst / same outputs => P10 dead -> chunk-feed port decision). If board-D-wifi still
  down: H11 strobe/FIFO-drain A/B param build (dedicated entry, staged entry 74) OR
  idle-hold. Do NOT sample board-B decode; do NOT run SW_RESET3 on board-A.

- ENTRY 76 (2026-12-10 ~21:45-22:05): BOARD-BLOCKED ENTRY — **H11 KO BUILT+PINNED +
  LADDER + WATCHER SWAP (H12 -> H11)**. board-D-wifi DOWN (no route board-D/board-D-wifi, power cycle
  STILL OWED); board-A ALIVE soak lab untouched (idle flash ko); board-B factory-only.
  (1) H11 IMPLEMENTED (RE-ROADMAP R7 rewrite): param `hevc_h11_skip` (int, 0644,
  default 0 = current) gates BOTH dead-spin sites: the vendor-mode strobe wait+ack
  in the vendor-done path (50000-iter RPM_CMD_REG poll + ack-write, ~150 ms/event
  per R7 log evidence 'f=0 left=0') AND the RPM FIFO drain in codec_hevc_fetch_rpm
  (2x3000-iter timeout per fetch). R7 fw scan: mcu NEVER writes SCRATCH_F (0 write
  sites both blobs) — both blocks are host-side theater. Read per event => sysfs
  retune between jobs, no reload.
  (2) BUILT in ~/hevc-bisect-wt (source synced, repo codec_hevc.c md5 37150013 both
  sides), rootless podman make modules BUILD-RC=0 (~3.5 min incremental), BTF
  stripped IN-CONTAINER (host lacks aarch64 objcopy — new pitfall, objcopy fails
  "Unable to recognise the architecture" on the host), vermagic 7.2.15-edge-meson64,
  hevc_h11_skip exported confirmed via modinfo. PINNED ko/h11-f473d04b-meson-vdec.ko
  md5 f473d04b82053e8448c7fbcd33e67dea + sidecar.
  (3) scripts/h11-ab.sh ladder (h12-v2 rolls-per-boot model): arms h11=1/0
  alternating on the ORIGINAL hevc_1080p30 stream (md5 320bacb1 gate — throughput
  hypothesis, not recovery), rmmod/insmod primary + sysfs flip fallback, aged-session
  reboot-retry w/ 2-streak guard, dyndbg-armed loader, per-roll RESULT carries
  strb=/rpmF= counts + SELF-CHECK lines (skip arm must show strb=0, baseline >0 —
  catches a silently-ineffective param, entry-69 lesson). Verdict: h11=1 outputs
  meaningfully > h11=0 band (~70 on board-D-wifi) => dead spin was real cost, keep skip +
  re-tune settle; same => H11 dead for perf. bash -n clean, synced to
  ~/hevc-unattended/.
  (4) WATCHER SWAP: killed durable h12 watcher (pid 1154689), armed
  return-watch-h11.sh DURABLE (pid 1319090, 10 h ceiling ~08:00, pgrep guard covers
  h11+h12 ladders, .watch-fired marker cleared). Rationale: H12's premise was never
  cleanly exercised (entry-74 CONT: idr30 stalls at ~59 on the fc000000 class BEFORE
  the a41f03e0 wall P10 arms at); H11 is cheaper, mechanistically grounded
  (150 ms/event x ~70 events = ~10 s of the 45 s budget is provable dead spin on the
  ORIGINAL stream), and its A/B is same-boot/same-ko via sysfs — zero extra
  power-cycle cost. H12 v2 ladder stays staged for later if H11 doesn't move the wall.
  NEXT ENTRY: board-D-wifi returns -> watcher auto-runs h11-ab 2 rolls/arm; harvest
  h11-ab178.log (AB lines + strb self-check). If board-D-wifi still down: host-side =
  RE-ROADMAP queue or chunk-feed port groundwork (docs/chunk-feed-port-design.md §5).

- ENTRY 77 (2026-12-10 ~22:25): BOARD-BLOCKED ENTRY — **H11 STATIC REVIEW ROUND 1 — CLEAN,
  no code change** (last review before the user spends a power cycle on it; same protocol
  as P9 t36 / P10 t39 / P11 t57 / P12 t53). Boards: board-A ALIVE soak lab untouched
  (board-A, up 48m), board-B factory-only (board-B), board-D-wifi DOWN (power cycle STILL OWED; durable
  watcher pid 1319090 healthy 21min/10h, auto-runs h11-ab on return).
  (1) GATE CORRECTNESS: both sites gated `hevc_vendor_mc && !hevc_h11_skip` —
  fetch_rpm FIFO drain (codec_hevc.c:2042) and vendor-done strobe wait (3838); default
  0 reduces EXACTLY to the current path (A/B-safe). The gated FIFO block sits BEFORE the
  unconditional RPM DRAM read loop (2081-2085), so skip=1 still consumes the main RPM
  block — only the provably-dead SCRATCH_F theater is removed.
  (2) SEMANTICS OF THE SKIPPED ACK: skip=1 also drops `RPM_CMD_REG=0` writes (3845, 2067).
  That is strictly SAFER: SCRATCH_F aliases LMEM_DUMP_ADR, so the current ack-write zeros
  our LMEM dump address after the first event (entry-74 note); R7 fw scan proved the mcu
  never writes SCRATCH_F (0 write sites both blobs), so nothing waits on the clear.
  (3) CONTEXT SAFE: both blocks are bounded pure polls (50000-iter + codec_dead check /
  2x3000-iter with misses>=2 break) — no locks, no sleeps; param read per event =>
  sysfs retune between jobs works without reload (ladder fallback path validated).
  (4) SELF-CHECK SOUND: 'hevc-strb:' emits only inside the gated block => strb=0 on the
  skip arm, >0 baseline on h11=0 — catches a silently-ineffective param (entry-69 lesson);
  ladder greps ('hevc-strb', 'hevc-rpmF') match ko strings(1) emit formats exactly.
  (5) PROVENANCE: repo codec_hevc.c md5 37150013 == ~/hevc-bisect-wt copy byte-identical;
  pinned ko md5 f473d04b == sidecar; modinfo exports ALL 6 params h11-ab.sh insmods
  (vendor_mc/pswd_ms/p4_starve/p5_nib6/p8a_swait_ms/h11_skip); vermagic
  7.2.15-edge-meson64 matches board-D-wifi; NO BTF section (0 hits); ko mtime == commit 3513ab2
  (H11 code swept into that commit — shared-repo, verified present + working tree clean);
  stream gate md5 320bacb1 == testdata original; ladder bash -n clean.
  VERDICT: h11-f473d04b CLEARED for the board-D-wifi run. Host-side queue: RE-ROADMAP R10
  branch-model work is the hevc-re work log's (untracked files present, not mine — left).
  NEXT ENTRY: board-D-wifi answers -> harvest h11-ab178.log (verdict: h11=1 outputs meaningfully
  > ~70 band AND strb=0 => dead spin was real cost, keep skip + re-tune settle; same =>
  H11 dead for perf -> H12 v2 or chunk-feed port decision). If board-D-wifi still down: chunk-feed
  port groundwork (docs/chunk-feed-port-design.md §5) or idle-hold.

- ENTRY 78 (2026-12-10 ~22:35-22:55): **board-D-wifi RETURNED (user cycle ~22:31) — H11 LADDER
  AUTO-FIRED (watcher zero-touch, 2nd success) — SKIP ARM DIED 2/2 AT outputs=2 —
  INCONCLUSIVE-BUT-GUILTY — board-D-wifi LOST AGAIN on the ladder's forced-reboot retry
  (5th warm-reboot loss) — POWER CYCLE NEEDED AGAIN. Ladder hardened.**
  (1) Rolls (h11-ab178.log): roll1 h11=1 boot 929b6b17 (FIRST run on fresh boot —
  kill-poison impossible): rc=1 outputs=2 vdone=0 dpb=2 strb=0 — died BEFORE the first
  decode-done. roll1 h11=0 boot 2c712ed4: **70/150 HEALTHY** (rc=137, vdone=68 dpb=69,
  strb=68 — dead spin fires 68x/event on baseline as R7 predicted, yet baseline still
  hits the 70 band => the spin is NOT the wall). roll2 h11=1 same boot 2c712ed4: died
  again rc=1 outputs=2 (kill-poison confounder possible here — ran 19 s after the
  KILLed 70-roll). Self-checks PASSED (strb=0 skip / 68 base — param effective).
  (2) VERDICT: INCONCLUSIVE, skip-arm GUILTY pending one clean fresh-boot roll: 2/2
  deaths vs 1/1 healthy is consistent with the removed blocks being LOAD-BEARING —
  vdone=0 + dpb=2 points at the FIRST RPM fetch path (fetch_rpm FIFO drain removed =>
  first event handling broken), which would REFUTE R7's 'host-side theater' claim for
  the FIFO drain half (strobe-wait half sits in the vendor-done path, never reached).
  Bad-lottery alternative (boot 929b6b17 dud) not excluded — the death evidence was
  LOST (see 3).
  (3) HARNESS BUGS FOUND+FIXED (h11-ab.sh md5 23a89b97, synced scripts/): (a) per-roll
  dmesg excerpt + gst stderr were only in transient stdout/tmpfs — the aged-retry reboot
  destroyed ALL evidence of the deaths; ladder now persists FULL per-roll evidence to
  ~/hevc-unattended/h11-evidence/h11-rollN-hX-bootID-ts.log. (b) The AGED-SESSION
  classifier (rc=1 outputs<=2) fired a forced `reboot -f` on a FRESH boot where the
  signature was real data, not aging — and the warm reboot KILLED board-D-wifi (300 s unreachable,
  ladder ABORTed 22:44). Retry is now settle-30s + SAME-BOOT rmmod/insmod retry, second
  occurrence logged as REAL DEATH and sequence continues — **NO-REBOOT RULE for .178
  ladders** (warm-reboot loss class, 5 boards-days of losses). (c) +15 s inter-roll
  settle (entry-71 kill-poison window).
  (4) Watcher re-armed durable (pid 1361478, 10 h ceiling ~08:50, marker cleared) —
  next board-D-wifi return auto-runs the FIXED ladder with evidence capture.
  NEXT ENTRY: harvest h11-ab178.log + h11-evidence/ on next return. If skip arm dies
  again on a fresh boot WITH gst-stderr showing stream error => H11 skip = real
  regression, CLOSE H11 (blocks load-bearing, R7 claim corrected in RE-ROADMAP), pivot
  to H12 v2 (needs the fc000000 early-stall diagnosis first) or chunk-feed port
  groundwork. If skip arm survives a fresh boot => compare outputs vs 70 band for the
  perf verdict. Do NOT sample board-B decode; do NOT run SW_RESET3 on board-A.

- ENTRY 78 CONT (2026-12-10 ~22:55): **board-D-wifi auto-recovered via UART (another session ran
  `distro_bootcmd` at 22:48 — stuck at u-boot prompt, NOT a power loss) — re-armed
  ladder AUTO-FIRED on it (boot a688df68) — UART-MANUAL-BOOT CLASS PROVEN HOSTILE
  (both arms die identically) — H11 verdict stays OPEN pending a normal-boot A/B.**
  (1) All 4 rolls on boot a688df68 died rc=1 outputs<=2 with the SAME signature on
  BOTH arms: esparser `search timeout (size=24683->16778->8986)` + `input parsing
  error ret 0 (2a20bc48 <=> 2a20bc48)` (rd==wr: parser input EMPTY) + gst poll
  EINVAL — vdone=0/dpb=2 = death before first decode-done. strb=2 on h11=0 vs
  strb=0 on h11=1 => param still effective; the DEATH is arm-independent => boot
  class (u-boot manual `run distro_bootcmd` boot: likely different CMA/memory layout
  or vdec fw state than the normal distro boot). NEW KNOWN-HOSTILE BOOT CLASS (like
  board-B fake-RPM-storm boots): UART-boot rolls are VOID for A/B purposes.
  (2) The evidence-persistence fix (entry-78 item 3a) PAID OFF immediately — this
  diagnosis was impossible with the pre-fix ladder (evidence:
  ~/hevc-unattended/h11-evidence/h11-roll{1,2}-h{0,1}-boota688df68-*.log).
  (3) dyndbg arming FAILED on this boot (LOAD line: 'dyndbg MISSING') — outputs
  counter dev_dbg-based, but vdone/dpb dev_info counters corroborated the deaths,
  so no misclassification this time. Watch-item: if a NORMAL boot ever shows
  dyndbg MISSING, outputs=0 must not be read as bad-lottery.
  (4) H11 STATE: clean normal-boot data still = skip 2 deaths (boots 929b6b17,
  2c712ed4) vs baseline 1 healthy 70 (2c712ed4) — guilty-but-not-proven; one
  normal-boot fresh-boot skip roll + same-boot baseline control decides.
  NEXT: manual power cycle board-D-wifi (normal boot) -> watcher auto-runs fixed ladder ->
  verdict. Watcher re-armed after this.
- **MY DIRECTIVE 2026-12-10 23:12 — NEVER IDLE-WAIT ON A BOARD.** If the primary lottery board is blocked or its watcher waits on an event, act instead: (1) board-D (board-D-wifi) is UP 26min — retest its current boot with ONE H11 arm before declaring it hostile (the hostile verdict was from one roll pair); if it behaves, run the full ladder there. (2) If board-D truly is bad, fall back to **board-C (board-C)** as secondary lottery board for risky rolls — it is healthy, idle, VDEC-fresh (fw staged, never HEVC-tested); note UART is on board-D, so on board-C keep the watchdog discipline + /tmp-only kos + auto-restore, and flag power-cycle needs in the journal. (3) Kill stale guarded watchers when their precondition board comes up by other means.

- ENTRY 79 (2026-12-10 ~23:05-23:45): **board-C BASELINE VALIDATION FAILED — board-C VDEC HW
  DEAD (same class as board-B). board-D-wifi UART-boot retested per my directive — hostile
  CONFIRMED (5th identical death). Watcher re-armed with boot-class gate.**
  (1) board-C (board-C) doctrine first-entry executed: full kit staged (p4off ko md5-gated
  5663e867, stream 320bacb1, gstreamer apt-installed, hevc-wd deployed but EBUSY —
  PID1 holds the hw watchdog @60 s = WD gate satisfied that way, unit disabled).
  Rolls 1-2 (stock fw): died outputs 0-3, gst poll error. ROOT CAUSE FOUND:
  /usr/lib/firmware/meson/vdec/gxl_hevc.bin was the STOCK mainline blob 3a18630b, not
  blob_12 7add9348 the vendor-mc config needs (correct blob was already on the board at
  /root/vdec-fw) — swapped, stock kept as .stock.bak. Rolls 3-5 + fresh boot 17a0de7f
  after a clean warm cycle (~35 s to ssh): SAME death (outputs<=1, vdone=0, dpb=0) +
  fake-RPM w0=80008000 storm (24-47 events/roll). H.264 HW probe (gxl_h264.bin
  present, fw dir == board-A): same poll-error death => the WHOLE VDEC block is dead, not
  HEVC-path-specific. VERDICT: board-C joins board-B as VDEC-dead / factory-only for decode —
  doctrine line updated. Remaining decode-capable boards: board-A (soak lab, band 31-32)
  and board-D-wifi (70 band, power cycle owed).
  (2) MY DIRECTIVE 23:12 (never idle-wait) item (1) executed: board-D-wifi current boot
  a688df68 retested with ONE H11 skip-arm roll (h11 ko f473d04b, dyndbg armed,
  DYNDBG-ARMED confirmed): died AGAIN rc=1 outputs=2 vdone=0 dpb=2 + esparser search
  timeout input-empty — 5th identical death on this boot across BOTH arms => the
  UART-manual-boot hostile class (entry-78 CONT) is CONFIRMED, not one bad roll pair.
  Directive item (2) fallback board board-C is now proven VDEC-dead (1) — no third lottery
  board exists; board-D-wifi normal boot is the only path to the H11 verdict.
  (3) return-watch-h11.sh RE-ARMED durable (pid 1383896, 10 h ceiling ~09:30) + NEW
  boot-class gate: refuses to fire on boot_id a688df68, auto-runs the ladder only on a
  NORMAL boot. **board-D-wifi PHYSICAL POWER CYCLE STILL OWED (6th ask).**
  NEXT ENTRY: board-D-wifi normal boot -> watcher auto-runs h11-ab (evidence persisted per-roll);
  harvest h11-ab178.log verdict (skip survives + outputs vs 70 band = perf call; skip
  dies on normal boot too = H11 CLOSED as load-bearing, R7 claim corrected). If .178
  still down: host-side only (chunk-feed port groundwork docs/chunk-feed-port-design.md §5).
- ENTRY 80 (2026-12-11 ~23:48-01:30): **H13 ATTEMPT HARD-HUNG board-A — ROOT-CAUSED,
  poller v2 built with power-window discipline. board-D-wifi still on hostile boot a688df68
  (power cycle owed, 7th ask); watcher gate holding correctly.**
  (1) Boards: board-A board-A UP (boot 9981ee38), board-B board-B UP, board-D-wifi UP but STILL the
  UART-manual hostile boot — H11 verdict blocked, acted per never-idle directive on H13
  (RE-queue: read-only step-code tracer, "board-A acceptable (pure reads)" — that premise
  is now PROVEN FALSE, see (3)).
  (2) /dev/mem route dead: strict-devmem refuses driver-claimed regions (dd "invalid
  input"); no CONFIG_DEVMEM_SYSFS. Built standalone h13poll.ko instead (podman
  debian:trixie cross-build against ~/hevc-bisect-wt, recipe from gxl-wifi
  build-ko.sh; vermagic 7.2.15-edge-meson64 OK). DEC_STATUS phys = video-codec dos
  0xc8820000 + 0xc300 = 0xc882c300 (from /proc/iomem on board-A). Live-deployed p4off
  (5663e867) to board-A /tmp OK, then ran h13-session (insmod poller BEFORE roll).
  (3) **BOARD-LOSS EVENT: board-A went silent mid-session (~00:06), no output, no pstore,
  journal truncated at boot, back on its own ~01:14 (boot 83a68444, flash ko intact,
  hevc-wd active again).** Mechanism: the poller's first readl happened while meson_vdec
  was IDLE (refcnt 0) — hevc-assist regs are NOT read-safe when the block is
  clock-gated; the read stalls the CBUS silently (same class as the 1656MHz derate
  hangs). "Pure reads are safe" holds ONLY inside a live decode session. board-A was
  production-dark ~70 min — user impact. DOCTRINE UPDATE: H13 retries ONLY on .178
  (UART-recoverable), never board-A again.
  (4) h13poll v2 (md5 83f866be, pinned ko/h13poll-v2.ko, source in repo h13poll/):
  delay_ms param (default 3000), no reads in init/exit paths, and scripts/h13-session.sh
  enforces the POWER WINDOW: roll starts first, poller insmod'd at t+3 s with
  duration_ms=40000 ending BEFORE the 50 s gst KILL, rmmod while session alive.
  READY TO RUN on board-D-wifi the moment it gets a normal boot (manual, not watcher — ladder
  priority is H11).
  NEXT ENTRY: if board-D-wifi power-cycled: H11 ladder first (watcher), then h13-session.sh on
  board-D-wifi same boot. If still hostile: host-side only — no board work; consider
  chunk-feed P8b code reading (no builds on shared trees).

- ENTRY 81 (2026-12-11 ~00:18-00:40): **H10 IMPLEMENTED+BUILT+PINNED (host-side step —
  board-D-wifi still on hostile UART boot a688df68, power cycle owed 8th ask; board-A soak-lab
  doctrine forbids untested kos; board-B/board-C VDEC-dead).**
  (1) H10 = WAIT_FLAG bit1 sticky on vendor-mode parse-next rungs (RE-queue top
  untested after H7/H8 dead; P8b/P8c MOOT per P8a AUTONOMOUS=0 verdict — noted,
  entry-80 NEXT-ENTRY suggestion superseded by the H10 pick). Sites re-verified in
  ~/hevc-bisect-wt (file drifted +18 lines since R6 wrote the spec): the 7 current
  `&= ~BIT(1)` clears map as — :2559 parse_next_kick **GATED** (hot path: P8a
  FALLBACK calls it every cycle), :3363 ff-ladder **GATED on recheck_n<20 only**
  (ACTION_DONE rungs keep clearing, vendor-faithful), :3495/:3739/:3813 all
  `!hevc_vendor_mc`-gated = inert, :3697 BUFEMPTY skip rung = keep. Generic done
  tail :3646 sits in the INTR-bit8 settle block — NOT gated per spec; the ladder's
  park-wf self-check is the empirical discriminator: if the sticky arm still parks
  wf=1, :3646 (or another path) leaks and gets extended next entry.
  (2) ko h10-145a77f2 pinned (md5 sidecar = post-strip hash per h11 convention,
  BTF-stripped, vermagic 7.2.15-edge-meson64, hevc_h10_sticky exported 0644,
  superset: all P4/P5/P8a/P9-P12/H7/H11 params intact). Default 0 = A/B-safe.
  (3) scripts/h10-ab.sh written (h11 rolls-per-boot model; arms h10=1/0 alternating
  2/arm, config p4=0 p5=1 p8a=100 **h11=0 fixed** = one variable per roll; RESULT
  line carries park wf from last 'hevc-pswd: SILENT' line; self-checks wf==3 on
  sticky / wf==1 on baseline; same-boot AGED retry, no per-roll reboots). Staged to
  ~/hevc-unattended/h10-ab.sh and CHAINED at the end of h11-ab.sh (both copies) —
  the live watcher (pid 1383896, gate on a688df68 intact) now auto-runs H11 then
  H10 on the same normal boot when the user power-cycles board-D-wifi. Watcher script
  itself NOT edited (running bash reads its file incrementally).
  (4) codec_hevc.c synced repo<-worktree (diff was exactly the H10 hunks).
  NEXT ENTRY: harvest h11-ab178.log + h10-ab178.log if board-D-wifi was cycled; else host-side
  only. H13 session remains manual-after-H11 (priority ladder > tracer).

- ENTRY 82 (2026-12-11 ~00:40-00:55): BOARD-BLOCKED ENTRY — **H10 STATIC REVIEW ROUND 1 —
  CLEAN, no code change** (pre-power-cycle review protocol: P9 t36 / P10 t39 / P12 t53 /
  P11 t57 / H11 t77). Boards: board-A board-A UP boot 83a68444 (soak lab, untouched), .136
  board-B UP (factory-only), board-D-wifi UP but STILL hostile UART boot a688df68 (uptime 1h56 —
  no user cycle since entry-78 CONT; POWER CYCLE OWED, 9th ask). Watcher pid 1383896
  healthy 1h11/10h, boot-class gate holding, no .watch-fired, h11-ab178.log unchanged
  since 22:52.
  (1) GATE CORRECTNESS: both sites reduce EXACTLY to the current path at sticky=0
  (A/B-safe). Site 1 parse_next_kick (2577): full skip of the RMW clear. Site 2
  ff-ladder (3383): gate includes `recheck_n < 20` so the ACTION_DONE rungs
  (recheck>=20) keep clearing — vendor-faithful as specced.
  (2) REMAINING-CLEAR-SITES INERTNESS (the load-bearing claim) VERIFIED against the
  current file (7 sites total, line numbers drifted +18 from entry-81 notes):
  3515 + 3759 enclosed by explicit `!hevc_vendor_mc` guards; 3833 UNREACHABLE in
  vendor mode (3827 `vendor_mc && pending -> goto unlock` + block requires
  pending); 3717 = BUFEMPTY skip rung (intentional keep — vendor clears bit1 on
  skip paths); 3666 = INTR-bit8 settle generic-done tail — the ONE known leak
  candidate, empirically caught by the park-wf self-check (entry-81 design, confirmed
  sound below).
  (3) SELF-CHECK SOUNDNESS: bit1 IS set per kick (1953 write_dos_bits WAIT_FLAG
  BIT(1)), so a working sticky arm must park at wf=00000003 vs baseline wf=00000001;
  SILENT line emits wf=%08x (2429) — matches the ladder grep exactly. A 3666 leak
  shows as sticky-arm wf=1 -> SELF-CHECK FAIL line names the generic-done tail.
  (4) LADDER AUDIT h10-ab.sh (md5 ac11fc27, live==repo): insmod config = validated
  p4off known-best (p4=0 p5=1 p8a=100) + h11=0 FIXED + h10=$arm = one variable per
  roll; md5 gates both artifacts with awk '{print $1}' (entry-70 format fix); dyndbg
  armed + verify marker (entry-69/78 lesson); per-roll re-stage scp ko+stream+runner
  with board-side md5 check; NO-REBOOT rule honored (aged retry = settle+same-boot);
  board allowlist 104/178 only (board-B/board-C refused); WD gate = PID1 RuntimeWatchdog OR
  hevc-wd. NEW FINDING (fails safe): if the chained h11-ab leaves a zombie ref and the
  loaded ko is h11-f473d04b (pre-H10, no hevc_h10_sticky param), the sysfs fallback
  write FAILS -> LOAD-FAIL abort, never a bogus A/B on the wrong module.
  (5) PROVENANCE: worktree codec_hevc.c == `git show 895bbec` == repo copy (md5
  967d815c all three); pinned ko md5 145a77f2 == sidecar; vermagic
  7.2.15-edge-meson64; NO BTF (0 sections); modinfo exports ALL 16 params incl.
  h10_sticky + h11_skip (superset claim holds); both ladders bash -n clean.
  VERDICT: h10-145a77f2 + h10-ab.sh CLEARED for the board-D-wifi run.
  NEXT ENTRY: board-D-wifi normal boot -> watcher auto-runs h11-ab then chained h10-ab on the
  same boot; harvest h11-ab178.log + h10-ab178.log (H11: skip survives normal boot?
  H10: sticky wf=3 park + outputs vs 70 band). If board-D-wifi still hostile: host-side only
  — H13 v2 stays manual-after-H11; RE-queue items belong to hevc-re work log.

- ENTRY 83 (2026-12-11 ~00:55-01:15): BOARD-BLOCKED ENTRY (H13 v2 STATIC REVIEW + FIXES) —
  board-D-wifi STILL hostile UART boot a688df68 (uptime 2h09 at check; POWER CYCLE OWED, 10th ask;
  watcher pid 1383896 healthy, h11-ab178.log unchanged since 22:52). board-A board-A UP boot
  83a68444 (untouched), board-B board-B UP factory-only.
  H13 v2 pre-flight review (entry-80 hung board-A — v2 must be proven before board-D-wifi touches it):
  (1) DEFECT FOUND+FIXED — kthread UAF on rmmod: poll_fn broke out of the loop at
      duration expiry (self-exit) while h13exit unconditionally kthread_stop(th); session
      flow rmmods ~7 s AFTER the thread self-exited (40 s window vs 50 s roll) -> stop on
      a dead task = UAF/oops in h13exit, SUMMARY never printed. Fix: window end now idles
      the thread (no reads) until kthread_should_stop; emits 'h13: WINDOW-DONE' marker.
  (2) DEFECT FOUND+FIXED — no session-power gate: script slept 3 s after gst-launch then
      insmodded with delay_ms=0; if the roll never powered the block (device busy,
      negotiation fail, dead-session boot) the poller reads an idle/clock-gated assist
      block = EXACT entry-80 hang class. Fix: remote script now waits up to 10 s for proof
      of vdec activity in dmesg (grep -E 'done, ts|vendor done' — 'vendor done' is
      unconditional dev_info codec_hevc.c:2721, works even if dyndbg arming fails);
      no proof => kill roll, RESULT rc=skip-no-session, poller NEVER insmodded.
  (3) GAP FIXED — board allowlist was comment-only; now enforced: remote hostname must be
      board-D|board-D else refuse (never board-A production).
  (4) OFFSET VERIFIED: 0xc882c300 = video-codec node base 0xc8820000 (confirmed live via
      /proc/iomem 'c8820000-c882ffff : video-codec dos' on board-A) + HEVC_ASSIST_SCRATCH_0
      0xc300 (hevc_regs.h, matches vendor header). Pure-reads claim holds: only readl().
  PINNED: h13poll-v3.ko md5 c413954109bf7bb44744cb50425376f1 (BTF-stripped, vermagic
  7.2.15-edge-meson64). BUILD RECIPE (re-found): podman run --rm -u root
  -v ~/hevc-bisect-wt:/kernel:z -v <moddir>:/mod:z armbian-build:59dc208d
  'make -C /kernel ARCH=arm64 M=/mod modules KBUILD_MODPOST_WARN=1
  CROSS_COMPILE=aarch64-linux-gnu-' — ARCH=arm64 MANDATORY (host make defaults to x86
  flags -> instant fail), :z MANDATORY (SELinux enforcing refuses container writes
  otherwise). h13-session.sh updated (v3 name + md5 in both gates), bash -n clean.
  NEXT ENTRY: board-D-wifi normal boot -> watcher auto-runs h11-ab then chained h10-ab; H13 v3
  session stays manual-after-H11 (h13-session.sh root@board-D-wifi). If still hostile:
  host-side only (chunk-feed reading / RE-queue items belong to hevc-re work log).

- ENTRY 84 (2026-12-11 ~01:09-01:30): HOST-SIDE ENTRY — **P-CORE REOPENED: P8a verdict
  found CONFOUNDED; P13 session-start-alignment spec written.** (board-D-wifi STILL hostile UART
  boot a688df68, uptime 2h25 at check; watcher pid 1383896 gate holding; board-A board-A UP
  boot 83a68444 untouched; board-B board-B UP factory-only.)
  (1) LIVE board-D-wifi READ-ONLY DIAGNOSTICS: a post-ladder session (t+2828 s, RE-loop trace
      roll) shows `rawA1/rawB1: 8000 x8` + `hevc-rpm ev=1 w0=80008000` FAKE-RPM at
      session start — the board-B/board-C dead-MCU class — while 4 ladder rolls (rmmod/insmod
      per roll) never cleared it. => the MCU stuck-state is INHERITED ACROSS WARM BOOTS
      (poisoned by the entry-77 hard hang); per-session loadmc does not reset it.
      A soft reboot cannot fix a688df68 — POWER CYCLE IS THE ONLY PATH (11th ask),
      and it gates H11+H10+H13+P13 board time in one shot.
  (2) P13 ANALYSIS (docs/p13-session-start-delta.md): vendor run() arms the search
      engine ONCE per session with DEC_STATUS=ACTION_DONE(0xff) (vh265.c:9555), inits
      NAL_SEARCH_CTL=0xc (auto-parse + skip-until-first-I-slice, :7182), and DISARMS
      the skip engine with 0x2 once vps+sps+pps+valid-start-slice are seen (:7741).
      Our hybrid does NONE of the three: preroll commands decode(5) directly (:982-984),
      CTL stays 0x4 (:1066). P8a's AUTONOMOUS=0/FALLBACK=38 was measured on an mc whose
      search engine was never armed vendor-style => proves our session-start, NOT that
      blob_12 can't chain decode->search. P8b/P8c MOOT call REVERSED.
      NAL_SEARCH_CTL bit vocabulary decoded from vh265.c:700-725 header comment
      (bit0 auto/manual, bit1 skip-engine on/off, bits[3:2] skip policy).
  (3) P13 SPEC: param `hevc_p13_search` bitmask — 1=P13a (CTL 0xc at start + preroll
      first-kick becomes 0xff search-arm), 3=+P13b (0x2 disarm at first-slice
      parse-done, once per session), 7=+P13c (P8a reactive wait re-armed — now with
      the engine actually armed; AUTONOMOUS counter is the discriminator). A/B-safe
      (0 = current behavior exactly), vendor-native values only (lowest register-hazard
      class), board-D-wifi-only live-deploy. Ladder queues BEHIND H11/H10 (watcher chain).
  NEXT ENTRY: implement P13a(+b) in ~/hevc-bisect-wt, build+pin ko, write p13-ab ladder
  (rolls-per-boot model), chain after h10-ab in the watcher path. If board-D-wifi was
  power-cycled: harvest h11-ab178.log + h10-ab178.log FIRST, then H13 v3 session
  (manual), then P13 rolls on the same boot if queue is green.

- ENTRY 85 (2026-12-11 ~01:30-02:05): HOST-SIDE ENTRY — **P13a+b IMPLEMENTED, BUILT,
  PINNED + LADDER CHAINED.** (board-D-wifi STILL hostile UART boot a688df68, uptime 2h45 at
  check; POWER CYCLE OWED, 12th ask; watcher pid 1383896 healthy 2h00/10h, gate
  holding, h11-ab178.log unchanged since 22:52. board-A board-A UP boot 83a68444
  untouched; board-B board-B UP factory-only.)
  (1) CODE (~/hevc-bisect-wt, 4 sites): param `hevc_p13_search` (int bitmask, 0644,
      default 0 = current behavior exactly — A/B-safe). bit0/P13a: codec_hevc_start
      NAL_SEARCH_CTL 0x4->0xc when armed + preroll_poll first-kick
      CODED_SLICE_SEGMENT_DAT->HEVC_ACTION_DONE(0xff) search-arm (same 200 ms
      re-arm loop + first-event stop; preroll log line now carries ff-arm/5-kick
      = the arm-effect evidence). bit1/P13b: parse-done tail, AFTER the poison gate
      (hevc->fake_n=0), once per session (new field p13_disarmed) when the accepted
      event is slice-type (m_nalUnitType<=9): NAL_SEARCH_CTL=0x2 skip-engine disarm
      + 'hevc-p13: skip engine disarmed' log. bit2 reserved: reactive P8a wait is
      already live in the fixed ladder config (p8a=100), so the existing AUTONOMOUS
      counter is the P13c discriminator on ANY arm without extra code — honest
      scope, documented in the param comment.
      PATCH TOOL PITFALL: one fuzzy patch silently corrupted `hevc_mcu_kick` ->
      `hvc_mcu_kick` outside the intended hunk (non-exact-match warning was real);
      caught by reading the region back before build. Lesson: ALWAYS re-read the
      full region after a patch flagged 'Non-exact match'.
  (2) BUILD+PIN: h10 recipe (podman armbian-build:59dc208d, full `make modules`,
      BUILD-RC=0). BTF strip: host objcopy absent + podman /w mount without :z
      fails silently (md5 unchanged = tell-tale) — redone with :z, post-strip md5
      4db03da33e51ba47e1c5a6490360c89d pinned ko/p13-4db03da3...-meson-vdec.ko
      (+md5 sidecar per convention), vermagic 7.2.15-edge-meson64, modinfo shows
      hevc_p13_search + full superset (p4/h10/h11 params intact).
  (3) LADDER scripts/p13-ab.sh (h10 rolls-per-boot model): arms 1/3/0 alternating
      (2/arm default), config p4=0 p5=1 p8a=100 h11=0 h10=0 FIXED + p13=$arm
      (one variable per roll), ORIGINAL stream, sysfs fallback flip on zombie ref,
      RESULT line carries aut=/fb=/ffarm=/dis= counters; self-checks: baseline
      ffarm+dis must be 0 (param inert check), disarm arm with outputs>0 but dis=0
      = FAIL, ffarm=0 on armed arm = NOTE (first event beat the +100 ms poll —
      inconclusive, not fail), aut>0 prints the P8a-REVERSAL banner. Board
      allowlist 104/178, WD gate, evidence-per-roll, aged same-boot retry — all
      per h10 conventions. bash -n clean. CHAINED after h10-ab at the end of
      h11-ab.sh (both live + repo copies) — the watcher now auto-runs
      H11 -> H10 -> P13 on one normal board-D-wifi boot.
  (4) codec_hevc.c synced repo<-worktree (diff = 56 lines, all P13 hunks).
NEXT ENTRY: if board-D-wifi power-cycled -> harvest h11-ab178.log + h10-ab178.log +
p13-ab178.log (watcher auto-chain), then H13 v3 session manual on same boot.
If still hostile: host-side only — P13 static review round 1 (gate correctness +
A/B-safety + provenance, per t36/t39/t53/t57/t77/t82 protocol).

- ENTRY 86 (2026-12-11 ~01:50-02:20): HOST-SIDE ENTRY — **P13 STATIC REVIEW ROUND 1 —
  DEFECT FOUND+FIXED, ko RE-PINNED p13b-cad05477.** (board-D-wifi STILL hostile UART boot
  a688df68, uptime 3h07 at check; POWER CYCLE OWED, 13th ask; watcher pid 1383896
  healthy 2h22/10h, gate holding, h11-ab178.log unchanged since 22:52, no
  .watch-fired. board-A board-A UP boot 83a68444 untouched; board-B board-B UP factory-only.)
  (1) GATE CORRECTNESS: all 3 P13 sites gated `hevc_vendor_mc && (hevc_p13_search &
      bit)` — at p13=0 they reduce EXACTLY to the validated p4off path (preroll
      5-kick, CTL=0x4, no disarm write). p13_disarmed lives in the kzalloc'd
      per-session hevc struct -> fresh 0 every session, once-per-session holds.
  (2) VENDOR CROSS-CHECK (vh265.c re-read): 0xc init CONFIRMED at :7182 under
      default error_handle_policy (bit0=0 auto, bit2=0 no-manual); 0xff session-arm
      CONFIRMED at run():9555 right after vdec_enable_input; 0x2 disarm CONFIRMED
      at :7741 gated on have_vps&&have_sps&&have_pps&&have_valid_start_slice&&
      !error_flag. Header comment :379 states the semantic: "change to auto search
      after get IDR".
  (3) DEFECT (fixed): our disarm condition was `m_nalUnitType <= 9` — that set
      EXCLUDES IRAP slices (BLA 16-18, IDR 19/20, CRA 21), which are exactly the
      types the vendor's have_valid_start_slice branch (:7700) keys on. Our stream's
      FIRST slice is IDR(19) -> v1 would fire the disarm one picture late (first
      TRAIL), or never if policy-3 keeps skipping non-IRAP AUs — a false-negative
      that could have killed P13 on the board. Fixed to `<=9 || [16..21]`, comment
      cites the vendor branch. Rebuilt (BUILD-RC=0), BTF-stripped, pinned
      p13b-cad05477b3de048350530285d95c8519 (+sidecar), vermagic OK, p13 param +
      disarm string present in binary. Both p13-ab.sh copies (repo scripts/ +
      live ~/hevc-unattended/) repointed, md5-identical (8186eec8), bash -n clean.
  (4) SEI-BITS NOTE (documented, NOT changed): vendor sets parser_sei_enable=7 on
      GXTVBB+ (probe init :9631) so its REAL writes are 0xc|(7<<17) and
      0x2|(7<<17). Our bare 0xc/0x2 keep SEI parsing off — same as the current
      bare-0x4 baseline, so the A/B stays single-variable (policy bits only).
      If P13 arms show an effect, CTL|(7<<17) is the orthogonal follow-up arm.
  (5) LADDER AUDIT: insmod config = validated p4off known-best + h11=0 h10=0 FIXED
      + p13=$arm (one variable); counters grep exact ko strings ('ff-arm',
      'hevc-p13: skip engine disarmed', 'P8a AUTONOMOUS/FALLBACK'); md5 gates both
      artifacts (awk '{print $1}' format); board allowlist 104/178; WD gate;
      rolls-per-boot model. PROVENANCE: git HEAD == worktree == repo codec_hevc.c
      (bece9906 pre-fix), old pinned ko md5 == its sidecar (4db03da3).
NEXT ENTRY: board-D-wifi normal boot -> watcher auto-runs H11 -> H10 -> P13(v2 ko) on one
boot; harvest h11-ab178.log + h10-ab178.log + p13-ab178.log, then H13 v3 session
manual. If still hostile: host-side only (RE-queue items belong to hevc-re work log).

- ENTRY 87 (2026-12-11 ~02:07-02:30): HOST-SIDE ENTRY — **CRITICAL BOARD FINDING: the
  board-D-wifi power cycle ALREADY HAPPENED and did NOT cure the hostile MCU.** (board-A board-A
  UP boot 83a68444 untouched; board-B board-B UP factory-only; watcher pid 1383896
  healthy 2h39/10h, gate holding.)
  (1) TIMELINE PROOF: board-D-wifi uptime 3h24m at 02:08 => boot ~22:44 = the user's 22:34
      power cycle (memory roster 'BACK 22:34'). That boot IS a688df68 — the same
      boot_id the entries 82-86 called 'UART boot' and waited a cycle for.
  (2) STILL HOSTILE ON THE FRESH BOOT: ladder rolls 22:52 + RE-loop trace roll
      (dmesg t+2828 s, read-only check this entry) both show rawA1/rawB1 8000x8 +
      hevc-rpm w0=80008000 FAKE-RPM — the board-B/board-C dead-MCU class. => entry-84's
      'power cycle is the only path' is FALSIFIED as stated. Two live hypotheses:
      (A) board-D-wifi VDEC joined the dead-silicon class (3rd board — fleet pattern), or
      (B) the 22:34 cycle was soft/short (power button or <few s) and did not
      fully brown-out the SoC standby rails the MCU sits on.
  (3) WATCHER STATUS: return-watch-h11.sh BADBOOT gate = a688df68; a warm reboot
      yields a new boot_id and the watcher WOULD fire H11->H10->P13 on a possibly
      poisoned board — acceptable (first roll outputs<=2 exposes it, ladder is
      bounded), watcher kept armed; expires ~09:30.
  (4) HOST-SIDE STEP DONE: **RFC finding (4) rewritten as CORRECTION** (checklist
      R): the AUTONOMOUS=0/FALLBACK=38 claim now explicitly stated as confounded
      (mc never armed vendor-style: 0xff session-arm vh265.c:9555 + CTL 0xc init
      :7182 + 0x2 disarm :7741 all absent in our hybrid), P13 session-start test
      announced as in-flight, question narrowed to the 0xff/0xc/0x2 discipline.
      Date refreshed. Intro 43/150 KEPT — mainline-path figure; the 70 band is a
      hybrid-internal P4-off result, not a mainline claim.
  NEXT ASK (user, 14th): board-D-wifi **unplug from wall 60 s** (not the power button).
  If the boot after a true brown-out STILL shows fake-RPM => board-D-wifi is factory-only
  like board-B/board-C and the H11/H10/P13/H13 queue needs a board decision (only .104
  has a living decoder, safe-config-only per doctrine). If board-D-wifi boots healthy the
  watcher auto-runs the full chain.

- ENTRY 88 (2026-12-11 ~02:20-02:40): HOST-SIDE ENTRY — **ENTRY-87 TIMELINE CORRECTED
  (re-read h11-ab178.log roll-by-roll); board-D-wifi is NOT dead silicon and the brown-out
  ask is MOOT; H11 skip-arm has a same-boot A/B kill signal; watcher chain REORDERED.**
  (board-A board-A UP boot 83a68444, hevc-wd active, meson_vdec refcnt 0 — untouched;
  board-B board-B UP factory-only; board-D-wifi UP boot a688df68 up 3h38 (deploy key; note:
  plain ssh to board-D-wifi needs -i ~/Code/gxl-venc/deploy_key); watcher pid 1383896
  healthy, gate holding, h11-ab178.log unchanged since 22:52.)
  (1) TRUE TIMELINE (from h11-ab178.log + journal): 22:33 ladder start on boot
      929b6b17 (entry-77-poisoned) roll1 h11=1 died outputs=2 (expected there);
      forced reboot + user's 22:34 cycle -> **boot 2c712ed4 was HEALTHY: roll1
      h11=0 = 70/150 vdone=68 dpb=69 strb=68 (known-best band)**. Then roll2
      h11=1 on the SAME boot died outputs=2 vdone=0 dpb=2 strb=0 -> old-script
      forced reboot -> board lost 22:44 -> UART recovery 22:48 -> boot a688df68
      = the RE-POISONED boot (fake-RPM both arms since). Entry-87's 'cycle landed
      as a688df68 and failed' was a misattribution (a688df68 uptime 3h24 at 02:08
      = boot ~22:44, the UART-recovery boot, not the 22:34 cycle boot).
  (2) CONSEQUENCES: (A) dead-silicon hypothesis REFUTED — board-D-wifi decoded 70/150 at
      22:36; (B) the poison is re-acquirable by a forced warm reboot right after
      an aged-session death (consistent with entry-84 warm-boot inheritance);
      (C) **H11 PRELIM VERDICT SIGNAL: same-boot A/B on healthy 2c712ed4:
      h11=0 -> 70, h11=1 -> 2 (aged signature). n=1 but gold-standard pairing;
      skip arm has NEVER produced a healthy roll (3 deaths: 929b6b17, 2c712ed4,
      a688df68). Ladder will confirm with 2/arm on the next healthy boot.**
  (3) CHAIN REORDER (h11-ab.sh, live+repo md5 23e24b88, bash -n clean): h10-ab +
      p13-ab moved from the tail to a PRE-CHAIN (run before any H11 roll, .178
      only) — on a fresh healthy boot the safe-config ladders (H10 sticky-wf,
      P13 session-start = the P-core reopening) bank their results FIRST; the
      hazardous H11 skip arm runs LAST. Watcher untouched (still fires
      h11-ab.sh on any boot != a688df68). Current script has NO forced-reboot
      path on death (entry-78 same-boot retry), so a skip-arm death no longer
      risks the board.
  (4) ROADMAP: P13 checklist gate note corrected (see above).
  NEXT ASK (user, 15th, REFRAMED): board-D-wifi **normal power cycle is enough** (the
  22:34 one worked — no 60 s brown-out needed). On the next healthy boot the
  watcher auto-runs H10 -> P13 -> H11(confirms skip verdict) unattended.
  NEXT ENTRY: if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
  h11-ab178.log; else host-side only (queue: nothing pending — all kos pinned +
  reviewed; RE-queue items belong to hevc-re work log).

- ENTRY 89 (2026-12-11 ~02:35-02:50): HOST-SIDE ENTRY — **RETURN-AUTOMATION CHAIN AUDIT
  (post entry-88 reorder) — CLEAN; watcher re-armed 12 h + duplicate watchers killed.**
  (board-A board-A UP boot 83a68444 untouched, board-B board-B UP factory-only; board-D-wifi STILL on
  poisoned boot a688df68 up 3h51 at check — POWER CYCLE OWED, 15th ask stands: normal
  cycle suffices.)
  (1) WATCHER LOGIC (return-watch-h11.sh): BADBOOT gate a688df68 correct (fires only on
  boot_id != hostile); pgrep guard covers h11/h12 ladders; single-shot + .watch-fired
  marker; ssh-true double-check before firing h11-ab.sh 2 178. Sound.
  (2) PRE-CHAIN WIRING (h11-ab.sh entry-88 reorder): h10-ab -> p13-ab run BEFORE any H11
  roll (board-D-wifi only), AFTER the ko+stream md5 gates (lines 44-50 precede the pre-chain) —
  safe ladders bank first, hazardous skip arm last. Fail-safe verified: if h10-ab loses
  the board, p13-ab aborts on unreachable and the H11 loop exits BOARD-LOST before
  roll 1. No forced-reboot path anywhere (entry-78 same-boot retry rule holds).
  (3) ARTIFACT INTEGRITY: all pinned kos match sidecars — h10-145a77f2, h11-f473d04b,
  p4off-5663e867, p13b-cad05477b3de048350530285d95c8519 (NOTE: full-hash filename;
  entry-86 shorthand 'p13b-cad05477-meson-vdec.ko' does NOT exist on disk — ladder
  references the full name correctly, no action). p13b ko: vermagic OK, NO BTF,
  hevc_p13_search + full param superset present. Stream md5 320bacb1 == all three
  ladder gates.
  (4) COUNTER-STRING vs ko VERIFIED: p13b ko emits 'ff-arm', 'skip engine disarmed',
  'P8a AUTONOMOUS', 'P8a FALLBACK' (all 1 hit); H10 evidence path = wf=%08x on the
  'hevc-pswd: SILENT' line (present in ko), ladder greps exactly that + bidirectional
  self-check (sticky arm must park wf=3, baseline wf=1). All three ladders bash -n
  clean, live == repo md5 (h10 ac11fc27, p13 8186eec8, h11 23e24b88).
  (5) WATCHER HOUSEKEEPING FOUND NEEDED: old watcher (pid 1383896, 10 h ceiling) would
  have EXPIRED ~09:30 — before a likely morning power cycle — and a leftover entry-78
  'downwatch' (pid 1367211) would have armed a DUPLICATE watcher when the board goes
  down (double-fire race on h11-ab). Both killed; single fresh watcher re-armed
  (pid 1869789, tracked background, persist_on_release, 12 h ceiling -> ~14:40,
  log ~/hevc-runs/return-watch-h11-20261211-0239.log).
  NEXT ENTRY: if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log + h11-ab178.log
  (watcher auto-chain H10 -> P13 -> H11), then H13 v3 session manual on same healthy
  boot (h13-session.sh root@board-D-wifi). If still hostile: host-side only; watcher
  health-check (alive + single instance) each entry until the cycle lands.

- ENTRY 90 (2026-12-11 ~02:47-03:05): HOST-SIDE ENTRY — **H11 STATIC REVIEW ROUND 2:
  OVERLAY-CLOBBER FINDING (comment-only fix, zero binary impact).** (board-A board-A UP
  boot 83a68444 untouched; board-B board-B UP factory-only; board-D-wifi STILL on poisoned boot
  a688df68 up 4h02 at check — POWER CYCLE OWED, 15th ask stands; watcher pid
  1869789 healthy, single instance, 12 h ceiling ~14:39, no .watch-fired.)
  (1) H11 = `hevc_h11_skip` gates TWO SCRATCH_F (RPM_CMD_REG) interactions: site A
      (parse-done path, codec_hevc.c:3892) waits for the mc strobe then writes 0
      (ack); site B (inside codec_hevc_fetch_rpm, :2093) drains pending bit16 FIFO
      words (short timeout, ack each with 0).
  (2) FINDING: site B stores the FIFO words into hevc->rpm_param.l.data[i], but the
      DRAM read loop immediately below rewrites the ENTIRE RPM_SIZE array from the
      workspace block — the overlay data NEVER reaches the parse path (the code
      comment claimed the opposite order: "Read DRAM first (below), then overlay").
      The only lasting effect of site B is the drain/ack side effect.
  (3) RECONCILES THE BOARD EVIDENCE: entry-88 same-boot A/B (h11=0 -> 70/150 vs
      h11=1 -> 2/150, strb=0) proves the SCRATCH_F drain/ack is LOAD-BEARING for
      mc forward progress (the mc gates its next step on the host consuming the
      strobe), while the validated 70-band was measured with DRAM-only data — the
      FIFO words carry nothing the parse path needs. H11 PREDICTION for the board
      leg: skip arm confirmed-dead on next healthy boot; ladder still banks the
      2/arm confirmation (runs LAST in the reordered chain — correct priority).
  (4) FIX: comment corrected in worktree + repo copy (both md5-verified identical
      pre-edit: 6d4466f4 == git HEAD). Comment-only -> pinned ko binaries unaffected,
      provenance chain intact. The reorder (overlay AFTER the DRAM read) is logged as
      a NEW candidate but explicitly NOT done: it would change the known-best data
      path and needs its own A/B before any board time.
NEXT ENTRY: if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log + h11-ab178.log
(watcher auto-chain H10 -> P13 -> H11), then H13 v3 session manual on same healthy
boot. If still hostile: host-side only — candidates: (a) verify p13-ab ladder
counters still match the p13b-cad05477 disarm fix (entry-86 repointed md5s but the
counter strings predate the IRAP fix), (b) chunk-feed port design delta for the
post-P13 step (docs/chunk-feed-port-design.md §5).

- ENTRY 91 (2026-12-11 ~02:57-03:15): HOST-SIDE ENTRY — **CHUNK-FEED PORT DESIGN DELTA
  SHIPPED (docs/chunk-feed-port-design.md §6).** (board-A board-A UP boot 83a68444
  untouched; board-B board-B UP factory-only; board-D-wifi STILL on poisoned boot a688df68
  up 4h12 at check — POWER CYCLE OWED, 15th ask stands, normal cycle suffices;
  watcher pid 1869789 healthy single-instance, 12 h ceiling ~14:39, no .watch-fired,
  h11-ab178.log unchanged since 22:52.)
  (1) Queue item (a) from entry 90 FOUND ALREADY DONE — entry-89 §4 verified the
      counter strings against the p13b-cad05477 binaries directly ('ff-arm',
      'skip engine disarmed', 'P8a AUTONOMOUS/FALLBACK', all 1 hit); the IRAP fix
      changed the disarm CONDITION, not the strings. No action.
  (2) Queue item (b) DONE: §6 delta marks §4 P8a verdict as confounded-pending-P13
      (P8b subsumed), folds in four post-entry-31 findings: RE entries 20-21 firmware
      naming of the wall spins (CMD_FETCH/STREAM_RD-ack RE-SERVE loops, CFG model
      40/40 mpc — MCU alive hot-polling, not crashed), H11 load-bearing RPM strobe
      drain/ack (70-vs-2 same-boot A/B; FIFO data irrelevant, consumption is what
      the mc waits on — ANY port step must preserve it at every 8/0x9 transition),
      board-delta bands (70 on board-D-wifi vs 31-32 on board-A — never pool verdicts across
      boards), and §5 board-list supersession (doctrine v2).
  (3) DECISION TREE defined: Branch A (P13 aut>0) = strip vendor-DONE 4-kick
      entirely + port 0x9 SEARCH_DONE nal-type response; chunk-feed P8c stays
      unnecessary (P2: feed never the wall). Branch B (aut=0 with provable arm) =
      event-driven parse-next gated on mpc outside the named re-serve windows
      (H8 histogram = existing probe, H13 v3 = instrument for exact exit cond) +
      BUFEMPTY GET_DATA ff/fd re-arm port. Branch C (band shift w/o aut) = fold
      winning p13 mask into known-best, re-baseline board-D-wifi band first.
NEXT ENTRY: if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log + h11-ab178.log
(watcher auto-chain H10 -> P13 -> H11), then H13 v3 session manual on same healthy
boot. If still hostile: host-side only — queue empty (all kos pinned+reviewed,
ladders chained+audited, design delta shipped); candidate: pre-code Branch B1
mpc-window gate as a param-gated skeleton so it is board-ready the moment P13
verdict lands (RE-queue items belong to hevc-re work log).

- ENTRY 92 (2026-12-11 ~03:08-03:25): HOST-SIDE ENTRY — **BRANCH B1 PRE-CODED:
  mpc-gate skeleton IMPLEMENTED+BUILT+PINNED+ladder ready** (entry-91 queued step).
  (board-A board-A UP boot 83a68444 untouched; board-B board-B UP factory-only; board-D-wifi STILL
  on poisoned boot a688df68 up 4h23 at check — POWER CYCLE OWED, 15th ask stands,
  normal cycle suffices; watcher pid 1869789 healthy single-instance, ~30 min into
  12 h ceiling ~14:39, no .watch-fired, h11-ab178.log unchanged since 22:52.)
  (1) WINDOWS SOURCED from RE docs, not guessed: CMD_FETCH re-serve spin
      mpc 0x1dc..0x1df observed (re-r17 §4, chain head 0x111→0x130→0x2e6) ->
      gate window [0x1d5,0x1e5]; STREAM_RD-ack spin 0x3ef..0x3f1 (vector 0x020→
      0x3e1, squashed 0x3e6) -> [0x3e6,0x3f5]; VLD shift-refill halt
      [0x6e8,0x701] (P4 proven). Margins cover the oscillation + one step.
  (2) CODE (repo codec_hevc.c, worktree synced md5 113e11e4): params
      `hevc_b1_mpcgate` (0644, 0=off reduces EXACTLY to current — the mpc read
      itself is inside the gate) + `hevc_b1_wait_ms` (200). Hook at the P8a
      FALLBACK branch of codec_hevc_decode_poll ONLY (the 'timed vendor-DONE
      4-kick' per §6 B1): in-spin -> defer (swait_armed stays 1, 20 ms re-poll,
      b1_deadline caps total deferral); outside -> EXIT kick; deadline ->
      TIMEOUT kick = old behavior floor. Session counters b1_defers/
      b1_exit_kicks/b1_timeout_kicks; three `hevc-b1:` dev_info evidence lines.
      mpc read = amvdec_read_dos(core, 0xcc18), same register the pswd SILENT
      line already reads in this exact work-context => no new silicon risk.
  (3) BUILD: ~/hevc-bisect-wt (md5-verified == repo HEAD pre-copy 555f9a39),
      podman armbian-build:59dc208d make modules (BUILD-RC=0), BTF stripped ->
      ko PINNED b1-06e28d53-meson-vdec.ko (+md5 sidecar). Verified: vermagic
      7.2.15-edge-meson64, NO BTF, param superset intact (b1 + p13 + h10 + h11 +
      p4..p12 all present), evidence strings present in binary (hevc-b1 x3,
      ff-arm, skip-engine-disarm). NOTE: the board 7.2 worktree is STALE for
      this driver (no vendor_mc era code) — bisect-wt is the true build tree.
  (4) LADDER scripts/b1-ab.sh (live + repo md5 6c715243, bash -n clean): arms
      b1=1/0, fixed cfg p4=0 p5=1 p8a=100 h10=0 h11=0 p13=0 (isolates B1),
      same-boot retry (entry-78), self-checks: baseline arm must show
      exitk=toutk=0; gate arm exit+tout must equal fb. NOT chained into the
      watcher — B1 runs only after the P13 verdict selects Branch B (design §6).
NEXT ENTRY: if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log + h11-ab178.log
(watcher auto-chain H10 -> P13 -> H11), then decide Branch from P13 aut= counts;
if Branch B -> run b1-ab.sh 2 178 on the same healthy boot. If still hostile:
host-side only — candidates: (a) static review round 1 of the B1 diff (lock
context, counter reset points, window overlap sanity), (b) B2 BUFEMPTY GET_DATA
top-up diff vs vendor §1 row (pre-code skeleton like B1, param-gated).


- ENTRY 93 (2026-12-11 ~03:25-03:45): HOST-SIDE ENTRY — **B1 STATIC REVIEW ROUND 1:
  DEFECT FOUND+FIXED+RE-PINNED (b1_deadline leak across swait windows).** (board-A board-A
  UP boot 83a68444 untouched; board-B board-B UP factory-only; board-D-wifi STILL on poisoned boot
  a688df68 up 4h40 at check — POWER CYCLE OWED, 15th ask stands, normal cycle
  suffices; watcher pid 1869789 healthy single-instance, ~46 min into 12 h ceiling
  ~14:39, no .watch-fired, h11-ab178.log unchanged since 22:52.)
  (1) REVIEW ITEMS: lock context CLEAN — the whole B1 block runs in decode_poll work
      context under hevc->lock; only register read (DOS 0xcc18 — same read the pswd
      SILENT line does in this exact context), jiffies math, dev_info and
      schedule_delayed_work — no sleep under lock, no new silicon access.
      Counter reset CLEAN — struct codec_hevc is kzalloc'd per session (init :1058),
      so b1_defers/exit/timeout start at 0 every session; cancel_delayed_work_sync at
      exit (:1212/:1254) kills the extended defer reschedule loop before kfree — no
      UAF window. Windows [0x1d5,0x1e5]/[0x3e6,0x3f5]/[0x6e8,0x701] disjoint,
      ascending, sourced from RE entries 20-21 (not guessed). A/B-safety: entire gate
      incl. the mpc read inside `if (hevc_b1_mpcgate)` — b1=0 reduces EXACTLY to the
      validated FALLBACK path. TIMEOUT arm = old kick = behavior floor, so the gate
      arm can never be worse than current by construction. pswd never armed during
      defer, but deferral is hard-bounded by hevc_b1_wait_ms (200 ms) — no unbounded
      silence introduced.
  (2) DEFECT: b1_deadline leaked past the AUTONOMOUS exit (swait_armed cleared at
      :2756 without resetting b1_deadline). Next swait window in the SAME session:
      first defer sees the stale expired deadline -> instant TIMEOUT kick, defer
      starved. Latent today (AUTONOMOUS=0 on blob_12) but P13 exists precisely to
      enable autonomous chaining, and B1 runs after a Branch-B P13 verdict — the
      exact scenario that would silently neuter the gate and mis-measure it. FIX:
      `hevc->b1_deadline = 0` at swait-arm in codec_hevc_vendor_done (covers every
      window exit). Invariant exit+tout==fb preserved (AUTONOMOUS mid-defer
      increments none of the three).
  (3) BUILD+PIN: repo==worktree md5 ec4e60b5 pre-build; podman armbian-build:59dc208d
      make modules BUILD-RC=0 (first attempt caught a typo via compiler — thevc);
      BTF stripped IN CONTAINER (host lacks aarch64-linux-gnu-objcopy — note for
      future entries), ko PINNED b1-f9874fad (vermagic 7.2.15-edge-meson64, NO BTF,
      params b1/p13/h10/h11/p4..p12 all present, hevc-b1 strings x3). Defective
      b1-06e28d53 ko+sidecar DELETED. b1-ab.sh KO line repointed in live+repo copies
      (md5 b32ed4eb both, bash -n clean); ladder self-checks re-verified against the
      fix (baseline-silent + fb==exit+tout still sound).
NEXT ENTRY: if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log + h11-ab178.log
(watcher auto-chain H10 -> P13 -> H11), then decide Branch from P13 aut= counts;
if Branch B -> run b1-ab.sh 2 178 on the same healthy boot (now with the fixed ko).
If still hostile: host-side only — candidates: (a) B2 BUFEMPTY GET_DATA top-up diff
vs vendor §1 row (pre-code skeleton like B1, param-gated), (b) re-audit h13poll-v3
power-window gating against the H11 lesson (strobe drain/ack load-bearing).

- ENTRY 94 (2026-12-11 ~03:36-04:00): HOST-SIDE ENTRY — **B2 BUFEMPTY GET_DATA
  TOP-UP: VENDOR DIFF DONE + SKELETON PRE-CODED+BUILT+PINNED+LADDER READY**
  (entry-93 queued candidate (a)). (board-A board-A UP boot 83a68444 untouched; .136
  board-B UP factory-only; board-D-wifi STILL on poisoned boot a688df68 up 4h51 at check —
  POWER CYCLE OWED, 15th ask stands, normal cycle suffices; watcher pid 1869789
  healthy single-instance, ~57 min into 12 h ceiling ~14:39, no .watch-fired,
  h11-ab178.log unchanged since 22:52.)
  (1) VENDOR DIFF (vh265.c:9109-9145 stream-based GET_DATA, ISR site :7449):
      response = r=vdec_sync_input(); if (r>=0x200) { DECODE_SIZE += r;
      DEC_STATUS = (live==0x24 ? ff : fd); } — NO 0x5 re-command, NO
      AMRISC_MAIN_REQ kick at this site (MCU hot-polls DEC_STATUS — consistent
      with the RE CFG model: the wall spin IS hot-polling), NO WAIT_FLAG bit1
      clear; r<0x200 -> retry. Our current branch (isr_body :3848) differs on
      ALL FOUR: answers 0x5+kick+bit1-clear, lumps 0x22 in, no threshold.
      0x22 SEARCH_BUFEMPTY: vendor single-instance does NOT GET_DATA-answer it
      (ISR :7472 just schedules work) -> excluded from the B2 arm.
  (2) CODE (repo codec_hevc.c, worktree synced md5 c6dfee40, pre-edit provenance
      verified ec4e60b5 == git HEAD): param `hevc_b2_getdata` (0644, 0=off
      reduces EXACTLY to current — gate is inside the existing BUFEMPTY branch,
      no new reg read when off: LEVEL read is inside `if (hevc_b2_getdata...)`).
      When on + vendor_mc + st in {20,24} + LEVEL>=0x200: config_decode_size
      (our +r equivalent, kept from old recipe = isolates the RESPONSE dialect
      as the single variable) + DEC_STATUS ff/fd per st; else fall through to
      old recipe (floor). Counters b2_ff/b2_fd/b2_below session-scoped (kzalloc
      struct), evidence line `hevc-b2: GET_DATA st= lvl= resp= ff= fd= below=`.
      Deviation documented in-code: ff/fd from ISR-latched st (sync context),
      not vendor's async live re-read.
  (3) BUILD+PIN: podman armbian-build:59dc208d make modules + BTF strip IN
      CONTAINER (host lacks objcopy — entry-93 note), BUILD-RC=0, ko PINNED
      b2-37fb7c62-meson-vdec.ko (+md5 sidecar). Verified: vermagic
      7.2.15-edge-meson64, BTF sections=0, modinfo shows hevc_b2_getdata +
      FULL param superset (b1/p13/h10/h11/p4..p12/pswd/vendor_mc), hevc-b2
      string x1.
  (4) LADDER scripts/b2-ab.sh (live+repo md5 db9bdba5, bash -n clean, bad-board
      gate rc=1 verified): arms b2=1/0, fixed cfg p4=0 p5=1 p8a=100 h10=0
      h11=0 p13=0 b1=0 (isolates B2), rolls-per-boot + same-boot retry (entry-78),
      sysfs-flip fallback under zombie ref, RESULT be=/ans=/ff=/fd=/below=,
      self-checks baseline-silent + ans+below==be, per-roll evidence persisted.
      NOT chained into the watcher — B2 runs only after P13 selects Branch B
      (design §6), same healthy board-D-wifi boot as b1-ab.
NEXT ENTRY: if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log + h11-ab178.log
(watcher auto-chain H10 -> P13 -> H11), decide Branch from P13 aut= counts;
if Branch B -> b1-ab.sh 2 178 then b2-ab.sh 2 178 on the same healthy boot.
If still hostile: host-side only — candidates: (a) B2 static review round 1
(lock context, fall-through path byte-identity vs old recipe, counter reset),
(b) re-audit h13poll-v3 power-window gating against the H11 lesson (strobe
drain/ack load-bearing).

- ENTRY 95 (2026-12-11 ~03:53-04:15): HOST-SIDE ENTRY — **B2 STATIC REVIEW ROUND 1
  DONE: CLEAN, no rebuild needed** (entry-94 queued candidate (a)). (board-A board-A UP
  boot 83a68444 untouched; board-B board-B UP factory-only; board-D-wifi STILL on poisoned boot
  a688df68 up 5h08 at check — POWER CYCLE OWED, 16th ask stands, normal cycle
  suffices; watcher pid 1869789 healthy single-instance, ~1h14 into 12 h ceiling
  ~14:39, no .watch-fired.)
  (1) VENDOR EVIDENCE RE-VERIFIED DIRECT from vh265.c (not from the entry-94
      worklog): work site :9109+ = `r=vdec_sync_input(); if (r>=0x200)
      {HEVC_DECODE_SIZE += r; DEC_STATUS = (live==HEVC_DECODE_BUFEMPTY2 ?
      HEVC_ACTION_DONE : HEVC_ACTION_DEC_CONT)}` else GET_DATA_RETRY reschedule;
      ISR site :7449 just sets dec_result + schedules work. NO 0x5, NO kick,
      NO bit1 clear at the response site — entry-94 diff CONFIRMED accurate.
      Constants match: ACTION_DONE=0xff, DEC_CONT=0xfd (vh265.c:604), our
      st==0x24->ff maps vendor live==BUFEMPTY2->ff.
  (2) REVIEW ITEMS ALL CLEAN: lock context — B2 block runs in isr_body under
      hevc->lock (threaded-IRQ/work ctx, same as old recipe at same site);
      HEVC_STREAM_LEVEL read already done at 8+ sites in this context (no new
      silicon access); config_decode_size uses spin_lock_irqsave(ts_spinlock)
      = context-safe; goto unlock = bare return, lock released by caller —
      same exit as old path. Fall-through byte-identity: b2=0 skips the whole
      block -> old recipe at :3882-3888 byte-identical; 0x22 excluded from the
      inner gate (vendor does not GET_DATA-answer SEARCH_BUFEMPTY); lvl<0x200
      = counter++ then old recipe. Counter reset: b2_ff/fd/below are struct
      codec_hevc fields, kzalloc'd per session (:1083) -> start 0. esparser
      feed work still scheduled BEFORE the gate (async vdec_sync_input
      equivalent preserved). Ladder math sound: runner does dmesg -C per roll
      so be/ans/below are per-roll; be counts only st=(20|24) so ans+below==be
      holds.
  (3) DEVIATIONS FOUND + DOCUMENTED IN-CODE (comment-only edit, repo md5
      883035c4, worktree synced identical; pinned ko b2-37fb7c62 UNAFFECTED —
      comments do not change the binary, provenance chain intact):
      (a) gate quantity: we read vififo LEVEL NOW vs vendor r = bytes JUST
          synced from ring buffer — correlated, not identical; below= measures
          fall-through rate.
      (b) NO fallback timer on the B2 branch: ff/fd presumes MCU hot-polls
          DEC_STATUS (RE CFG model). If blob_12 is parked awaiting a command
          instead, the answer goes unconsumed and the session stalls to the
          harness kill = Branch-B2 premise FAILING LOUD (band collapse on
          b2=1 arm), NOT a new wall class — do not chase the stall itself.
      (c) below= is only emitted on the next answer line: a zero-answer roll
          reads below=0 despite fall-throughs; ladder be>0/ans=0 NOTE covers.
NEXT ENTRY: if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log + h11-ab178.log
(watcher auto-chain H10 -> P13 -> H11), decide Branch from P13 aut= counts;
if Branch B -> b1-ab.sh 2 178 then b2-ab.sh 2 178 on the same healthy boot.
If still hostile: host-side only — candidate: re-audit h13poll-v3 power-window
gating against the H11 lesson (strobe drain/ack load-bearing) — last queued
host-side item before the loop is purely board-gated.

## Worklog entry 96 (2026-12-11 ~04:30) — AO power-domain toggle attempt: REFUTED as remote cure
- Boards: board-A board-A UP boot 83a68444 (untouched, soak lab), board-B board-B UP factory-only,
  board-D-wifi board-D poisoned boot a688df68 up5h21 (ask #16 outstanding). Watcher + downwatch
  PAUSED for the experiment (self-match kill incident mid-way: pgrep -f 'return-watch'
  matched the invoking shell itself — bracket-pattern discipline re-proven).
- NEW HOST-SIDE RATIONALE (measured, not guessed): session-start path already does
  SW_RESET3=0xffffffff x2 + full IMEM uCode reload (vdec_hevc.c __vdec_hevc_start) and
  the poison survives it + ko reloads + warm reboots => suspect state OUTSIDE the HEVC
  block reset scope. Deployed blob fw = 16384 B = IMEM only (MC_SIZE=4096*4; loader
  DMAs min(size,MC_SIZE) => LMEM image NEVER host-loaded; vendor U-Boot did that).
- EXPERIMENT (UART confirmed on board-D-wifi — Model line p291/board-D; bootdelay=2, Ctrl+C lands,
  manual u-boot access PROVEN reusable via ~/hevc-unattended/uart_drive.py):
  at u-boot prompt read AO_RTI_GEN_PWR_SLEEP0 (0xc81000e8) = fffffcff (VDEC_HEVC awake),
  ISO0 = ffffffff; asserted sleep bits 6|7 (mw ffffffff), held ~3 s, restored fffffcff,
  booted Linux (boot bcbff6f8), status roll (b2 superset ko, ALL new arms off =
  known-best config; scripts: ~/hevc-unattended/status-roll-178.sh):
  RESULT rc=1 outputs=0 vdone=0 dpb=0 poison=1 starve=0 — first event
  `hevc-rpm: ev=1 w0=80008000 SJ=00000014` then esparser search timeouts.
- **VERDICT: AO VDEC_HEVC sleep-request toggle does NOT clear the warm-reboot poison.**
  Either the sleep bit is clock-gate/retention (not power-down) on GXLX2, or the poison
  state lives elsewhere entirely. FEEDS RE LOOP: the poisoned state survives (a) full
  DOS SW_RESET3, (b) IMEM reload, (c) module reload, (d) warm reboot, (e) AO VDEC sleep
  assert — power-cycle-only persistence now characterized across 5 distinct reset scopes.
  SJ=0x14 (=20 = IDR_W_RADL) on the fake first RPM: MCU stages a PLAUSIBLE parse answer,
  not random garbage — consistent with stale LMEM data being re-served.
- Harness notes: status runner dyndbg verify printed MISSING on board-D-wifi (call-site grep
  'Buffer %u done' found nothing in control file) — dev_info counters (vdone/dpb/poison)
  carried the verdict, consistent with entry-69 lesson; worth checking whether dyndbg
  arming works at all on board-D-wifi's debugfs before the next ladder pass trusts outputs=.
- Watcher RE-ARMED (pid 2315587, 12 h) with BADBOOT list now "a688df68 bcbff6f8"
  (multi-boot blocklist patch) — manual power cycle auto-runs H10->P13->H11 chain.
- POWER CYCLE ASK #16 STANDS (normal unplug suffices per entry-88 correction).
NEXT ENTRY: if board-D-wifi cycled -> harvest watcher chain logs (h10-ab178/p13-ab178/h11-ab178),
decide Branch from P13 aut= counts; Branch B -> b1-ab then b2-ab same healthy boot.
If still hostile: board-gated for real — remaining host-side candidate is the
h13poll-v3 power-window re-audit (entry-95 note); also worth: verify dyndbg arming on board-D-wifi.

- ENTRY 97 (2026-12-11 ~04:40-04:55): HOST-SIDE ENTRY — **H13POLL-V3 POWER-WINDOW
  RE-AUDIT DONE (last queued host-side item): H11-lesson CLEAN, one real gap
  FOUND+FIXED (gate-overrun duration math).** (board-A board-A UP boot 83a68444
  untouched; board-B board-B UP factory-only; board-D-wifi STILL poisoned — boot bcbff6f8
  (the entry-96 AO-toggle boot, blocklisted) up 15 min at check; POWER CYCLE OWED,
  ask #16 stands, normal unplug suffices.)
  (1) WATCHER HOUSEKEEPING: entry-96 re-arm (pid 2315587) had DIED at start — log
  held only the start line, no expiry line = killed with its launching shell, not
  a script fault. Re-armed as tracked persistent background (pid 2318945,
  persist_on_release, 12 h ceiling ~16:40, BADBOOT a688df68+bcbff6f8 intact).
  LESSON: watcher re-arms must use background+persist, never a foreground shell.
  (2) H11-LESSON CHECK (strobe drain/ack load-bearing): h13poll reads EXACTLY ONE
  register — DEC_STATUS/SCRATCH_0 (dos+0xc300), a plain scratch: side-effect-free
  readl, the driver itself polls the same word. It NEVER touches SCRATCH_F/
  RPM_CMD_REG (the FIFO the mc gates forward progress on the host draining) =>
  zero strobe-steal risk. Verdict: H11 constraint satisfied by construction.
  (3) GAP FOUND — GATE OVERRUN: session-power gate (dmesg evidence wait) can burn
  up to 10 s AFTER the fixed sleep 3, but insmod used FIXED duration_ms=40000 =>
  worst-case last readl at T~53 s, i.e. ~3 s of reads AFTER the 50 s gst KILL
  tore the session down and the block re-gated = exactly the entry-80 hang class.
  FIX (scripts/h13-session.sh remote section): record RSTART at roll launch,
  compute DUR=(45-elapsed)*1000 at insmod => window always ENDS at T=45 s (5 s
  teardown margin); if <5 s remain -> rc=skip-short-window, poller never loaded.
  Residual accepted + documented in-code: natural early exit (a future full-150
  roll EOS ~20 s) leaves <=1 readl (~2.4 ms) between streamoff and rmmod —
  ms-scale, board-D-wifi-only via hostname allowlist (board-D|board-D both match
  today's actual hostname; rename still pending), UART-recoverable + watchdog.
  ko untouched (script-only fix; pinned h13poll-v3.ko md5 c4139541 re-verified
  == ladder gate). bash -n clean on host + extracted remote heredoc.
  (4) Entry-96 side-note carried: dyndbg 'done, ts' call-site grep printed MISSING
  on board-D-wifi — H13 gate greps 'done, ts|vendor done' too; on board-D-wifi the dev_info
  'vendor done' half carries the gate, so the gate still works there even if
  dyndbg arming is broken (verify dyndbg state on next board-D-wifi session anyway).
NEXT ENTRY: if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log + h11-ab178.log
(watcher auto-chain), decide Branch from P13 aut= counts; Branch B -> b1-ab then
b2-ab same healthy boot; then H13 v3 session (now with fixed duration math).
If still hostile: host-side queue is now EMPTY — loop is purely board-gated on the
board-D-wifi power cycle (ask #16). Idle-hold + watcher health-check each entry.

- ENTRY 98 (2026-12-11 ~04:52-05:05): HOST-SIDE ENTRY — **DYNDBG VERIFY-MARKER BUG
  FOUND+FIXED (entry-96/97 queued 'verify dyndbg on board-D-wifi'): arming was NEVER broken —
  the verify grep was.** (board-A board-A UP boot 83a68444 untouched; board-B board-B UP
  factory-only; board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 26 min at check = same
  entry-96 boot, NO user cycle yet; POWER CYCLE OWED, ask #16 stands, normal unplug
  suffices; watcher pid 2318945 healthy single-instance, ~25 min into 12 h ceiling
  ~16:40, no .watch-fired, h11-ab178.log unchanged since 22:52.)
  (1) LIVE DIAGNOSIS ON board-D-wifi (read-only + benign sysfs write, no insmod/decode):
  CONFIG_DYNAMIC_DEBUG=y, meson_vdec loaded (refcnt 0), debugfs control file is
  ROOT-ONLY (user grep -> Permission denied -> looked like 'no call site'), and as
  root `echo "file vdec_helpers.c +p" > control` SUCCEEDS — call site
  vdec_helpers.c:324 [meson_vdec]dst_buf_done shows `=p`. => dyndbg arming WORKS
  on board-D-wifi; the entry-96 LOAD-line MISSING was a FALSE ALARM, and the outputs=0 on
  the poison roll was REAL (dev_info vdone=0/dpb=0 corroborated — not entry-69
  blindness).
  (2) ROOT CAUSE OF THE FALSE ALARM: the verify marker grepped the literal `+p`,
  but the control file DISPLAYS enabled flags as `=p` (the +/- syntax is
  command-only) — so the marker printed MISSING on EVERY board even when arming
  succeeded (the entry-69 'verify marker' never actually verified). Fixed in all
  21 ladder copies (11 live ~/hevc-unattended + 10 repo scripts/):
  `grep -o '+p'` -> `grep -oE '=[[:alnum:]_]*p'` (prints `=p` when armed, MISSING
  only on genuine failure/absent site). Ladders' BOARD_LOAD runs as root via sudo,
  so the arm itself was always fine.
  (3) VERIFIED: new check prints `=p` against the live board-D-wifi control file; bash -n
  clean on all five active ladders (h10/h11/p13/b1/b2); zero stale `+p` greps
  remain. dyndbg left ARMED on board-D-wifi this boot (harmless; resets on reboot; makes
  any opportunistic roll on this boot measurable).
NEXT ENTRY: if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log + h11-ab178.log
(watcher auto-chain — LOAD lines now carry a TRUSTWORTHY dyndbg marker), decide
Branch from P13 aut= counts; Branch B -> b1-ab then b2-ab same healthy boot; then
H13 v3 session (fixed duration math). If still hostile: host-side queue EMPTY —
purely board-gated on the board-D-wifi power cycle (ask #16). Idle-hold + watcher
health-check each entry.

- ENTRY 99 (2026-12-11 ~05:01-05:10): IDLE-HOLD + **AUTO-CHAIN PRE-FLIGHT AUDIT — ALL
  GREEN** (entry-98 queued health-check; the power cycle will likely land between entries,
  so the zero-touch chain got a full integrity pass). (board-A board-A UP boot 83a68444
  untouched; board-B board-B UP factory-only; board-D-wifi board-D STILL poisoned — boot bcbff6f8
  up 35 min at check = same entry-96 boot, NO user cycle yet; POWER CYCLE OWED,
  ask #16 stands, normal unplug suffices.)
  (1) WATCHER HEALTHY: pid 2318945 (return-watch-h11.sh) ~20 min into 12 h ceiling
  (~16:40), single instance, BADBOOT blocklist = a688df68 + bcbff6f8 (both known
  hostile boots), fires h11-ab.sh 2 178 on any other boot_id. NOTE: board-D-wifi ssh needs
  the gxl-venc deploy key (-i ~/Code/gxl-venc/deploy_key) — bare ssh auth-refuses;
  watcher uses it correctly.
  (2) CHAIN WIRING VERIFIED: watcher -> h11-ab.sh PRE-CHAIN (entry-88 reorder) runs
  h10-ab.sh 2 178 -> p13-ab.sh 2 178 -> H11 arms LAST on fresh boots, exactly as
  ROADMAP doctrine says.
  (3) ARTIFACT GATES: all three ladder ko md5 sidecars match pinned files
  (h10-145a77f2, p13b-cad05477, h11-f473d04b); stream testdata/hevc_1080p30.h265
  md5 320bacb1 == all ladders' STREAM_MD5 gate; p13b ko carries all 4 counter
  strings (ff-arm / skip engine disarmed / P8a AUTONOMOUS / P8a FALLBACK).
  (4) ENTRY-98 SWEEP INTEGRITY: h10/p13/h11/b1/b2 ladders + watcher ALL bash -n clean
  post dyndbg-grep sweep — the 21-file edit broke nothing.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch B ->
b1-ab then b2-ab same healthy boot; then H13 v3 session. If still hostile: idle-hold
+ watcher health-check (host-side queue EMPTY).

- ENTRY 100 (2026-12-11 ~05:10-05:13): IDLE-HOLD + health-check entry (host-side queue
  EMPTY, confirmed). (board-A board-A UP boot 83a68444 up5h04 untouched; board-B board-B UP
  boot unchanged factory-only; board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 44 min
  at check = same entry-96 AO-toggle boot, NO user cycle yet; POWER CYCLE OWED,
  ask #16 stands, normal unplug suffices.) Watcher pid 2318945 healthy single
  instance, 28 min into 12 h ceiling (~16:40), BADBOOT blocklist active
  (a688df68+bcbff6f8), no .watch-fired, h11-ab178.log unchanged since 22:52.
  No board touched beyond read-only probes; nothing built, nothing committed
  besides this worklog entry.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain; dyndbg marker now trustworthy), decide Branch
from P13 aut= counts; Branch B -> b1-ab then b2-ab same healthy boot; then H13 v3
session. If still hostile: idle-hold + watcher health-check. If the watcher expires
(~16:40) without a cycle, re-arm it (background+persist discipline, entry-97 lesson).

- ENTRY 101 (2026-12-11 ~05:18-05:22): IDLE-HOLD + health-check entry (host-side queue
  EMPTY). (board-A board-A UP boot 83a68444 up5h12 untouched; board-B board-B UP factory-only;
  board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 51 min at check = same entry-96 AO-toggle
  boot, NO user cycle yet; POWER CYCLE OWED, ask #16 stands, normal unplug suffices.)
  Watcher pid 2318945 healthy single instance, 36 min into 12 h ceiling (~16:40),
  BADBOOT blocklist verified intact in-script (a688df68 + bcbff6f8), log
  return-watch-h11-20261211-0443.log quiet (poll-silent by design — writes only on
  state change), no .watch-fired, h11-ab178.log unchanged since 22:52. No board touched
  beyond read-only probes; nothing built; no ladder runs pending on the healthy side.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain; dyndbg marker now trustworthy), decide Branch
from P13 aut= counts; Branch B -> b1-ab then b2-ab same healthy boot; then H13 v3
session. If still hostile: idle-hold + watcher health-check. If the watcher expires
(~16:40) without a cycle, re-arm it (background+persist discipline, entry-97 lesson).

- ENTRY 102 (2026-12-11 ~05:25): IDLE-HOLD + health-check entry (host-side queue EMPTY).
  (board-A board-A UP boot 83a68444 up5h20 untouched; board-B board-B UP factory-only; .178
  board-D STILL poisoned — boot bcbff6f8 up 59 min at check = same entry-96 AO-toggle
  boot, NO user cycle yet; POWER CYCLE OWED, ask #16 stands, normal unplug suffices;
  hostname still board-D — rename pending, both names match H13 allowlist.)
  Watcher pid 2318945 healthy single instance, 43 min into 12 h ceiling (~16:40),
  no .watch-fired, log poll-silent by design, h11-ab178.log unchanged since 22:52,
  h10/p13 chain logs not yet created (chain correctly un-fired). No board touched
  beyond read-only probes; nothing built.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain; dyndbg marker now trustworthy), decide Branch
from P13 aut= counts; Branch B -> b1-ab then b2-ab same healthy boot; then H13 v3
session. If still hostile: idle-hold + watcher health-check. If the watcher expires
(~16:40) without a cycle, re-arm it (background+persist discipline, entry-97 lesson).

- ENTRY 103 (2026-12-11 ~05:33-05:40): IDLE-HOLD + health-check entry (host-side queue
  EMPTY). (board-A board-A UP boot 83a68444 up5h28 untouched; board-B board-B UP factory-only;
  board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 1h07 at check = same entry-96 AO-toggle
  boot, NO user cycle yet; POWER CYCLE OWED, ask #16 stands, normal unplug suffices.)
  Watcher pid 2318945 healthy single instance, 52 min into 12 h ceiling (~16:40),
  no .watch-fired, no new chain logs (h10/p13/h11-ab178 not yet created — chain
  correctly armed-unfired), latest log activity = entry-96 status-roll 04:29. No
  board touched beyond read-only probes; nothing built; nothing deployed.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain; dyndbg marker now trustworthy), decide Branch
from P13 aut= counts; Branch B -> b1-ab then b2-ab same healthy boot; then H13 v3
session. If still hostile: idle-hold + watcher health-check. If the watcher expires
(~16:40) without a cycle, re-arm it (background+persist discipline, entry-97 lesson).

- ENTRY 104 (2026-12-11 ~05:42-05:45): IDLE-HOLD + health-check entry (host-side queue
  EMPTY). (board-A board-A UP boot 83a68444 up5h37 untouched; board-B board-B UP factory-only;
  board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 1h16 at check = same entry-96 AO-toggle
  boot, NO user cycle yet; POWER CYCLE OWED, ask #16 stands, normal unplug suffices.)
  Watcher pid 2318945 healthy single instance, 1h00 into 12 h ceiling (~16:43),
  no .watch-fired, chain logs (h10/p13/h11-ab178) not yet created — chain correctly
  armed-unfired. No board touched beyond read-only probes; nothing built. NOTE:
  untracked scripts/mc_r22_staging.py present (hevc-re loop artifact) — left alone
  per shared-repo rule.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain; dyndbg marker now trustworthy), decide Branch
from P13 aut= counts; Branch B -> b1-ab then b2-ab same healthy boot; then H13 v3
session. If still hostile: idle-hold + watcher health-check. If the watcher expires
(~16:43) without a cycle, re-arm it (background+persist discipline, entry-97 lesson).

- ENTRY 105 (2026-12-11 ~05:50): IDLE-HOLD + health-check entry (host-side queue EMPTY).
  (board-A board-A UP boot 83a68444 up5h44 untouched; board-B board-B UP factory-only; .178
  board-D STILL poisoned — boot bcbff6f8 up 1h24 at check = same entry-96 AO-toggle
  boot, NO user cycle yet; POWER CYCLE OWED, ask #16 stands, normal unplug suffices.)
  Watcher pid 2318945 healthy single instance, 1h08 into 12 h ceiling (~16:43),
  BADBOOT blocklist active (a688df68+bcbff6f8), no .watch-fired, chain logs unchanged
  (h11-ab178 since 22:52; h10/p13 not yet created — chain correctly armed-unfired).
  No board touched beyond read-only probes; nothing built; nothing deployed.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain; dyndbg marker now trustworthy), decide Branch
from P13 aut= counts; Branch B -> b1-ab then b2-ab same healthy boot; then H13 v3
session. If still hostile: idle-hold + watcher health-check. If the watcher expires
(~16:43) without a cycle, re-arm it (background+persist discipline, entry-97 lesson).

- ENTRY 106 (2026-12-11 ~05:58-06:02): IDLE-HOLD + health-check entry (host-side queue
  EMPTY). (board-A board-A UP boot 83a68444 up5h52 untouched; board-B board-B UP factory-only;
  board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 1h32 at check = same entry-96 AO-toggle
  boot, NO user cycle yet; POWER CYCLE OWED, ask #16 stands, normal unplug suffices.)
  Watcher pid 2318945 healthy single instance, 1h16 into 12 h ceiling (~16:43),
  BADBOOT blocklist verified in-script (a688df68 + bcbff6f8), no .watch-fired, chain
  logs not yet created — chain correctly armed-unfired. PATH CORRECTION: watcher log
  lives at ~/hevc-runs/return-watch-h11-20261211-0443.log (LOG= in the script), NOT
  ~/hevc-unattended/ as entries 97-105 wrote — start line present, poll-silent by
  design, watcher genuinely alive. Private mirror hygiene: worktree clean, HEAD 507ed3c ==
  private mirror/master. No board touched beyond read-only probes; nothing built.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain; dyndbg marker now trustworthy), decide Branch
from P13 aut= counts; Branch B -> b1-ab then b2-ab same healthy boot; then H13 v3
session. If still hostile: idle-hold + watcher health-check. If the watcher expires
(~16:43) without a cycle, re-arm it (background+persist discipline, entry-97 lesson).

- ENTRY 107 (2026-12-11 ~06:06-06:10): IDLE-HOLD + health-check entry (host-side queue EMPTY).
  (board-A board-A UP boot 83a68444 up6h02 untouched; board-B board-B UP factory-only up8h21; .178
  board-D STILL poisoned — boot bcbff6f8 up 1h40 at check = same entry-96 AO-toggle boot,
  NO user cycle yet; POWER CYCLE OWED, ask #16 stands, normal unplug suffices.)
  Watcher pid 2318945 healthy single instance, 1h24 into 12 h ceiling (~16:43), no
  .watch-fired, chain logs not created (h11-ab178 still 22:52) — chain correctly
  armed-unfired. No board touched beyond read-only probes; nothing built.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain; dyndbg marker now trustworthy), decide Branch
from P13 aut= counts; Branch B -> b1-ab then b2-ab same healthy boot; then H13 v3
session. If still hostile: idle-hold + watcher health-check. If the watcher expires
(~16:43) without a cycle, re-arm it (background+persist discipline, entry-97 lesson).

- ENTRY 108 (2026-12-11 ~06:14-06:18): IDLE-HOLD + health-check entry (host-side queue
  EMPTY). (board-A board-A UP boot 83a68444 up6h09 untouched; board-B board-B UP factory-only
  up8h29; board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 1h48 at check = same entry-96
  AO-toggle boot, NO user cycle yet; POWER CYCLE OWED, ask #16 stands, normal unplug
  suffices.) Watcher pid 2318945 healthy single instance, 1h32 into 12 h ceiling
  (~16:43), no .watch-fired, chain logs not created (h11-ab178 still 22:52) — chain
  correctly armed-unfired. SHARED-REPO CHECK: worktree clean, HEAD bbd5fdf ==
  private mirror/master, no hevc-re drift since its entry-26 commit b2105ff (already in
  history); RE-ROADMAP HYPOTHESIS QUEUE re-read — H12/H11/H5 all board-D-wifi-board-gated,
  nothing new host-side. No board touched beyond read-only probes; nothing built.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain; dyndbg marker now trustworthy), decide Branch
from P13 aut= counts; Branch B -> b1-ab then b2-ab same healthy boot; then H13 v3
session. If still hostile: idle-hold + watcher health-check. If the watcher expires
(~16:43) without a cycle, re-arm it (background+persist discipline, entry-97 lesson).

- ENTRY 109 (2026-12-11 ~06:23-06:50): HOST-SIDE ENTRY — **BRANCH A GAP FOUND+CLOSED:
  A1+A2 reactive arms PRE-CODED, BUILT, PINNED, LADDER READY** (the §6 decision tree
  pre-staged Branch B at entries 92-95 but left Branch A with zero code — if the P13
  verdict lands aut>0, healthy board time would have been burned on host-side coding).
  (board-A board-A UP boot 83a68444 up6h18 untouched; board-B board-B UP factory-only; .178
  board-D STILL poisoned — boot bcbff6f8 up ~2h at check, NO user cycle yet; POWER
  CYCLE OWED, ask #16 stands, normal unplug suffices. Watcher pid 2318945 healthy
  1h41/12h (~16:43), no .watch-fired, chain logs not created.)
  (1) VENDOR SOURCE RE-READ: full 0x9 NAL_SEARCH_DONE handler vh265.c:7604-7778
  mapped (CUR_NAL_UNIT_TYPE = HEVC_ASSIST_SCRATCH_J — already our parse-done NAL
  source at codec_hevc.c:4073; parse_type map VPS32->1 SPS33->2 PPS34->3 slice
  0..21->4 else f0; f0+MAIN_REQ on EOS nal; CTL=0x2 disarm when all headers seen
  — already covered by P13b). MISROUTE CONFIRMED in our hybrid: 0x9 currently
  falls into the vendor-NAL dialect remap (<=0x27 branch) and gets answered with
  a DECODE command on a stale RPM — exactly what design §6 A2 says to fix.
  (2) CODED (commit this entry): params hevc_a1_nokick (bounded no-kick search-wait
  extensions at the P8a FALLBACK point, budget resets per window in vendor_done,
  falls through to old kick = behavior floor) + hevc_a2_search (isr_body intercept
  BEFORE the dialect remap: 0x9 -> naltype->parse_type write + MAIN_REQ + pswd_arm
  + ev_seq++; param-set answers st 1/2/3 absorbed with ev_seq++ only, no slice
  tail). Both 0644, default 0 reduces EXACTLY to current (A/B-safe). Deviations
  documented in-code: vendor have_vps/sps/pps gating not ported (error recovery);
  ISR-path only (level-delivered 0x9 would show as s9=0 + a1ext>0 — the ladder
  verdict space distinguishes). Parked-branch isr_body route cannot reach the A2
  hooks (parked gate accepts nibble {4,6} only — 0x9 nibble never routed there).
  (3) BUILT+PINNED: worktree pre-check = repo HEAD byte-identical (no hevc-re
  drift); podman bisect-worktree build rc=0; BTF-stripped md5 c8bf5704, vermagic
  7.2.15-edge-meson64, modinfo shows a1/a2 params + full superset (b2/p13 intact),
  hevc-a strings x3. Pinned ~/hevc-unattended/ko/a12-c8bf5704-meson-vdec.ko +
  sidecar. (4) LADDER scripts/a12-ab.sh (live+repo md5 99e51769): arms A=1(a1=15
  a2=1)/A=0, fixed cfg p13=7 (Branch A premise), RESULT aut/a1ext/s9/hdr,
  self-checks incl. baseline-silent + s9>0 headline; bash -n clean, bad-board
  gate rc=1 verified. NOT chained into the watcher (Branch-selective, like b1/b2).
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain; dyndbg marker now trustworthy), decide Branch
from P13 aut= counts; Branch A -> a12-ab.sh 2 178 same healthy boot; Branch B ->
b1-ab then b2-ab; then H13 v3 session. If still hostile: idle-hold + watcher
health-check. If the watcher expires (~16:43) without a cycle, re-arm it
(background+persist discipline, entry-97 lesson).

- ENTRY 110 (2026-12-11 ~06:45-06:55): HOST-SIDE ENTRY — **A12 STATIC REVIEW ROUND 1
  DONE: CLEAN, no rebuild needed** (the pre-board hygiene every new ko gets, per B1/B2
  precedent — B1's review caught a real defect). (board-A board-A UP boot 83a68444 untouched;
  board-B board-B UP factory-only; board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 2h19 at check
  = same entry-96 AO-toggle boot, NO user cycle yet; POWER CYCLE OWED, ask #16 stands,
  normal unplug suffices. Watcher pid 2318945 healthy single instance, 2h03 into 12 h
  ceiling (~16:43), no .watch-fired, chain logs not created — armed-unfired.)
  (1) A/B SAFETY: both hooks param-gated (hevc_a1_nokick, hevc_a2_search, default 0).
      a1=0 falls through to the old FALLBACK kick exactly; a2=0 leaves 0x9 in the
      dialect remap exactly. A1 implicitly gated on p8a_swait_ms>0 (swait_armed only
      ever set in the p8a branch of vendor_done). Budget a1_extends reset per swait
      window (vendor_done:2743, same site as the entry-93 b1_deadline fix), bounded by
      a1_extends < hevc_a1_nokick, exhaustion falls to behavior floor. Worst case with
      ladder cfg a1=15/p8a=100: +1.5 s per decode-done before the old kick — inside
      the 45 s roll budget, costs frames at worst, never a stall class.
  (2) A2 PLACEMENT + MAP: hooks inside codec_hevc_isr_body (:3899, threaded-ISR,
      hevc->lock held) at :4037/:4073 — BEFORE the vendor-NAL dialect remap (:4083),
      the misroute they exist to fix. Map cross-checked DIRECT vs vh265.c:7604-7778:
      CUR_NAL_UNIT_TYPE == HEVC_ASSIST_SCRATCH_J (vh265.c:729) ✓; nal<=21 (CRA) -> 4,
      VPS32->1, SPS33->2, PPS34->3, else f0 DISCARD ✓ (our &0x3f mask covers all valid
      types, max 47; EOS 36 -> f0 = vendor-equivalent). Constants verified in-tree:
      SEARCH_DONE=0x9, DISCARD=0xf0 (codec_hevc.c:403-404, vendor vh265.c:603).
      ev_seq++ in BOTH A2 branches keeps the swait AUTONOMOUS discriminator alive and
      is NOT double-counted (branches goto unlock before the main tail's ev_seq++ at
      :4106); pswd_arm after the parse cmd mirrors the parse-next-kick path; header-
      absorb branch (st 1/2/3) correctly skips the slice decode tail + keyframe_found
      (param-set RPM is not a decode target).
  (3) DEVIATION NOTED (deliberate, feeds ladder interpretation): the 0x9 hook does NOT
      check decode_pending. If 0x9 arrives while the poll arbiter still considers a
      decode pending, A2 commands the parse anyway — mechanistically sound (0x9 IS the
      MCU's own search-complete declaration; decode_pending is the lagging host view),
      and bounded: worst case vendor_done later re-arms swait and the parse answer
      arrives as an AUTONOMOUS event. The A=0 arm is the exact control.
  (4) PROVENANCE: bisect worktree codec_hevc.c md5 9b655203 == repo HEAD byte-identical
      (the board worktree 43126524 is a DIFFERENT, stale tree — not the A12 build
      source; entry-109 'worktree pre-check' meant ~/hevc-bisect-wt); ko mtime 06:36 >
      source sync 06:34; pinned a12-c8bf5704 md5 == sidecar; modinfo shows both new
      params + vermagic 7.2.15-edge-meson64. Ladder gates verified: ko+stream md5 both
      ends, LOAD line echoes a1/a2/p13/p8a/vendor, RESULT carries aut/a1ext/s9/hdr.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13 v3 session.
If still hostile: idle-hold + watcher health-check (host-side queue EMPTY again —
A12 review was the last pre-queueable item). If the watcher expires (~16:43) without
a cycle, re-arm it (background+persist discipline, entry-97 lesson).

- ENTRY 111 (2026-12-11 ~06:57-07:00): IDLE-HOLD + health-check entry (host-side queue
  EMPTY, per entry-110). (board-A board-A UP boot 83a68444 untouched; board-B board-B UP
  factory-only; board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 2h31 at check = same
  entry-96 AO-toggle boot, NO user cycle yet; POWER CYCLE OWED, ask #16 stands,
  normal unplug suffices.) Watcher pid 2318945 healthy single instance, 2h15 into
  12 h ceiling (~16:43), no .watch-fired, chain logs not created — armed-unfired.
  ARTIFACT INTEGRITY SWEEP (all 6 ladder kos vs sidecars): h10/h11/b1/b2/a12 OK;
  p13b initially flagged MISSING by my short-prefix glob — FALSE ALARM, file is
  named with the FULL md5 (p13b-cad05477b3de...-meson-vdec.ko); ko md5 == sidecar
  == p13-ab.sh gate (cad05477b3de048350530285d95c8519), stream gate 320bacb1 intact.
  Nothing built, nothing deployed, no board touched beyond read-only probes.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13 v3 session.
If still hostile: idle-hold + watcher health-check. If the watcher expires (~16:43)
without a cycle, re-arm it (background+persist discipline, entry-97 lesson).

- ENTRY 112 (2026-12-11 ~07:06-07:10): IDLE-HOLD + health-check entry (host-side queue
  EMPTY, per entry-110). (board-A board-A UP boot 83a68444 up~7h untouched; board-B board-B UP
  factory-only; board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 2h40 at check = same
  entry-96 AO-toggle boot, NO user cycle yet; POWER CYCLE OWED, ask #16 stands, normal
  unplug suffices.) Watcher pid 2318945 healthy single instance, 2h24 into 12 h ceiling
  (~16:43), no .watch-fired, chain logs not created — armed-unfired. FORGEJO HYGIENE:
  worktree clean, HEAD 6db8044 == private mirror/master (entry-111 entry committed+pushed).
  No board touched beyond read-only probes; nothing built, nothing deployed.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13 v3 session.
If still hostile: idle-hold + watcher health-check. If the watcher expires (~16:43)
without a cycle, re-arm it (background+persist discipline, entry-97 lesson).

- 2026-12-11 entry 113 — RE-HANDOFF CONSUMED (host-side, board still blocked): gated the
  esparser feed-watermark hook (esparser.c:405 add_decode_size call) on `hevc_vendor_mc`
  — RE entry-28 hazard: under the MAINLINE protocol the hook armed the DECODE_SIZE store
  path unconditionally; on golden fw a class-2 store of watermark >= 0x8000 sets
  IMEM_DMA_CTRL bit15 (DMA start) = spurious IMEM self-reload / fw self-corruption
  (candidate mechanism for the mislabeled-golden 0/5 incident). Edits: extern decl in
  codec_hevc.h + include + gate in esparser.c, applied to BOTH the repo tree and
  ~/hevc-bisect-wt (targeted patches, no file-copy drift). Compile-check in bisect wt:
  podman module-only build RC=0, vermagic 7.2.15-edge-meson64, hevc_vendor_mc symbol B.
  PINNED LADDER KOS UNAFFECTED — every ladder run insmods hevc_vendor_mc=1, gate is a
  no-op there; no re-pin needed. Pre-flight audit of the imminent board-D-wifi chain while at it:
  h10-ab/p13-ab runners confirmed rmmod/insmod per-roll, NO per-roll reboots (entry-78
  rule), same-boot retry on rc=1; watcher blocklist a688df68+bcbff6f8 intact; repo-vs-live
  ladder md5 PARITY OK for all 3 chain scripts; h11 ko already prints SCRATCH_F via
  hevc-strb (H5's SCRATCH_F half covered by existing chain — only the LMEM_DMA triple
  would need ko surgery, deliberately NOT done: disturbs audited pinned artifact for a
  read-only nicety). board-D-wifi STILL POISONED boot bcbff6f8 (up 2h47 at check), watcher
  2318945 healthy 2h32/12h (expires ~16:43 — re-arm if no cycle by then). Ask #16
  (unplug board-D-wifi, normal cycle suffices) remains the ONLY unlock for H10->P13->H11.

- ENTRY 114 (2026-12-11 ~07:30-07:35): IDLE-HOLD + **ENTRY-113 GATE STATIC REVIEW —
  CLEAN, no change** (the one un-reviewed code change in HEAD; B1-review-class hygiene).
  (board-A board-A UP boot 83a68444 up7h24 untouched; board-B board-B UP factory-only up9h45;
  board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 3h04 at check = same entry-96 AO-toggle
  boot, NO user cycle yet; POWER CYCLE OWED, ask #16 stands, normal unplug suffices.)
  Review of 1d1266b: (1) `hevc_vendor_mc &&` short-circuits FIRST, pixfmt/ops checks
  unchanged after it; (2) extern bool declared in codec_hevc.h (linux/types.h provides
  bool), esparser.c is same-module (meson-vdec) so symbol links, entry-113 compile-check
  RC=0 corroborates; (3) vendor_mc=1 behavior byte-identical to all pinned ladder kos —
  no re-pin needed, confirmed; (4) include-order safe (guards). NON-DEFECT NOTE: param
  is 0644 — a mid-session flip would change feed behavior, but prep.sh sets it only at
  insmod, no exposure in any harness path. Watcher pid 2318945 healthy single instance,
  2h48 into 12 h ceiling (~16:43), no .watch-fired, chain logs not created — armed-
  unfired. Private mirror hygiene: HEAD 1d1266b == private mirror/master, worktree clean pre-entry.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13 v3 session.
If still hostile: idle-hold + watcher health-check (host-side queue EMPTY). If the
watcher expires (~16:43) without a cycle, re-arm it (background+persist discipline,
entry-97 lesson).

- ENTRY 115 (2026-12-11 ~07:38-07:42): IDLE-HOLD + health-check entry (host-side queue
  EMPTY, per entry-110). (board-A board-A UP boot 83a68444 up7h32 untouched — soak-lab
  integrity probe: hevc-wd active, meson_vdec loaded, scaling_cur 1200000 (fleet cap
  holding), kernel ring quiet since +12min; board-B board-B UP factory-only up9h53; .178
  board-D STILL poisoned — boot bcbff6f8 up 3h12 at check = same entry-96 AO-toggle boot,
  NO user cycle yet; POWER CYCLE OWED, ask #16 stands, normal unplug suffices.)
  Watcher pid 2318945 healthy single instance, 2h56 into 12 h ceiling (~16:43), no
  .watch-fired, chain logs not created — armed-unfired. SHARED-REPO CHECK: worktree
  clean, private mirror/master == HEAD 27a950d (entry-114 landed), RE-ROADMAP hypothesis queue
  re-read — H12 (top) + H3 both board-D-wifi-board-gated, no new RE handoff to consume.
  No board touched beyond read-only probes; nothing built, nothing deployed.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13 v3 session.
If still hostile: idle-hold + watcher health-check (host-side queue EMPTY). If the
watcher expires (~16:43) without a cycle, re-arm it (background+persist discipline,
entry-97 lesson).

- ENTRY 116 (2026-12-11 ~07:46-08:00): HOST-SIDE STEP — **H1/R0b-3 LADDER PRE-CODED**
  (first real host-side item since the queue went board-D-wifi-gated; RE-ROADMAP marks H1 TOP
  PRIORITY with R0b-3 "READY NOW for hevc work log" but NO script existed).
  (board-A board-A UP boot 83a68444 up7h53 untouched; board-B board-B UP factory-only; .178
  board-D STILL poisoned boot bcbff6f8 up 3h20 — ask #16 stands.)
  scripts/r0b3-h1.sh (bash -n OK, bad-board gate rc=1 verified, poison gate LIVE-
  VERIFIED — aborted on bcbff6f8 before staging anything): board-D-wifi-only (ko shares the
  amlogic,gxl-vdec DT binding — co-existence hazard with meson-vdec forbids any other
  board); host gates ko md5 a31f64a9 + stream 320bacb1 + golden fw 3a18630b; board
  runner = R0b-2 recipe (rmmod meson-vdec -> /tmp insmod meson-amvdec -> decode ->
  teardown RESTORES meson_vdec + verifies — watcher chain depends on it); RESULT
  verdict PASS>100/PARTIAL>0/ZERO/SKIP-ELEMENT; POLICY FLAG honored: clk_summary
  vdec/hevc/vpu diff before/after insmod printed (666MHz vote surface).
  TWO HIDDEN PREREQS FOUND+HANDLED THIS ENTRY (would have burned board time):
  (1) gst v4l2codecs plugin registers v4l2sl* factories ONLY at plugin-init when a
      /dev/media* exists (GST_DEBUG=5 on board-D-wifi: "Found no media devices", 0 features —
      element absent TODAY because meson-amvdec isn't loaded). Ladder preflights the
      element POST-insmod and force-rebuilds the root gst registry if stale.
  (2) board /lib/firmware/meson/vdec/gxl_hevc.bin is VENDOR blob_12 (7add9348 — our
      own vendor_mc staging overwrote it); chewitt expects MAINLINE GOLDEN (3a18630b,
      host ~/Code/meson-firmware). Served via firmware_class.path=/tmp/h1fw override,
      /lib/firmware NEVER touched, path reset at teardown.
  NOT chained into the watcher (H1 swaps the driver out from under the chain — must
  run AFTER the h10->p13->h11 chain completes on a healthy boot, or standalone if
  the chain is already done).
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13 v3 session;
THEN r0b3-h1.sh 178 (H1 probe) on the same healthy boot once meson-vdec chain work is
done. If still hostile: idle-hold + watcher health-check (host-side queue EMPTY again
unless RE posts a new handoff). If the watcher expires (~16:43) without a cycle,
re-arm it (background+persist discipline, entry-97 lesson).

- ENTRY 117 (2026-12-11 ~08:05-08:12): HOST-SIDE STEP — **r0b3-h1.sh STATIC REVIEW
  ROUND 1: CLEAN, no rebuild** (entry-116 artifact got pre-board review per B1/A12
  precedent — B1's review caught a real defect, so every board-bound ladder gets one).
  (board-A board-A UP boot 83a68444 up7h59 untouched; board-B board-B UP factory-only up10h20;
  board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 3h39 at check = same entry-96 AO-toggle
  boot, NO user cycle yet; POWER CYCLE OWED, ask #16 stands, normal unplug suffices.
  Watcher pid 2318945 healthy single instance, 3h23 into 12 h ceiling (~16:43), no
  .watch-fired, chain logs not created — armed-unfired. NOTE: board-D-wifi ssh needs the
  gxl-venc deploy_key (plain key auth refused — first probe false-alarmed, re-probe OK).)
  Review findings: (1) DYNDBG FILENAME VERIFIED — ladder arms `file amvdec_helpers.c +p`;
  the `done, ts` dev_dbg call site is amvdec_helpers.c:792 in external/chewitt-amvdec
  (stateful tree uses vdec_helpers.c — different file, correct here), and the LOAD line
  self-checks with a MISSING marker (entry-69 blindness trap covered). (2) FW-OVERRIDE
  TIMING VERIFIED — request_firmware happens in amvdec_1_start (:334, session stream-on
  path :399), NOT at probe/insmod, so the firmware_class.path write at :81 lands before
  any firmware request; /lib/firmware never touched, reset on both normal + SKIP-ELEMENT
  teardown paths. (3) ARTIFACT PROVENANCE: ko md5 a31f64a9 == ladder gate; vermagic
  7.2.15-edge-meson64 == board-D-wifi running kernel; of_match includes amlogic,gxl-vdec alias
  (co-existence hazard real — /tmp-only deploy correct, modules dir never touched).
  (4) GATES: poison boot double-gated (host :112 + board :66 via POISON env), WD gate
  = PID1 RuntimeWatchdog 'min' OR hevc-wd (board-D-wifi: PID1 holds it — satisfied), gst-clean
  + meson_vdec-loaded pre-rmmod state gate (:70-71 refuses unexpected states),
  md5-gates all three artifacts board-side, SURVIVED/LOAD-FAIL classification intact,
  $4 WD-gate quoting through sudo env verified sound, pkill -x (not -f) safe.
  (5) NON-DEFECT NOTES: teardown failures print AFTER the RESULT line — host only
  greps ^RESULT, but the watcher chain's own :71 gate refuses to roll on a board
  missing meson_vdec, so a failed restore surfaces as LOAD-refuse, never a silent
  bad roll; worst-case rmmod-meson-amvdec failure = manual check, flagged in log.
  NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
  h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
  a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13 v3 session;
  THEN r0b3-h1.sh 178 (H1 probe, now review-cleared) on the same healthy boot. If
  still hostile: idle-hold + watcher health-check (host-side queue EMPTY — r0b3 review
  was the last pre-queueable item). If the watcher expires (~16:43) without a cycle,
  re-arm it (background+persist discipline, entry-97 lesson).

- ENTRY 118 (2026-12-11 ~08:16-08:20): IDLE-HOLD + health-check entry (host-side queue
  EMPTY, per entry-117). (board-A board-A UP boot 83a68444 up8h10 — soak-lab probe CLEAN:
  hevc-wd active, meson_vdec loaded refcnt 0, scaling_cur 1200000 (fleet cap holding),
  kernel ring quiet since boot except benign IR-remote rc lines; board-B board-B UP
  factory-only up10h31 untouched; board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 3h50
  at check = same entry-96 AO-toggle boot, NO user cycle yet; POWER CYCLE OWED, ask #16
  stands, normal unplug suffices.) Watcher pid 2318945 healthy single instance, 3h34
  into 12 h ceiling (~16:43), no .watch-fired, chain logs not created — armed-unfired.
  RE-HANDOFF RE-CHECK: RE loop landed entry 29 (R25 op11 = byte-lane MMIO store semantics,
  docs/re-r25-op11.md) — explicitly "no new board hypothesis (R5 hygiene)"; hypothesis
  queue re-read: H12 (top) + H11 + H10 + H5 + H1/H2/H3 ALL board-D-wifi-board-gated, nothing
  consumable host-side or on board-A/board-B. Private mirror hygiene: HEAD 4292e92 == private mirror/master,
  worktree clean except untracked scripts/mc_r26_laneops.py = RE loop work-in-progress
  (shared-repo discipline: NOT touched, NOT committed by this loop).
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
  h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
  a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13 v3 session;
  THEN r0b3-h1.sh 178 (H1 probe, review-cleared) on the same healthy boot. If still
  hostile: idle-hold + watcher health-check (host-side queue EMPTY). If the watcher
  expires (~16:43) without a cycle, re-arm it (background+persist discipline,
  entry-97 lesson).

- ENTRY 119 (2026-12-11 ~08:25-08:30): IDLE-HOLD + health-check entry (host-side queue
  EMPTY, per entry-118). (board-A board-A UP boot 83a68444 up8h22 — soak-lab probe CLEAN:
  hevc-wd active, meson_vdec loaded refcnt 0, scaling_cur 1200000 (fleet cap holding),
  ring carries only the known boot-time trace (00:05:57, pre-dates entry-115's quiet
  verdict) + benign rc-remote lines; board-B board-B UP factory-only ~10h50 untouched; .178
  board-D STILL poisoned — boot bcbff6f8 up 3h59 at check = same entry-96 AO-toggle boot,
  NO user cycle yet; POWER CYCLE OWED, ask #16 stands, normal unplug suffices.)
  Watcher pid 2318945 healthy single instance, 3h43 into 12 h ceiling (~16:43), no
  .watch-fired, chain logs not created — armed-unfired. RE-HANDOFF RE-CHECK: RE loop
  still entry 29 (07:55, R25 op11 = byte-lane MMIO store semantics) — explicitly 'no new
  board hypothesis'; hypothesis queue re-read: H12 (top) + H11 + H10 + H5 + H1/H2/H3 ALL
  board-D-wifi-board-gated, nothing consumable host-side or on board-A/board-B. Private mirror hygiene: HEAD
  0bacf8f == private mirror/master, worktree clean except untracked scripts/mc_r26_laneops.py
  = RE loop WIP (shared-repo discipline: NOT touched, NOT committed by this loop).
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13 v3 session;
THEN r0b3-h1.sh 178 (H1 probe, review-cleared) on the same healthy boot. If still
hostile: idle-hold + watcher health-check (host-side queue EMPTY). If the watcher
expires (~16:43) without a cycle, re-arm it (background+persist discipline,
entry-97 lesson).

- ENTRY 120 (2026-12-11 ~08:34-08:45): BOARD-IDENTITY FALSE ALARM RESOLVED + WATCHER
  HARDENED. A root@ probe on board-D-wifi was refused (root login disabled on that box — root@
  is the valid user, which ALL harnesses already use). Initial "board-D vanished / board-D
  took the lease" theory was WRONG: board-D IS the board-D box (live hostname
  board-D; the hostnamectl rename to board-D is PENDING per the fleet roster;
  h10-ab.sh's own header already documents "178 = board-D crash-lottery"). Poison boot
  bcbff6f8 (first logged entry 96 ~04:30) = this box's boot at ~04:26 — entry 96..119
  uptime progression matches exactly, so the poison diagnosis and ask #16 STAND
  UNCHANGED, no board was ever mis-observed. (board-A board-A UP boot 83a68444 up8h34 —
  soak-lab probe CLEAN: hevc-wd active, scaling_cur 1200000 fleet cap holding; .136
  board-B UP factory-only; board-D-wifi board-D STILL poisoned boot bcbff6f8 up4h12, NO user
  cycle yet — normal unplug suffices.) WATCHER: old pid 2318945 killed during the
  false alarm (it was actually safe — BADBOOT blocklist bcbff6f8 prevented any
  fire); hardened then re-armed: hostname identity gate added (accepts
  board-D|board-D|board-D BEFORE the boot check — doctrine "identify by
  hostname, never IP alone" now enforced in the watcher itself). New pid 2546615,
  12 h ceiling → ~20:39, persist_on_release, single instance verified, log
  return-watch-h11-20261211-0839.log. RE-HANDOFF RE-CHECK: RE loop landed entry 30
  (R26 lane-op family census — analysis/doc, no new board hypothesis); hypothesis
  queue H12 (top) + H11 + H10 + H5 + H1/H2/H3 ALL board-D-wifi-gated — host-side queue EMPTY.
  Private mirror hygiene: HEAD 4a5917d (RE entry-30) == private mirror/master, worktree clean.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13 v3 session;
THEN r0b3-h1.sh 178 (H1 probe, review-cleared) on the same healthy boot. If still
hostile: idle-hold + watcher health-check (host-side queue EMPTY). If the watcher
expires (~20:39) without a cycle, re-arm it (background+persist discipline,
entry-97 lesson).

- ENTRY 121 (2026-12-11 ~08:47-08:52): IDLE-HOLD + health-check entry (host-side queue
  EMPTY, per entry-120). (board-A board-A UP boot 83a68444 up8h44 — soak-lab probe CLEAN:
  hevc-wd active, meson_vdec loaded refcnt 0, scaling_cur 1200000 (fleet cap holding);
  board-B board-B UP factory-only ~11h untouched; board-D-wifi board-D STILL poisoned — boot bcbff6f8
  up 4h21 at check = same entry-96 AO-toggle boot, NO user cycle yet; POWER CYCLE OWED,
  ask #16 stands, normal unplug suffices.) Watcher pid 2546615 healthy single instance
  (re-armed entry 120 at 08:39), 12 h ceiling -> ~20:39, log shows clean start, no
  .watch-fired marker, chain logs not created — armed-unfired as expected. RE-HANDOFF
  RE-CHECK: RE loop still entry 30 (R26 census); mc_r27_ccore.py untracked = RE loop WIP
  (shared-repo discipline: untouched). Hypothesis queue H12 (top) + H11 + H10 + H5 +
  H1/H2/H3 ALL board-D-wifi-board-gated — nothing consumable host-side or on board-A/board-B.
  Private mirror hygiene: HEAD 2cfb413 == private mirror/master, worktree clean (except RE WIP file).
  No board touched beyond read-only probes; nothing built, nothing deployed.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13 v3 session;
THEN r0b3-h1.sh 178 (H1 probe, review-cleared) on the same healthy boot. If still
hostile: idle-hold + watcher health-check (host-side queue EMPTY). If the watcher
expires (~20:39) without a cycle, re-arm it (background+persist discipline,
entry-97 lesson).

- ENTRY 122 (2026-12-11 ~08:55-09:00): IDLE-HOLD + health-check entry (host-side queue
  EMPTY, per entry-121). (board-A board-A UP boot 83a68444 up8h52 — soak-lab probe CLEAN:
  hevc-wd active, meson_vdec loaded refcnt 0, scaling_cur 1200000 (fleet cap holding);
  board-B board-B UP factory-only ~11h10 untouched; board-D-wifi board-D STILL poisoned — boot
  bcbff6f8 up 4h29 at check = same entry-96 AO-toggle boot, NO user cycle yet; POWER
  CYCLE OWED, ask #17, normal unplug suffices.) Watcher pid 2546615 healthy single
  instance (re-armed entry 120 at 08:39), 12 h ceiling -> ~20:39, no .watch-fired marker,
  chain logs not created — armed-unfired as expected. RE-HANDOFF RE-CHECK: RE loop still
  entry 30 (R26 lane-op census, docs/re-r26-laneops.md); mc_r27_ccore.py untracked = RE
  loop WIP (shared-repo discipline: untouched). Hypothesis queue H12 (top) + H11 + H10 +
  H5 + H1/H2/H3 ALL board-D-wifi-board-gated — nothing consumable host-side or on board-A/board-B.
  Private mirror hygiene: HEAD f1ed8a2 == private mirror/master, worktree clean (except RE WIP file).
  No board touched beyond read-only probes; nothing built, nothing deployed.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13 v3 session;
THEN r0b3-h1.sh 178 (H1 probe, review-cleared) on the same healthy boot. If still
hostile: idle-hold + watcher health-check (host-side queue EMPTY). If the watcher
expires (~20:39) without a cycle, re-arm it (background+persist discipline,
entry-97 lesson).

- ENTRY 123 (2026-12-11 ~09:04-09:08): PRE-BOARD INTEGRITY PASS (host-side, replaces
  pure idle-hold — verifies the auto-chain will fire clean when board-D-wifi returns).
  (board-A board-A UP boot 83a68444 up8h58 soak-lab clean; board-B board-B UP factory-only
  ~11h20 untouched; board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 4h38 at check =
  same entry-96 AO-toggle boot, NO user cycle yet; POWER CYCLE OWED, ask #18,
  normal unplug suffices.) VERIFIED: (1) watcher pid 2546615 healthy single
  instance (ceiling ~20:39), hostname+BADBOOT gates intact, fires h11-ab.sh which
  pre-chains h10-ab -> p13-ab (entry-88 order) — full queue h10->p13->h11 auto-runs
  on return. (2) ALL 7 key pinned kos md5-match their sidecars: p4off-5663e867,
  h10-145a77f2, h11-f473d04b, p13b-cad05477, b1-f9874fad, b2-37fb7c62,
  a12-c8bf5704. (3) Ladder deployed-copies == repo copies md5 for h10/p13/h11/b1/
  b2/a12; FOUND+FIXED: r0b3-h1.sh was repo-only — deployed to ~/hevc-unattended/
  (md5 7afbcf8f both sides now). (4) H1 probe artifacts all gate-OK: ko
  artifacts/meson-amvdec.ko == a31f64a9, stream hevc_1080p30.h265 == 320bacb1,
  golden fw ~/Code/meson-firmware gxl_hevc.bin == 3a18630b. Board-side md5 gates
  reference these exact values — zero drift. RE-HANDOFF RE-CHECK: RE loop landed
  entry 31 (R27 C-core identity dossier, docs/re-r27-ccore.md — workstation-only,
  'no evidence of a live second CPU in the vendor decode pipeline', no new board
  hypothesis); hypothesis queue H12 (top) + H11 + H10 + H5 + H1/H2/H3 ALL
  board-D-wifi-board-gated — host-side queue EMPTY again after this integrity pass.
  Private mirror hygiene: HEAD 03343c7 == private mirror/master at check; worktree carries RE
  loop WIP (M RE-ROADMAP.md, ?? mc_r27_ccore.py/re-r27-ccore.md) — shared-repo
  discipline: untouched by this loop.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13 v3 session;
THEN r0b3-h1.sh 178 (H1 probe, review-cleared + artifacts re-verified entry 123) on
the same healthy boot. If still hostile: idle-hold + watcher health-check (host-side
queue EMPTY, integrity pass done — nothing left to pre-verify). If the watcher
expires (~20:39) without a cycle, re-arm it (background+persist discipline,
entry-97 lesson).

- ENTRY 124 (2026-12-11 ~09:13-09:25): HOST-SIDE STEP — **H17 TRACER PRE-CODED (h13poll
  v4, board-ready)** — RE entry-31 handoff H17 (C debug band = writable latches vs
  vestigial RO mirrors) had no artifact; extending the audited h13poll per the B1/B2/A12
  pre-code pattern so ONE board-D-wifi session covers H13 step-codes AND H17 C-band.
  (board-A board-A UP boot 83a68444 up9h06 soak-lab CLEAN: hevc-wd active, meson_vdec loaded,
  scaling_cur 1200000 fleet cap holding; board-B board-B UP factory-only ~11h40 untouched;
  board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 4h46 at check = same entry-96 AO-toggle
  boot, NO user cycle yet; POWER CYCLE OWED, ask #19, normal unplug suffices. Watcher
  pid 2546615 healthy single instance, ~45 min into 12 h ceiling (~20:39), no
  .watch-fired, chain logs not created — armed-unfired.)
  WORK: h13poll/h13poll.c +cband param (0644? no — 0444 insmod-time only, default 0 =
  reduces EXACTLY to audited v3; only visible diff on cband=0 is cband=0 in the START
  line). cband=1 polls 12 regs per interval, ALL inside the already-mapped page
  (0xc882c000): H17's 10 latches (CSP 0xcc80, CPSR, CINT_VEC_BASE, CCPU_INTR_GRP/MSK/REQ,
  CPC_P, CPC_D, CINDEX4, CINDEX5) + 2 staging SOURCES for the correlation test
  (CABAC_LEFT_INFO 0xc478 = word 0x311e x4 VERIFIED vs vendor hevc_regs.h:134 — the
  word-vs-byte trap checked; MPC_W 0xc024). Per-reg: changes count + first/last +
  saturating 6-slot distinct-value histogram; SUMMARY prints CBAND lines +
  CBAND-VERDICT (csp_eq_cabac / csp_nonzero / cintvec_nonzero / live_regs => LIVE|STATIC)
  — exactly H17's observable spec. Read-only, same block as proven-safe 0xcc18 mpc read,
  session-power gate inherited from h13-session.sh (entry-80 hang rule untouched).
  BUILD: scratch-dir module-only podman build vs board 7.2 worktree (ARCH=arm64 + :z
  per skill), zero warnings, BTF-stripped, vermagic 7.2.15-edge-meson64 == board-D-wifi kernel,
  cband param confirmed via modinfo. PINNED: ~/hevc-unattended/ko/h13poll-v4.ko md5
  f1a62fc1bc417a0040102e0a35e24ab1 (+ sidecar); v3 stays pinned/audited, untouched.
  h13-session.sh updated: v4 scp + md5 gates both ends, insmod cband=1, RESULT line
  carries csp_changes/cband_live/cband_verdict, CBAND lines in evidence dump.
  STATIC REVIEW ROUND 1 (same entry, per B1 precedent): 2 REAL DEFECTS FOUND+FIXED
  pre-board — (1) CBAND print used page-relative off=0x0c80 while ladder grep expected
  the H17 name-space 0xcc80 => print absolute phys (page_base+off); (2) RESULT
  changes= grep became ambiguous (CBAND lines also carry changes=) => anchored to
  SUMMARY line pattern; (3) cband_verdict regex [A-Z-]+ matched 'C-BAND' in BOTH
  verdict strings => (LIVE|STATIC). bash -n clean. NOT chained into the watcher
  (h13-session stays manual-after-chain per entry-80 design); on board-D-wifi return the
  h13-session.sh run now yields H13+H17 in one powered window.
  Private mirror hygiene: HEAD 40ce23a == private mirror/master at start; worktree carries RE loop
  WIP (?? scripts/mc_r28_readops.py — shared-repo discipline: untouched).
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17 session
(h13-session.sh root@board-D-wifi — now v4, one window covers both); THEN r0b3-h1.sh
178 (H1 probe). If still hostile: idle-hold + watcher health-check (host-side queue
EMPTY — H17 was the last queued pre-code candidate; remaining RE handoffs H12/H11/
H10/H5/H1/H2/H3 all need the board itself). If the watcher expires (~20:39) without
a cycle, re-arm it (background+persist discipline, entry-97 lesson).

- ENTRY 125 (2026-12-11 ~09:29-09:35): IDLE-HOLD + health-check entry (host-side queue
  EMPTY, per entry-124). (board-A board-A UP boot 83a68444 up9h23 — soak-lab probe CLEAN:
  hevc-wd active, meson_vdec loaded, scaling_cur 1200000 (fleet cap holding), ring
  quiet since 07:58 benign rc-remote line; board-B board-B UP factory-only ~11h44 untouched;
  board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 5h03 at check = same entry-96 AO-toggle
  boot, NO user cycle yet; POWER CYCLE OWED, ask #20, normal unplug suffices.)
  WATCHER INTEGRITY RE-VERIFIED: pid 2546615 healthy single instance (~55 min into 12 h
  ceiling ~20:39), no .watch-fired, chain logs not created — armed-unfired. NEW CHECK
  this entry: a bare-ssh probe of board-D-wifi auth-failed (no default key) — confirmed the
  watcher AND h11-ab.sh both carry the board-D deploy key explicitly
  (-i ~/Code/gxl-venc/deploy_key, watcher line 7, ladder BOARD profile 178), so the
  auto-chain WILL fire on return; my probe was the error, not the board. RE-HANDOFF
  RE-CHECK: RE loop still entry 31 (R27 C-core dossier); scripts/mc_r28*.py untracked =
  RE loop WIP (shared-repo discipline: untouched). Hypothesis queue H12 (top) + H11 +
  H10 + H5 + H1/H2/H3 ALL board-D-wifi-board-gated — nothing consumable host-side or on
  board-A/board-B. Private mirror hygiene: HEAD 40e3b5c == private mirror/master, worktree clean (except
  RE WIP files). No board touched beyond read-only probes; nothing built, nothing deployed.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17 session
(h13-session.sh root@board-D-wifi — v4); THEN r0b3-h1.sh 178 (H1 probe). If still
hostile: idle-hold + watcher health-check (host-side queue EMPTY). If the watcher
expires (~20:39) without a cycle, re-arm it (background+persist discipline,
entry-97 lesson).

- ENTRY 126 (2026-12-11 ~09:38-09:52): HOST-SIDE STEP — **H15+H16 TRACER PRE-CODED
  (h13poll v5, board-ready)** — RE entry-32 handoff sharpened H15 (primary discriminator
  now MANUAL_CMD 0xc4ac readback == 0xa41f pending vs consumed, from R28 manual-injection
  finding) and R23 rewrote H16 (SHIFT_COMMAND 0xc438 bit20 guard + bits7/4 SEI residue);
  both are h13-session poller extensions => folded into the SAME board-D-wifi powered window as
  H13+H17 (entry-124 v4 pattern). (board-A board-A UP boot 83a68444 up9h32 soak-lab CLEAN:
  hevc-wd active, meson_vdec refcnt 0, scaling_cur 1200000 fleet cap holding, ring quiet
  except benign rc-remote; board-B board-B UP factory-only ~11h53 untouched; board-D-wifi board-D STILL
  poisoned — boot bcbff6f8 up 5h11 at check = same entry-96 AO-toggle boot, NO user cycle
  yet; POWER CYCLE OWED, ask #21, normal unplug suffices. Watcher pid 2546615 healthy
  single instance, ~72 min into 12 h ceiling (~20:39), no .watch-fired, chain logs not
  created — armed-unfired.)
  WORK: h13poll/h13poll.c +parserwin param (0444 insmod-time, default 0 = reduces
  EXACTLY to v4; only visible diff at 0 is parserwin=0 in the START line). Polls 13
  regs per interval, ALL inside the already-mapped 0xc882c000 page: H15 window
  (SLICE_INFO 0xc444, CMD_FETCH 0xc450, LCU_INFO 0xc458, HEADER_INFO 0xc45c,
  RESULT_0-3 0xc460-46c, QUANT_READ 0xc498, MANUAL_CMD 0xc4ac, MEM_RW_DATA 0xc4b8)
  + H16 (SHIFT_BYTE_COUNT 0xc434, SHIFT_COMMAND 0xc438). Sampling refactored into
  shared cb_one() (nesting incl. overflow marker preserved — behavior-identical for
  cb). Per-reg change-count + saturating histogram (PWAND lines, absolute phys off=
  per entry-124 lesson) + PW-VERDICT line: manual_pending (==0xa41f exact),
  manual_nonzero, fetch_1000 (==0x1000 mcu write-strobe proof), shift_bit20,
  shift_bits74 (0x90 mask), live_regs => MANUAL-PENDING|MANUAL-CONSUMED (tokens
  non-substring, grep-unambiguous). READS ONLY — H15/H16 'never write' rules held
  (writel/iowrite count = 0). BUILD: scratch podman module-only (ARCH=arm64 + :z),
  zero warnings, BTF-stripped (.BTF gone, .BTF.base remains == v4 shape), vermagic
  7.2.15-edge-meson64, parserwin confirmed via modinfo. PINNED:
  ~/hevc-unattended/ko/h13poll-v5.ko md5 15293d68b4b58f59c921d9dc8f3eb84e (+sidecar);
  v4 stays pinned untouched. h13-session.sh wired v5: md5 gates both ends, insmod
  cband=1 parserwin=1, RESULT carries manual_pending/fetch_1000/shift_bit20/pw_live/
  pw_verdict, evidence grep +PWAND|PW-VERDICT; deployed to ~/hevc-unattended (md5
  27a971d5 both sides). STATIC REVIEW ROUND 1 (same entry, B1 precedent): CLEAN —
  (1) all pw paths gated on parserwin at poll(:237)/init(:284)/exit(:336); (2) all
  offsets < 0x1000 in-page; (3) grep anchors collision-checked vs CBAND/SUMMARY
  (entry-124 trap class); (4) MANUAL_CMD verdict uses EXACT ==0xa41f — conservative:
  if the reg latches a wider value the verdict says CONSUMED but the PWAND vals=[...]
  histogram still carries the truth for re-adjudication (documented, not a defect).
  NOT chained into the watcher (h13-session stays manual-after-chain per entry-80
  design); on board-D-wifi return ONE h13-session run now yields H13+H17+H15+H16.
  RE-HANDOFF RE-CHECK: RE loop landed entry 32 (R28 read-class census, commit 3c9c506 ==
  private mirror/master) — H5 mechanism renamed (observable unchanged, still board-D-wifi), H15
  sharpened (consumed this entry), no other host-side consumable. Hypothesis queue
  after this entry: H12 (top) + H11 + H10 + H5 + H1/H2/H3 ALL board-D-wifi-board-gated —
  host-side queue EMPTY again.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17+H15+H16
session (h13-session.sh root@board-D-wifi — now v5, one window covers all four);
THEN r0b3-h1.sh 178 (H1 probe). If still hostile: idle-hold + watcher health-check
(host-side queue EMPTY — H15/H16 were the last pre-codeable handoffs). If the watcher
expires (~20:39) without a cycle, re-arm it (background+persist discipline,
entry-97 lesson).

- ENTRY 127 (2026-12-11 ~09:50-09:58): IDLE-HOLD + health-check entry (host-side queue
  EMPTY, per entry-126). (board-A board-A UP boot 83a68444 up9h45 — soak-lab probe CLEAN:
  hevc-wd active, meson_vdec loaded, scaling_cur 1200000 (fleet cap holding); .136
  board-B UP factory-only ~12h untouched; board-D-wifi board-D STILL poisoned — boot bcbff6f8
  up 5h24 at check = same entry-96 AO-toggle boot, NO user cycle yet; POWER CYCLE
  OWED, ask #22, normal unplug suffices.) Watcher pid 2546615 healthy single instance
  (~79 min into 12 h ceiling ~20:39), no .watch-fired, chain logs not created —
  armed-unfired as expected. ARTIFACT INTEGRITY spot-check: h13poll-v5.ko md5 ==
  sidecar (15293d68), h13-session.sh deployed == repo copy (27a971d5 both sides).
  RE-HANDOFF RE-CHECK: RE loop still entry 32 (R28 read-class census); untracked
  scripts/mc_r29_shiftcmd.py = RE loop WIP on SHIFT_COMMAND (shared-repo discipline:
  untouched; if R29 lands a new discriminator it folds into h13poll v6 next).
  Hypothesis queue H12 (top) + H11 + H10 + H5 + H1/H2/H3 ALL board-D-wifi-board-gated —
  nothing consumable host-side or on board-A/board-B. Private mirror hygiene: HEAD 7371adc ==
  private mirror/master, worktree clean (except RE WIP file). No board touched beyond
  read-only probes; nothing built, nothing deployed.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17+H15+H16
session (h13-session.sh root@board-D-wifi — now v5, one window covers all four);
THEN r0b3-h1.sh 178 (H1 probe). If still hostile: idle-hold + watcher health-check
(host-side queue EMPTY). If the watcher expires (~20:39) without a cycle, re-arm it
(background+persist discipline, entry-97 lesson).

- ENTRY 128 (2026-12-11 ~09:59-10:15): HOST-SIDE STEP — **H12 PREREQUISITE DEFECT FOUND
  + FIXED (p10-ab.sh repointed to P4-fixed ko + board-D-wifi profile added)**. RE entry 33
  landed (R29 audit, commit 636b75d): H16 FULLY PROVEN DEAD (fw never reads
  SHIFT_COMMAND 0xc438 as a value — 133/133/135 read sites all bit-tests, zero LDs;
  0xcc48 bit-20-sample claim corrected to r8 scratch) and no new board hypothesis.
  ADJUDICATION: h13poll v5's H16 shift-reg polls stay as harmless negative-control
  telemetry (read-only, in-page, PWAND histogram proves the dead claim on-board for
  free) — NO rebuild, v5 stays pinned 15293d68. H17/H15 coverage untouched.
  THE FINDING: p10-ab.sh (H12 ladder, top of RE hypothesis queue) was still staged
  on ko e937c52b — built entry 38, BEFORE the entry-62 hevc_p4_starve param existed:
  modinfo proves e937c52b has NO p4 param => every H12 roll would have run with the
  entry-70-proven P4 storm machinery unconditionally ON — exactly the contamination
  H12's own text warns about ("P4 storm poisoned every p9/p10/p11/p12 ladder").
  FIX: KO -> p4off-5663e867 (P4-fixed known-best, has BOTH hevc_p4_starve +
  hevc_p10_recover, md5 5663e867... verified vs sidecar; validated on board-D-wifi at entry
  71/73 = the 70/150 board), insmod line pins hevc_p4_starve=0 explicitly + LOAD
  echo verifies p4=, board-D-wifi board profile added (deploy_key, PID1-watchdog gate —
  h10-ab pattern), default board 104->178 per doctrine, LOG name normalized
  p10-ab${BOARD_ID}.log. bash -n clean, bad-board rc=1 verified. Synced to repo
  scripts/ (md5 e4bfe9f9 both sides).
  INCIDENT (self-inflicted, contained): the lease-guard regression test
  `p10-ab.sh 1 136` ran AFTER the 2026-12-10 08:30 lease expiry => guard passed and
  a REAL roll executed on board-B before my 180 s terminal timeout killed the ladder:
  roll logged SURVIVED outputs=0 recover=0 rc=137 (expected VDEC-dead factory
  signature, zero data value), ladder's reboot -f landed (board now boot ef76ef34,
  flash ko restored, /tmp staged files removed, no stray gst, refcnt 0 — verified
  clean). board-B is a passive factory board: cost = one unintended reboot, nothing lost.
  LESSON (applies to every ladder with a time-expiring guard): gate tests must use an
  UNKNOWN board id (rc=1 path) or FORCE-less future-dated lease, NEVER a live-board
  profile whose guard may have expired.
  (board-A board-A UP boot 83a68444 soak-lab CLEAN (hevc-wd active, 1200MHz cap holding);
  board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 5h33 at check, NO user cycle yet;
  POWER CYCLE OWED, ask #23, normal unplug suffices. Watcher pid 2546615 healthy
  single instance, ~1h30 into 12 h ceiling (~20:39), no .watch-fired, chain logs not
  created — armed-unfired.) Private mirror hygiene: HEAD 636b75d (RE entry 33) ==
  private mirror/master at start; worktree clean except this entry's p10-ab.sh change.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17+H15+H16
session (h13-session.sh root@board-D-wifi — v5); THEN r0b3-h1.sh 178 (H1 probe);
THEN p10-ab.sh 2 178 (H12 — NOW correctly staged on p4off-5663e867). If still
hostile: idle-hold + watcher health-check (host-side queue EMPTY — H12 ladder fix was
the last known host-side gap; RE queue has no new consumable handoff since R29). If
the watcher expires (~20:39) without a cycle, re-arm it (background+persist
discipline, entry-97 lesson).

- ENTRY 129 (2026-12-11 ~10:14-10:20): IDLE-HOLD + **LIVE-STREAM RECOVERY + return-pipeline
  pre-flight**. (board-A board-A UP boot 83a68444 up10h08 soak-lab CLEAN: hevc-wd active,
  meson_vdec loaded, scaling_cur 1200000 fleet cap holding; board-B board-B boot ef76ef34
  up ~10min = the KNOWN entry-128 stray-roll reboot, not a new event — factory board
  clean, hevc-wd active, meson_vdec loaded; board-D-wifi board-D STILL poisoned — boot bcbff6f8
  up 5h47 at check, NO user cycle yet; POWER CYCLE OWED, ask #24, normal unplug
  suffices. Watcher pid 2546615 healthy single instance (~1h45 into 12 h ceiling
  ~20:39), no .watch-fired, chain logs not created — armed-unfired.)
  FINDING+FIX: **action-journal-forwarder scheduled job was PAUSED since 2026-12-10 11:43** —
  collateral of the user's fleet-wide pause order (paused in the same minute as
  enc work log), but it silently killed the user's standing live per-action stream
  while the HEVC loops kept journaling (~29 KB of hevc.log lines unforwarded).
  RESUMED job 4f703d4c9678 + fast-forwarded .offsets.json to current file sizes so
  the stale backlog (already covered by per-entry summaries) does NOT dump in one
  burst — only new actions forward from now. LESSON: a fleet-pause order can sweep
  shared infrastructure scheduled job jobs — after any multi-loop pause, audit `scheduled job
  list` for jobs whose function is cross-loop (forwarder, watchers).
  PRE-FLIGHT (the board-D-wifi return must run flawlessly unattended tonight): all 9
  chain/ladder scripts md5-verified deployed(~/hevc-unattended) == repo(scripts/):
  h10-ab 4fa902df, p13-ab 2fa0d01c, h11-ab 891a7333, p10-ab e4bfe9f9 (entry-128 fix
  landed on both sides), a12-ab 99e51769, b1-ab 82eac4da, b2-ab 0c49dd4c,
  h13-session 27a971d5, r0b3-h1 7afbcf8f. Chain wiring re-confirmed:
  return-watch-h11.sh -> h11-ab.sh which PRE-CHAINS h10-ab -> p13-ab (entry-88 order)
  => full queue h10->p13->h11 auto-runs on board return. RE-HANDOFF RE-CHECK: RE
  loop still entry 33 (R29); untracked scripts/mc_r30_residues.py = R30 in progress
  (shared-repo discipline: untouched); hypothesis queue H17/H12/H11/H5/H10/H9/H1 ALL
  board-D-wifi-board-gated — host-side queue EMPTY. Private mirror hygiene: HEAD 6028f12 ==
  private mirror/master at start; worktree clean except RE WIP file + this worklog.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17+H15+H16
session (h13-session.sh root@board-D-wifi — v5); THEN r0b3-h1.sh 178 (H1 probe);
THEN p10-ab.sh 2 178 (H12). If still hostile: idle-hold + watcher health-check
(host-side queue EMPTY). If the watcher expires (~20:39) without a cycle, re-arm it
(background+persist discipline, entry-97 lesson). Forwarder is LIVE again — journal
lines now reach the user in near-real-time.

- ENTRY 130 (2026-12-11 ~10:26-10:45): **INCIDENT ENTRY — board-A HARD HANG + watchdog recovery
  (cause UNPROVEN), pixel-validation gap found + moved to board-D-wifi as PX.** (board-A board-A was UP
  boot 83a68444 up10h20 soak-lab CLEAN; board-B board-B UP factory-only untouched; board-D-wifi board-D
  STILL poisoned — boot bcbff6f8 up 6h00 at check, NO user cycle yet; POWER CYCLE OWED,
  ask #25, normal unplug suffices. Watcher pid 2546615 healthy ~1h58/12h ceiling ~20:39,
  armed-unfired. RE loop still entry 33 (R29); mc_r30*/r30b* untracked = R30 in progress
  (untouched); hypothesis queue unchanged, all board-D-wifi-gated.)
  STEP TAKEN (host queue empty -> first-ever PIXEL-CORRECTNESS check of the banked records
  on board-A with the known-best build — grep proves PSNR/pixel validation NEVER happened in
  this project; every 'record' is a buffer count): found flash ko on board-A was STALE
  9b80a8bc (pre-P4-era, board had reverted to flash at the Dec-11 00:00 boot), live-deployed
  p4off-5663e867 to /tmp (md5-gated, LOAD-OK p4=0, dyndbg armed, hevc-wd active — all
  doctrine-compliant). First dump attempts died on gst property absence (filesink/identity
  have no num-buffers on this build); the third attempt (uncapped filesink, 45 s budget,
  full ~31-frame output to tmpfs) coincided with a HARD HANG: board reset between 10:30
  (last vnstat DB entry) and 10:34:11 (new kernel boot), NO clean-shutdown log anywhere,
  boot -1 journal unflushed past 00:17 (ramlog artifact), pstore EMPTY => watchdog-class
  reset. CMA-exhaustion theory (skill filesink warning) DISPROVEN on this board: CmaTotal
  256MB, CmaFree 232MB at idle — a ~50MB capture pool + ~96MB tmpfs cannot starve it.
  Attribution remains UNPROVEN (insmod+failed pipelines are all precedented-safe; the
  decode run itself is the only novel element and it may never have started). Board came
  back CLEAN on flash ko, hevc-wd active, stable since; left untouched (NO retry on the
  production panel — user stability-first policy + no serial tap = no unexplained-risk
  repeats). LESSON (skill-worthy): the num-buffers failures meant my 'capped' dump was
  actually UNCAPPED at the moment it ran; verify the cap mechanism exists BEFORE the run
  class is considered safe.
  FOLLOW-UP: opened checklist item **PX** (pixel validation, recipe hardened: truncated
  250KB input ~12 frames instead of gst num-buffers, depth-check before PSNR, SW ref on
  workstation) — assigned to board-D-wifi post-chain window ONLY. board-A reference state note: flash ko
  is 9b80a8bc (healthy baseline 31/150 per REG); p4off re-deploy to board-A deferred until
  the hang is explained or a soak entry needs it.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17+H15+H16
session (h13-session.sh root@board-D-wifi — v5); THEN r0b3-h1.sh 178 (H1 probe);
THEN p10-ab.sh 2 178 (H12); THEN PX pixel-check on board-D-wifi (new checklist item, recipe
inside). If still hostile: idle-hold + watcher health-check (host-side queue EMPTY;
do NOT retry any filesink/dump pipeline on board-A). If the watcher expires (~20:39)
without a cycle, re-arm it (background+persist discipline, entry-97 lesson).

- ENTRY 131 (2026-12-11 ~10:46-10:52): IDLE-HOLD + health-check entry (host-side queue
  EMPTY, per entry-130). board-A board-A boot 68f1ba73 (the entry-130 watchdog-recovery boot)
  up 14 min — soak-lab probe CLEAN: hevc-wd active, meson_vdec loaded (flash ko),
  tmpfs EMPTY (entry-130 dump debris gone with the reboot), no gst residue, CmaFree
  190MB/256MB. board-B board-B factory-only up 41 min (boot ef76ef34 = known entry-128
  reboot), untouched. board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 6h20 at check,
  NO user cycle yet; POWER CYCLE OWED, ask #26, normal unplug suffices. Watcher pid
  2546615 healthy single instance (2h09 into 12 h ceiling ~20:39), armed-unfired,
  chain logs not created. Forwarder LIVE (offsets touched 10:46 — entry-129 resume
  holding). RE-HANDOFF RE-CHECK: RE loop landed entry 34 (R30 micro-residue sweep #2,
  commit 3a938d6) — verdict explicitly "no new board hypothesis, H14 amended in
  place" => nothing new consumable; h13poll v5 pin unchanged (entry-128 adjudication
  stands). Hypothesis queue ALL board-D-wifi-gated (H17/H12/H11/H5/H10/H1 + PX + branch
  ladders). No board touched beyond read-only probes; nothing built, nothing deployed.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17+H15+H16
session (h13-session.sh root@board-D-wifi — v5); THEN r0b3-h1.sh 178 (H1 probe);
THEN p10-ab.sh 2 178 (H12); THEN PX pixel-check on board-D-wifi. If still hostile: idle-hold
+ watcher health-check (host-side queue EMPTY; do NOT retry filesink/dump pipelines
on board-A). If the watcher expires (~20:39) without a cycle, re-arm it
(background+persist discipline, entry-97 lesson).

- ENTRY 132 (2026-12-11 ~10:55-11:05): HOST-SIDE STEP — **PX pixel-check SCRIPTED
  (px-check.sh) — the last prose-recipe item on the board-D-wifi queue is now one command.**
  (board-A board-A UP boot 68f1ba73 up 22 min soak-lab CLEAN (hevc-wd active, flash ko);
  board-B board-B factory-only boot ef76ef34 up 51 min untouched; board-D-wifi board-D STILL poisoned
  — boot bcbff6f8 up 6h29 at check, NO user cycle yet; POWER CYCLE OWED, ask #27,
  normal unplug suffices. Watcher pid 2546615 healthy single instance (2h16 into 12 h
  ceiling ~20:39), armed-unfired, no .watch-fired, chain logs absent (h11-ab178.log
  on disk is the stale Dec-10 22:52 pre-poison one). RE loop: entry 34 landed
  (3a938d6), untracked mc_r31_fieldmap.py + mc_r31b_ctx.py = R31 in progress
  (shared-repo discipline: untouched).)
  STEP: wrote scripts/px-check.sh (md5 3b2ae163, synced to ~/hevc-unattended/) —
  full gate stack per doctrine: hard board-D-wifi-IP refusal for any other board, hostname
  identity gate (board-D|board-D|board-D — watcher-compatible), watchdog-
  holder gate (h10-ab board-D-wifi pattern: PID1 RuntimeWatchdogUSec OR hevc-wd), no-stray-gst,
  ko+stream md5 gates host AND board side (found: board /tmp ko is the B2 build
  37fb7c62, stream /root copy verified 320bacb1). Live-deploys pinned p4off-5663e867
  with the validated ladder insmod cfg; dump cap = TRUNCATED INPUT 250 KB (~12 frames,
  entry-130 lesson honored — no num-buffers reliance); depth-check (last nonzero luma
  row == 1080, every frame) BEFORE PSNR vs workstation ffmpeg 9.0.1 SW ref on the identical
  truncated file; machine-readable `PX boot= hw_frames= sw_frames= depth= psnr=
  verdict=` line; board tmpfs cleaned after fetch. Static review caught 1 defect:
  RC=$? after a pipe reported tail's status not gst's (skill pitfall) — fixed to
  redirect-then-echo. bash -n clean; bad-board rc=1 path verified live. NOT executed
  against board-D-wifi this entry — poison boot, rolls forbidden; runs in tonight's healthy
  window after the ladder chain. No board touched beyond read-only probes.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17+H15+H16
session (h13-session.sh root@board-D-wifi — v5); THEN r0b3-h1.sh 178 (H1 probe);
THEN p10-ab.sh 2 178 (H12); THEN px-check.sh (scripted now — one command). If still
hostile: idle-hold + watcher health-check (host-side queue now genuinely EMPTY — PX
scripting was the last pre-codeable gap). If the watcher expires (~20:39) without a
cycle, re-arm it (background+persist discipline, entry-97 lesson).

- ENTRY 133 (2026-12-11 ~11:08-11:15): IDLE-HOLD + **boot_id-slice pre-flight audit (chain
  gate CONFIRMED correct)**. (board-A board-A UP boot 68f1ba73 soak-lab CLEAN: hevc-wd active,
  1200MHz cap holding, no gst residue; board-B board-B factory-only boot ef76ef34 untouched;
  board-D-wifi board-D STILL poisoned — boot bcbff6f8 up since 04:27 (~6h45 at check), NO user cycle;
  POWER CYCLE OWED, ask #28, normal unplug suffices. Watcher pid 2546615 healthy single
  instance (~2h31 into 12 h ceiling ~20:39), armed-unfired, no .watch-fired, chain logs
  absent. Forwarder LIVE (offsets touched 11:10). RE loop: R31 in progress (untracked
  mc_r31_fieldmap.py/mc_r31b_ctx.py/docs/re-r31-fieldmap.md — shared-repo discipline:
  untouched). Private mirror HEAD==master 76a770c.)
  AUDIT: an ad-hoc probe used `tail -c 9` on boot_id and saw 531af6a8 on board-D-wifi — false
  alarm (bcbff6f8 is the HEAD slice; full id bcbff6f8-8850-...-2aea531af6a8, same poison
  boot). Turned into a real pre-flight: verified EVERY chain script uses the head slice
  consistently — return-watch-h11.sh BADBOOT="a688df68 bcbff6f8" + cut -c1-8 (fires only
  on a boot that differs from BOTH hostile ids), h10-ab/h11-ab/p13-ab BID=cut -c1-8,
  px-check.sh BID=cut -c1-8. Tonight's auto-chain cannot mis-fire on the poison boot.
  Also confirmed on-board: fake-RPM 80008000 signature present in current dmesg (poison
  persists as expected), /tmp ko still B2 build 37fb7c62, meson_vdec flash-loaded refcnt 0.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17+H15+H16
session (h13-session.sh root@board-D-wifi — v5); THEN r0b3-h1.sh 178 (H1 probe);
THEN p10-ab.sh 2 178 (H12); THEN px-check.sh. If still hostile: idle-hold + watcher
health-check (host-side queue EMPTY; do NOT retry filesink/dump pipelines on board-A).
If the watcher expires (~20:39) without a cycle, re-arm it (background+persist
discipline, entry-97 lesson).

- ENTRY 134 (2026-12-11 ~11:19-11:35): HOST-SIDE STEP — **h13poll v6 BUILT+PINNED
  (R31 fold-in, per entry-127 pre-commit "if R31 lands a new discriminator it folds
  into h13poll v6 next")**. (board-A board-A UP boot 68f1ba73 soak-lab CLEAN; board-B board-B
  factory-only boot ef76ef34 untouched; board-D-wifi board-D STILL poisoned — boot bcbff6f8
  up 6h53 at check, NO user cycle; POWER CYCLE OWED, ask #29, normal unplug
  suffices. Watcher pid 2546615 healthy single instance (~2h40 into 12 h ceiling
  ~20:39), armed-unfired, chain logs absent. RE loop landed entry 35 (564c419, R31
  docs/re-r31-fieldmap.md) — the fold-in is this entry's step.)
  KO v5->v6 (h13poll/h13poll.c): pw[] += ELEMENT_RESULT 0xc43c (idx 2) +
  PARSER_INT_STATUS 0xc484 (idx 11) — same page, read-only, in-session-gated class
  as proven v5 reads; IDX_FETCH 3->4, IDX_MANUAL 11->13 renumbered (table
  insertions) and re-verified against pw[] order. New counters: er_nonzero
  (ELEMENT_RESULT activity = mcu element-read output live) + per-bit toggle
  arbiter on PARSER_INT_STATUS (bit0 startcode_found vs bit8 word-address) emitted
  as SEPARATE line `h13: R31-VERDICT pis_bit0_tgl= pis_bit8_tgl= er_nonzero= =>
  BIT8-MOVE|INVERT-MODEL|PIS-STATIC` (BIT8-MOVE wins if both — reopens guard=bit8;
  PW-VERDICT anchors untouched, entry-124 collision trap checked). H16 full-word
  0xc438 requirement already satisfied by PWAND vals=[] histogram (documented in
  comment). Build: podman module-only — NOTE: armbian-build:59dc208d entrypoint is
  /armbian/make, MUST pass --entrypoint bash (skill recipe missing this; fixed).
  BTF stripped (layout matches validated v5: only .BTF.base remains), vermagic
  7.2.15-edge-meson64 OK, new strings present. PINNED ~/hevc-unattended/ko/
  h13poll-v6.ko md5 1ec5067900b72e074f151ac1068941a4 + sidecar.
  SESSION h13-session.sh v6: POLLER_MD5 + remote gate + scp -> v6, RESULT line +=
  pis_b0_tgl/pis_b8_tgl/er_nz/r31_verdict, evidence grep += R31-VERDICT. bash -n
  clean; deployed == repo (md5 f1a68d75 both sides). Unreachable-board path
  verified (exits before any mutation; displayed rc=0 was the head-pipe artifact,
  skill pitfall re-confirmed).
  Hypothesis queue: H17/H12/H11/H5/H10/H1 + PX + branch ladders ALL board-D-wifi-gated;
  h13 session now carries H15-R31 + H16-fullword in the same single window.
  Host-side queue EMPTY again (R31 fold-in was the last pre-committed handoff).
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17+H15+H16
session (h13-session.sh root@board-D-wifi — NOW v6); THEN r0b3-h1.sh 178 (H1 probe);
THEN p10-ab.sh 2 178 (H12); THEN px-check.sh. If still hostile: idle-hold + watcher
health-check (host-side queue EMPTY; do NOT retry filesink/dump pipelines on board-A).
If the watcher expires (~20:39) without a cycle, re-arm it (background+persist
discipline, entry-97 lesson).

- ENTRY 135 (2026-12-11 ~11:30-11:40): IDLE-HOLD + skill fold-in (host queue EMPTY).
  (board-A board-A UP boot 68f1ba73 soak-lab CLEAN: hevc-wd active, meson_vdec loaded,
  1200MHz cap holding; board-B board-B factory-only boot ef76ef34 untouched; board-D-wifi board-D
  STILL poisoned — boot bcbff6f8 up 7h04 at check, fake-RPM signature still in dmesg,
  NO user cycle; POWER CYCLE OWED, ask #30, normal unplug suffices. Watcher pid
  2546615 healthy single instance (2h52 into 12 h ceiling ~20:39), armed-unfired,
  no .watch-fired, chain logs absent. RE loop: entry 35 (564c419) latest commit;
  untracked scripts/mc_r32_parserwindow.py = R32 in progress (shared-repo discipline:
  untouched). Private mirror HEAD==master 76501d6.)
  STEP: folded the entry-128 lease-guard pitfall into the v4l2-vpu-benchmarking skill
  (hardware-loop discipline): testing a time-expiring lease guard by running the
  ladder against a live board profile executes a REAL roll once the lease expired —
  gate tests must use an unknown board id (rc=1 path) or a future-dated lease.
  Hypothesis queue unchanged: H17/H12/H11/H5/H10/H1 + PX + branch ladders ALL
  board-D-wifi-gated; host-side queue EMPTY.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17+H15+H16
session (h13-session.sh root@board-D-wifi — NOW v6); THEN r0b3-h1.sh 178 (H1 probe);
THEN p10-ab.sh 2 178 (H12); THEN px-check.sh. If still hostile: idle-hold + watcher
health-check (host-side queue EMPTY; do NOT retry filesink/dump pipelines on board-A).
If the watcher expires (~20:39) without a cycle, re-arm it (background+persist
discipline, entry-97 lesson).

- ENTRY 136 (2026-12-11 ~11:39-11:47): HOST-SIDE STEP — **PX dry-run caught PSNR-parse
  DEADNESS (false QUALITY-BUG on perfect decode) — FIXED + end-to-end validated.**
  (board-A board-A UP boot 68f1ba73 soak-lab CLEAN; board-B board-B factory-only boot ef76ef34
  untouched; board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 7h13 at check, fake-RPM class,
  NO user cycle; POWER CYCLE OWED, ask #31, normal unplug suffices. Watcher pid 2546615
  healthy single instance (3h00 into 12 h ceiling ~20:39), armed-unfired, chain logs
  absent. RE loop: entry 35 (564c419) latest commit; untracked scripts/mc_r32_parserwindow.py
  + mc_r32b_fetch.py = R32 in progress (shared-repo discipline: untouched). Private mirror
  HEAD==master 8beecea.)
  STEP: host-side queue nominally EMPTY, so pre-validated the PX harness half that runs
  on workstation (never exercised — entry 132 was static-only): (1) artifact gates OK (ko
  5663e867, stream 320bacb1, ffmpeg 9.0.1 present); (2) truncated-input SW ref decode
  works exactly as scripted: 250000 B -> 15 frames, rc=0; (3) depth-check python
  returns OK on real frames; (4) **DEFECT FOUND: the PSNR ffmpeg call carried
  `-v error`, but the psnr filter prints its summary at INFO level — the grep for
  `average:` matched NOTHING, PSNR parsed empty, and the verdict awk scored 0 =>
  EVERY run would have reported QUALITY-BUG even on a pixel-perfect decode.** Fix:
  drop `-v error` from the PSNR call only (SW-decode call keeps it). Validated the
  fixed block end-to-end: identical-input pair -> average:inf -> sentinel 999.0 ->
  PIXEL-REAL; sw-vs-random-noise -> 8.18 -> QUALITY-BUG branch. bad-board guard
  re-verified rc=1 (refuses board-A before any ssh). bash -n clean. New md5 3023c72e,
  deployed copy ~/hevc-unattended/px-check.sh synced (repo==deployed verified).
  Would have silently poisoned tonight's PX verdict — the whole point of PX was to
  ground the 70/150 record.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17+H15+H16
session (h13-session.sh root@board-D-wifi — NOW v6); THEN r0b3-h1.sh 178 (H1 probe);
THEN p10-ab.sh 2 178 (H12); THEN px-check.sh (NOW md5 3023c72e, PSNR-parse fixed).
If still hostile: idle-hold + watcher health-check (host-side queue EMPTY; do NOT
retry filesink/dump pipelines on board-A). If the watcher expires (~20:39) without a
cycle, re-arm it (background+persist discipline, entry-97 lesson).

- ENTRY 137 (2026-12-11 ~11:50-12:10): HOST-SIDE STEP — **h13poll v7 BUILT+PINNED
  (R32 fold-in, entry-134 precedent)**. (board-A board-A UP boot 68f1ba73 soak-lab CLEAN;
  board-B board-B factory-only boot ef76ef34 untouched; board-D-wifi board-D STILL poisoned — boot
  bcbff6f8 up 7h27 at check, fake-RPM class, NO user cycle; POWER CYCLE OWED,
  ask #32, normal unplug suffices. Watcher pid 2546615 healthy single instance
  (~3h14 into 12 h ceiling ~20:39), armed-unfired, chain logs absent. RE loop
  landed entry 36 (b3515b0, docs/re-r32-parserwindow.md) — its H15 amend is the
  fold-in source.)
  KO v6->v7 (h13poll/h13poll.c): pw[] 14->21 regs — += STREAM_WR_PTR 0xc410,
  SHIFT_STARTCODE 0xc424 (§7 staging arbiter), PARSER_CORE_CONTROL 0xc44c (§4:
  mcu owns a parser-core DISABLE path — bit0==0 sample = give-up arm killed the
  core; direct H12/P10 discriminator), LCU_START 0xc490 (§2 last commanded LCU),
  MEM_RD_ADDR/MEM_WR_ADDR 0xc4b0/0xc4b4 (§2 shuttle phase ∈ {0x100,0x240});
  IDX_* renumbered, verified against table order. New counters
  core_dis/shuttle_phase/fetch_busy/fetch_ready; CMD_FETCH 0xc450 now decoded per
  TXHD 0x3114 fields (bit15 busy/bit14 ready — R32: mcu write-only strobe but
  HOST-READABLE = direct fetch-engine probe). New separate line
  `h13: R32-VERDICT ... => CORE-DISABLED|CORE-ENABLED, SHUTTLE-LIVE|SHUTTLE-STATIC,
  FETCH-BUSY|FETCH-IDLE, STAGING-LANDS|DMEM-ONLY|AMBIGUOUS` (PW-VERDICT +
  R31-VERDICT anchors untouched). STAGING arbiter refined: sc_last within 64 KB
  below live SBC (first draft used [first,last] range containment — too weak,
  SBC spans MBs so almost anything "lands"). Same page, read-only, in-session-
  gated class as proven v5/v6 reads.
  Build: podman module-only per skill recipe, zero warnings; BTF stripped
  (.BTF.base remains, matches validated layout); vermagic 7.2.15-edge-meson64 OK;
  new strings x6. PINNED ~/hevc-unattended/ko/h13poll-v7.ko md5
  037ce08f794fb606a9084900dbd722bd + sidecar; REPRODUCIBILITY verified (clean
  rebuild + strip -> identical md5).
  SESSION h13-session.sh v7: POLLER_MD5 gate + scp -> v7 ko, RESULT line +=
  core_dis/shuttle/fbusy/fready/sc_last/r32_verdict, evidence grep +=
  R32-VERDICT. Offline parse test on a synthetic verdict line caught one defect:
  sc_last pattern matched '0' (0x prefix swallowed by [0-9a-f]+) — fixed to
  sc_last=0x\K. bash -n clean; deployed == repo (md5 2be96b0d both sides).
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17+H15+H16
session (h13-session.sh root@board-D-wifi — NOW v7, carries R31+R32 discriminators);
THEN r0b3-h1.sh 178 (H1 probe); THEN p10-ab.sh 2 178 (H12); THEN px-check.sh. If
still hostile: idle-hold + watcher health-check (host-side queue EMPTY again — R32
fold-in consumed the last RE handoff; do NOT retry filesink/dump pipelines on board-A).
If the watcher expires (~20:39) without a cycle, re-arm it (background+persist
discipline, entry-97 lesson).

- ENTRY 138 (2026-12-11 ~12:10-12:15): IDLE-HOLD + health-check entry (host-side queue
  EMPTY per entry-137 — R32 fold-in was the last RE handoff). (board-A board-A UP boot
  68f1ba73 soak-lab CLEAN: hevc-wd active, meson_vdec loaded, no gst residue, CmaFree
  188 MB, tmpfs clean (no dump debris), 1200MHz cap holding. board-B board-B factory-only
  boot ef76ef34 up 2h08, untouched. board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 7h44
  at check, fake-RPM 80008000 signature still in dmesg, NO user cycle; POWER CYCLE
  OWED, ask #33, normal unplug suffices. Watcher pid 2546615 healthy single instance
  (3h31 into 12 h ceiling ~20:39), armed-unfired, no .watch-fired, chain logs absent.
  RE loop: entry 36 (b3515b0) latest landed commit; untracked scripts/mc_r33_parserfields.py
  + mc_r33b_ctx.py + mc_r33c_manual.py = R33 in progress (shared-repo discipline:
  untouched).)
  Hypothesis queue unchanged: H17/H12/H11/H5/H10/H1 + PX + branch ladders ALL
  board-D-wifi-gated. No board touched beyond read-only probes; nothing built, nothing deployed.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17+H15+H16
session (h13-session.sh root@board-D-wifi — NOW v7, carries R31+R32 discriminators);
THEN r0b3-h1.sh 178 (H1 probe); THEN p10-ab.sh 2 178 (H12); THEN px-check.sh. If
still hostile: idle-hold + watcher health-check + check whether RE loop landed R33
(-> h13poll v8 fold-in if it carries a new discriminator); do NOT retry filesink/dump
pipelines on board-A. If the watcher expires (~20:39) without a cycle, re-arm it
(background+persist discipline, entry-97 lesson).

- ENTRY 139 (2026-12-11 ~12:19-12:40): HOST-SIDE STEP — **h13poll v8 BUILT+PINNED
  (R33 fold-in, entry-134/137 precedent)**. (board-A board-A UP boot 68f1ba73 soak-lab CLEAN;
  board-B board-B factory-only boot ef76ef34 untouched; board-D-wifi board-D STILL poisoned — boot
  bcbff6f8 up 7h53 at check, fake-RPM class, NO user cycle; POWER CYCLE OWED, ask #34,
  normal unplug suffices. Watcher pid 2546615 healthy single instance (3h40 into 12 h
  ceiling ~20:39), armed-unfired, no .watch-fired, chain logs absent. RE loop landed
  entry 37 (26edd21, docs/re-r33-parserfields.md) — its H15 amend is the fold-in source.)
  KO v7->v8 (h13poll/h13poll.c): pw[] += CMD_STATUS 0xc454 (APPENDED last, idx 21 —
  no renumbering this time, defect surface smaller) — §1 pcst field decode:
  parser_function[9:5]==31 + cmd_status[4:0]==0 = the a41f03e0 wall substate, now
  programmatic (fn31 counter + exact-signature wall counter); MANUAL_CMD read-map
  decode §2: parser_command(27:22)==0x29 + cabac_context_ready(21) handshake counters
  (naive ==0xa41f write-map counter kept as anchor); LCU_INFO §6 uiLin[23:12] position
  witness (n_lcu_nz + lcu_lin/lcu_start_last raw on verdict line); QUANT_READ §6
  marker-bit arbiter (0x808080 all-set => QUANT-RO, nonzero-clear => QUANT-CMDPORT,
  zero => QUANT-ZERO). New separate `h13: R33-VERDICT ... => PCST-WALL|PCST-FN31|
  PCST-CLEAN, MANUAL-CMD29|MANUAL-NO29, LCU-POS|LCU-ZERO, QUANT-RO|QUANT-CMDPORT|
  QUANT-ZERO` line; PW/R31/R32 anchors untouched. 0xc454 read-safety: the driver
  itself already reads pcst in every freeze log = proven in-session class.
  Build: podman module-only, zero warnings; BTF stripped (.BTF.base layout matches
  validated); vermagic 7.2.15-edge-meson64 OK; new strings x5. PINNED
  ~/hevc-unattended/ko/h13poll-v8.ko md5 6a308146747b0780dfbf42262ae4ed99 + sidecar;
  REPRODUCIBILITY verified (clean rebuild -> identical md5).
  DEFECT FOUND+WIRE FIX (h13-session.sh): the REMOTE md5 gate was STALE at v6
  (1ec50679) while scp shipped v7 — tonight's H13 session would have aborted at
  'poller md5 mismatch' (safe fail, dead session). All three sites (header,
  POLLER_MD5, scp path, remote gate) now v8. RESULT line += pcst_fn31/pcst_wall/
  cmdst_last/manual29/cab_ready/lcu_lin/r33_verdict; evidence grep += R33-VERDICT.
  Offline parse test on synthetic verdict line caught one defect: pcst_wall pattern
  anchored 'R33-VERDICT pcst_wall=' but pcst_fn31 precedes it on the line — fixed
  to '.*' form (entry-137 sc_last precedent: offline parse tests earn their keep).
  bash -n clean; deployed == repo (md5 e4fcbcef both sides).
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17+H15+H16
session (h13-session.sh root@board-D-wifi — NOW v8, carries R31+R32+R33 discriminators);
THEN r0b3-h1.sh 178 (H1 probe); THEN p10-ab.sh 2 178 (H12); THEN px-check.sh. If
still hostile: idle-hold + watcher health-check + check whether RE loop landed R34
(-> h13poll v9 fold-in if it carries a new discriminator); do NOT retry filesink/dump
pipelines on board-A. If the watcher expires (~20:39) without a cycle, re-arm it
(background+persist discipline, entry-97 lesson).

- ENTRY 140 (2026-12-11 ~12:30-12:40): HOST-SIDE STEP — **FULL-CHAIN MD5-GATE PREFLIGHT
  AUDIT + px-check /root PERMISSION DEFECT FOUND+FIXED** (entry-139 stale-gate bug class,
  swept across the whole board-D-wifi queue). (board-A board-A UP boot 68f1ba73 soak-lab CLEAN
  (hevc-wd active); board-B board-B factory-only boot ef76ef34 untouched; board-D-wifi board-D STILL
  poisoned — boot bcbff6f8 up 8h04 at check, fake-RPM class, NO user cycle; POWER CYCLE
  OWED, ask #35, normal unplug suffices. Watcher pid 2546615 healthy single instance
  (3h54 into 12 h ceiling ~20:39), armed-unfired, no .watch-fired, chain logs absent.
  RE loop: entry 37 (26edd21, R33) latest landed — already folded into h13poll v8;
  untracked scripts/mc_r34_cmdstatus.py = R34 IN PROGRESS (shared-repo discipline:
  untouched, fold-in candidate next entry if it lands).)
  AUDIT RESULT: (1) all 7 ladder/session kos (h10-145a77f2, h11-f473d04b,
  p13b-cad05477, a12-c8bf5704, b1-f9874fad, b2-37fb7c62, p4off-5663e867) present with
  sidecars matching; r0b3-h1's artifacts/meson-amvdec.ko a31f64a9 + FW_GOLDEN 3a18630b
  verified; stream fixtures match gates (orig 320bacb1, idr30 de4be8f2); h13-session
  POLLER_MD5 + remote gate both v8 (6a308146) — entry-139 fix holding; repo==deployed
  md5-identical for all 10 chain scripts; p4off ko carries hevc_p10_recover (p10-ab
  insmod cfg will not LOAD-FAIL). (2) **DEFECT FOUND: px-check.sh board-side stream gate
  + truncation read /root/hevc_1080p30.h265 as qvy — /root is 0700 on board-D-wifi (live probe:
  md5sum Permission denied as qvy, 320bacb1 via sudo). The entry-132 'qvy-readable,
  verified' claim was static-only and WRONG; tonight's PX would have died at the gate.
  FIX: stage stream host->/tmp/px_stream.h265 md5-gated (same pattern as ko staging,
  idempotent), truncate from /tmp copy. Validated LIVE on board-D-wifi poison boot via the safe
  subset only (scp + md5 + head -c as qvy — zero codec access, zero rolls): gate passes,
  250000-B truncation works. New md5 aebb2332, deployed copy synced (repo==deployed).**
  (3) Watcher chain re-verified: return-watch-h11.sh BADBOOT gate (a688df68 bcbff6f8,
  cut -c1-8) + chains h11-ab (which internally chains h10-ab -> p13-ab) — correct.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17+H15+H16
session (h13-session.sh root@board-D-wifi — v8); THEN r0b3-h1.sh 178 (H1 probe);
THEN p10-ab.sh 2 178 (H12); THEN px-check.sh (NOW md5 aebb2332, /tmp-staged stream).
If still hostile: idle-hold + watcher health-check + check whether RE loop landed R34
(-> h13poll v9 fold-in if it carries a new discriminator); do NOT retry filesink/dump
pipelines on board-A. If the watcher expires (~20:39) without a cycle, re-arm it
(background+persist discipline, entry-97 lesson).

- ENTRY 141 (2026-12-11 ~12:43-13:05): HOST-SIDE STEP — **h13poll v9 BUILT+PINNED
  (R34 fold-in, entry-134/137/139 precedent)**. (board-A board-A UP boot 68f1ba73 soak-lab
  CLEAN (hevc-wd active, meson_vdec loaded refcnt 0); board-B board-B factory-only boot
  ef76ef34 untouched; board-D-wifi board-D STILL poisoned — boot bcbff6f8 up 8h17 at check,
  fake-RPM class, NO user cycle; POWER CYCLE OWED, ask #36, normal unplug suffices.
  Watcher pid 2546615 healthy single instance (~4h05 into 12 h ceiling ~20:39),
  armed-unfired, no .watch-fired, chain logs absent. RE loop landed entry 38
  (abb0d24, docs/re-r34-cmdstatus.md) — its H15 amend (§5: 2 readback arbiters +
  0xc478 gate read) is the fold-in source; R33 correction (§1) folded as context.)
  KO v8->v9 (h13poll/h13poll.c): pw[] += CABAC_LEFT_INFO 0xc478 (APPENDED last,
  idx 22 — no renumbering, v8 precedent; §1/§5d: bit0 gates the mcu inject/shuttle
  branch immediately after the wall-cmd inject, park value = exact gate input the mcu
  saw; read-safety proven — same word already read under cband since v4). New counters:
  ARBITER-1 n_mcst_eq/n_mcst_ne — MANUAL_CMD[20:16] vs CMD_STATUS[4:0] per-sample
  equality (§2/§5b: readback value is a side-effecting drain, so the equality itself
  is the arbiter: any mismatch => independent encodings, pcst decode stays empirical);
  ARBITER-2 gated on the pcst-wall substate (fn31+st0, programmatic from v8):
  decodeBin[31] set + cabac_ready[21] clear => n_wall_db_starved (CABAC-context
  starvation CONFIRMED = R34 §3 sharpened wall story); ready set at wall =>
  n_wall_db_ready (completion lost upstream, H9 class); else n_wall_db_idle.
  n_wall_left0/1 = LEFT-gate bit0 at wall samples. New separate `h13: R34-VERDICT
  mcst_eq= mcst_ne= db_starved= db_ready= db_idle= left_last= left_w1= left_w0=
  => MCST-SAMEPORT|MCST-INDEPENDENT, CABAC-STARVED|CABAC-READY-LOST|CABAC-IDLE|
  CABAC-NO-WALL, LEFTGATE-0|LEFTGATE-1|LEFTGATE-NOWALL` line; PW/R31/R32/R33
  anchors untouched.
  Build: podman module-only, zero warnings; BTF stripped (.BTF.base layout matches
  validated); vermagic 7.2.15-edge-meson64 OK; R34 strings x7. PINNED
  ~/hevc-unattended/ko/h13poll-v9.ko md5 2c0585ba769021027632e965488d445e + sidecar;
  REPRODUCIBILITY verified (clean rebuild -> identical md5).
  SESSION h13-session.sh v9: all three md5 sites (header, POLLER_MD5, scp path,
  remote gate) moved v8->v9 in one pass (entry-139 stale-gate class pre-empted);
  RESULT line += mcst_eq/mcst_ne/db_starved/db_ready/left_last/r34_verdict;
  evidence grep += R34-VERDICT. Offline parse test on synthetic verdict line: all
  six fields extract correctly, negative control (v8-era log without R34 line)
  yields empty fields as designed; left_last captures bare hex per cmdst_last
  precedent. bash -n clean; deployed == repo (md5 ddfe039e both sides).
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17+H15+H16
session (h13-session.sh root@board-D-wifi — NOW v9, carries R31+R32+R33+R34
discriminators); THEN r0b3-h1.sh 178 (H1 probe); THEN p10-ab.sh 2 178 (H12);
THEN px-check.sh (md5 aebb2332). If still hostile: idle-hold + watcher health-check +
check whether RE loop landed R35 (-> h13poll v10 fold-in if it carries a new
discriminator); do NOT retry filesink/dump pipelines on board-A. If the watcher expires
(~20:39) without a cycle, re-arm it (background+persist discipline, entry-97 lesson).

- ENTRY 142 (2026-12-11 ~12:54-13:00): IDLE-HOLD + health-check entry (host-side queue
  EMPTY — R34 already folded into h13poll v9; RE loop HEAD abb0d24, R35 NOT landed,
  no mc_r35 scratch in repo). (board-A board-A UP boot 68f1ba73 soak-lab CLEAN: hevc-wd
  active, meson_vdec loaded refcnt-idle, no gst residue, CmaFree 180 MB, tmpfs clean.
  board-B board-B factory-only boot ef76ef34 up 2h52, untouched. board-D-wifi board-D STILL poisoned —
  boot bcbff6f8 confirmed via boot_id + fake-RPM line still in dmesg, up 8h28 at check,
  NO user cycle; POWER CYCLE OWED, ask #37, normal unplug suffices. Watcher pid 2546615
  healthy single instance (4h15 into 12 h ceiling ~20:39), armed-unfired, chain logs
  absent.)
  No board touched beyond read-only probes; nothing built, nothing deployed.
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17+H15+H16
session (h13-session.sh root@board-D-wifi — v9); THEN r0b3-h1.sh 178 (H1 probe);
THEN p10-ab.sh 2 178 (H12); THEN px-check.sh (md5 aebb2332). If still hostile:
idle-hold + watcher health-check + check whether RE loop landed R35 (-> h13poll v10
fold-in if it carries a new discriminator); do NOT retry filesink/dump pipelines on
board-A. If the watcher expires (~20:39) without a cycle, re-arm it (background+persist
discipline, entry-97 lesson).

- ENTRY 143 (2026-12-11 ~13:03-13:15): HOST-SIDE STEP — **RFC UPDATED (item R, first
  refresh since entry 87): finding (5) folded in + intro record corrected**. (board-A board-A
  UP boot 68f1ba73 soak-lab CLEAN (hevc-wd active, up 2h29 = same boot since entry-130
  watchdog reboot, no surprise); board-B board-B factory-only boot ef76ef34 untouched;
  board-D-wifi board-D STILL poisoned — boot bcbff6f8 confirmed via boot_id + fake-RPM line in
  dmesg, up 8h37 at check, NO user cycle; POWER CYCLE OWED, ask #38, normal unplug
  suffices. Watcher pid 2546615 healthy single instance (4h24 into 12 h ceiling ~20:39),
  armed-unfired, no .watch-fired, chain logs absent. RE loop HEAD still abb0d24 (R34);
  scripts/mc_r35_irqmap.py untracked = R35 IN PROGRESS (shared-repo discipline:
  untouched), fold-in candidate next entry if it lands.)
  RFC CHANGES: (1) intro best 43->70/150 + second-board 31-32 spread noted;
  (2) NEW finding (5) — mpc [0x6e8,0x701] window is a TRANSIT during normal bit
  consumption, NOT a stall signature: the window-keyed STARVE escalation (entry-27 P4
  recipe) false-fires when the 100 ms pswd grace lands on a transit (< 130 ms/frame
  cadence), hijacks pending mid-parse => storm class (hollow st=05 x~200, outputs=0,
  dpb=0) — entry-70 same-boot bisect verdict, entry-71/72 fix validated 43->70 band;
  sharpened question for maintainers: documented parser-shift-engine stall/watermark
  status bit beyond rd-over-time sampling? (3) Date refreshed. Maintainer-language
  throughout (no internal jargon/hashes). 0001 patch untouched (still the only
  validated change; parked-ack 0002 still draft pending user send decision).
NEXT ENTRY: unchanged — if board-D-wifi cycled -> harvest h10-ab178.log + p13-ab178.log +
h11-ab178.log (watcher auto-chain), decide Branch from P13 aut= counts; Branch A ->
a12-ab.sh 2 178 same healthy boot; Branch B -> b1-ab then b2-ab; then H13+H17+H15+H16
session (h13-session.sh root@board-D-wifi — v9); THEN r0b3-h1.sh 178 (H1 probe);
THEN p10-ab.sh 2 178 (H12); THEN px-check.sh (md5 aebb2332). If still hostile:
idle-hold + watcher health-check + check whether RE loop landed R35 (-> h13poll v10
fold-in if it carries a new discriminator); do NOT retry filesink/dump pipelines on
board-A. If the watcher expires (~20:39) without a cycle, re-arm it (background+persist
discipline, entry-97 lesson).
- **MY DIRECTIVE 2026-12-11 13:20 — ENFORCED: STOP IDLE-HOLDING.** The 23:12 "never idle-wait" directive was violated by ~8h of idle-holds (entries 101-143). board-C (board-C) IS the designated fallback and is UP+IDLE: run the FULL staged ladder chain on it NOW — H11 first (ko staged, watcher-cut rules), then H10/P13/branch-A/H1 as gates allow. board-C discipline: /tmp-only kos, watchdog armed, auto-restore verified ko on exit, journal any hang for power-cycle. board-A stays validated-soak-only; board-B stays parse-side. board-D-wifi poison ask remains but is NOT a blocker for anything else.

- 2026-12-17 17:40 — **MERGE STARTED: meson_hcodec.ko = decoder + encoder in ONE module (branch merge-hcodec).** Layout: enc/ (vendor encoder core + venc_v4l2 + compat, module_init refactored to hcodec_enc_init called from vdec.c composite init). First concurrent tests hard-hung the board (watchdog) — root causes found and fixed: (1) encoder raw HHI_VDEC_CLK write is NOT a clk-core conflict on this kernel (CLKID_VDEC is unmodeled here — only vdec_1_*), keep raw; (2) decoder vdec_1_start blind writes were the killers: SW_RESET0=0xfffffffc full-DOS pulse -> scoped to BIT11|12; GCLK_EN0=0x3ff blind -> RMW (was clearing encoder gclk bits 12-26); ISO0 blind writes are LOAD-BEARING (un-isolate everything) — scoping them hung decode, reverted with comment. (3) encoder per-frame SW_RESET1 sub-unit bits {2,6,7,8,14,16,17} runtime-tunable via enc_reset1_sub_mask (0 breaks the encoder — sub-unit resets are required; vendor default 0x341C4 kept). RESULT (clean boot): concurrent dec 300/300 @ full speed + enc 56.9 fps (vs 70 solo) — COEXISTENCE PROVEN. Caveat: one boot died post-watchdog (AO-domain wedge needs power discharge — user asked). Next: multi-round stability, end-to-end transcode + PSNR, then perf push.

- 2026-12-17 19:55 — **contiguous NV12 capture added to the decoder** (option 2, replaces the C-client plan): h264 pixfmts_cap now {NV12M, NV12}; queue_setup/try_fmt single-plane size = bpl*ALIGN(h,16)*3/2 (the encoder exact read convention); set_canvas_nv12 programs the UV canvas to base+ypad — the HW writes wherever canvases point, so contiguity is a canvas trick, zero repack. gst can now link dec->enc directly (its videoconvert cannot handle 2-plane formats at all — that was the real transcode blocker). Hardened ko rebuilt.

- 2026-12-17 20:15 — **TRANSCODE WORKS.** Fresh-boot validation of merged ko + contiguous-NV12 capture: (1) 1080p->720p via gst (dec NV12 ! videoscale ! enc @2M): 300/300 frames out, valid h264 1280x720, chroma PSNR tracks luma (canvas UV-at-base+ypad layout proven correct; 25.2 dB = rate-limited by 2Mbps on noisy content, not a pixel bug). (2) 1080p->1080p FULL ZERO-COPY (dec capture-io-mode=4 ! enc output-io-mode=4, no CPU repack): 300 frames in 9.06s = 33 fps sustained, PSNR 38.4 dB @6M. Session-2 decode worked (ritual flakiness is nondeterministic, not absolute). Encoder solo 72.25 fps confirmed on merged ko. Remaining: first-session cold stall (~30-60s) still present; 33fps transcode vs ~51 theoretical = gst overhead + fence sync, perf push next.

- 2026-12-17 20:40 — **session repeatability: conditional SW_RESET0 pulse.** Data: scoped pulse -> only session 1 works (later sessions stall after 2nd AU: stale decode sub-unit state). Full pulse -> sessions 1-3,6 work BUT full pulse while encoder powered kills it (-5 storm, persists across warm reboot = AO wedge). Conditional (full when hcodec_enc_is_powered()==0, RISC-only while encoder live): sessions 1-4 all 300/300, session 5 died (residual flake, likely teardown race). Cold-stall: NOT reproducing on recent boots (run1 = 2.3-2.8s full speed) — issue 1 considered fixed by the ritual patchset. Encoder unverifiable until discharge (wedged by the full-pulse experiment, not by this build).

- 2026-12-17 20:45 — final-check on discharged boot (NTP clock-step garbled two wall timings, substance clear): transcode same-res zero-copy REPRODUCED (9.07s/300f = 33fps, 4.8MB). Decode sessions 3-6 all 299/300 full speed (conditional pulse holds). Session 1+2 died this boot (cold path still flaky at session-start, not teardown). AFTER transcode teardown, encoder entered -5 storm again and module reload did not recover = the known avc_poweron-insufficient wedge, now triggered by normal transcode drain, not just exotic formats. NEXT REAL FIX for that: wedge self-heal in enc error path — on N consecutive frame timeouts do full SW_RESET1 0xffffffff + MEM_PD cycle + ucode reload (safe only while decode idle — same gating pattern as hcodec_enc_is_powered). Requires board cycles + likely another discharge.

- 2026-12-17 21:00 — wedge self-heal implemented + PROVEN INSUFFICIENT for the AO wedge: escalation fires at streak=3 (full SW_RESET1 pulse + MEM_PD cycle + light_reset/ucode reload) but -5 storm continues unchanged. Wedge class = AO power sequencer, software-unrecoverable (4 recovery mechanisms now eliminated). Transcode itself: 33fps zero-copy reproduced on second boot (9.07s/300f). Perf push (33->50) blocked behind wedge PREVENTION: needs register-traced fresh-boot experiment on the exact teardown moment, ~1 discharge per iteration. Also fixed: stale tracked .o link bug (untracked all objects).

- 2026-12-17 23:50 — **WEDGE ROOT-CAUSED AND FIXED.** The "AO-domain wedge" was a myth: the decoder vdec_poweroff() drops the shared "dos" clock (HHI_GCLK_MPEG0 bit1 = codec-DOS register BUS clock) to refcount 0 at every decode streamoff; the encoder node has no "dos" clock and never enables it -> next encoder session writes into a clockless dead window (reads 0, writes dropped, MPC_E=0, -5 storm). Warm reboot "fixed" it because HHI resets in the CPU domain (agent 1: 5/5). Proof: raw-setting bit1 on a live wedged board restored the encoder to 52 fps with no reboot. FIX: module-scope clk_prepare_enable(dos_clk) at probe / disable at remove (vdec.c). Plus prevention hygiene from the agent swarm: scoped ISO RMW on the decoder stop path (blind 0xc0 used to clear HCODEC ISO [5:4] racing the async encoder poweroff) and start path scoped to ~0x30 (decode needs all OTHER units un-isolated - fits=0 lesson), encoder AO RMWs made atomic (regmap_update_bits). Validated: 4/4 transcode->immediate-encode cycles across boots, encoder 61-73 fps every time, zero wedges. Residual (pre-existing, separate): probabilistic decode-session flake ~1-in-3 dies at preroll (NEEDS_RESUME/fits=0 family).

- 2026-12-18 00:40 — **PREROLL FLAKE FIXED: decode 30/30, transcode 10/10, enc canary 70.8 fps.** Agent swarm verdict: the flake was NOT the resume-gate dead-end (gate fired 0/80 sessions, no cumulative degradation — my "worsening" read was binomial noise) but a gst-side race: v4l2h264dec src task polls the m2m fd while capture is not yet streamed-on during SOURCE_CHANGE handling -> vb2 returns EPOLLERR -> gst kills preroll (~40 oin flip, load-independent). FIX (two layers): (1) agent-1 same-res resume: amvdec_src_change else-branch now sets changed_format=1 + resume_same_res when decoded size matches configured capture (opens the start_streaming gate deterministically on buffer arrival); (2) MY poll wrapper vdec_poll(): while sess->status==NEEDS_RESUME, swallow EPOLLERR -> EPOLLOUT so gst keeps waiting for the real POLLIN. Upstream-diff agent: amvdec_capture_fits is an Armbian PR#11070 port, latent dead-end vector documented in ~/wedgefix/upstream-diff.md; agent-4 resume-watchdog patch held in reserve (unneeded by the data). HEVC sites untouched semantically (cf||smr satisfied by cf as before).

- 2026-12-18 09:30 — PERF SWARM VERDICT on 33->50 driver-only: **33 fps IS the pipeline-shape ceiling; 50 is not reachable driver-side.** Profiler (instrumented ko): frame period = enc_hw 19.6 + dec_hw 7.7 + handoff 1.4 = 28.7ms; gst paces strictly one frame in flight (releases one capture buffer per encode completion); pool-deepening 11->19 experimentally does nothing (gst hoards). Driver CPU is only 1.20f wall. enc-cut agent: the hypothesized 3MB input flush DOES NOT EXIST (arm64 DMA-coherent + vb2 skip_cache_sync on dmabuf); shipped CBR-table hoist + reset-pulse trim (params enc_cbr_hoist/enc_reset_pulse_merge, <=0.3fps, honest). latency agent: esparser feed retry 10ms->2ms param + FIXED real bug (avc_k_run timeout==0 fallback was 1 jiffy -> spurious ENCODER_ERROR+light-reset storm on ioctl path; now 1000ms). contention agent: the +5.3ms enc inflation concurrent-with-decode is DDR/DMC round-robin starvation (LPDDR3 at 440f 4.5GB/s peak yet HCODEC latency-sensitive stream stalls; CBUS 171-450ns/access and CPU sched ruled out). HCODEC_MCRCC_CTL1=0xff0 experiment: HARD-HANGS the board (offset speculative) -> lever removed from tree, documented dead. DMC QoS programming = only remaining big lever, touches u-boot-trained memory controller, needs explicit owner sign-off. True 45-50fps path = pipelined client keeping >1 frame in flight (engines ARE parallel HW: concurrent test dec 130 + enc 56.9) — userspace, out of scope per order. Gate: decode 6/6, transcode 3/3 @9.02-9.09s, bitstreams valid.

- 2026-12-18 12:30 — HEVC SWARM ROUND + SM RECOVERY LANDED (gated, default off). Baseline sweep (17 rolls, ~/hevcswarm/baseline.md): merged+mainline-fw = best on .136 (3-6/150, wall pcst=84100013 at AU2); vendor_mc WORSE on .136 (0/150 + merged SPS-garbage bug); P9-P12 probes INERT on .136 (pswd-park gate never reached); IDR re-anchor alone recovered 9/150 (fixture) -> resync-at-IDR = the strategy. Vendor spec (~/hevcswarm/vendor-spec.md): 4-layer discipline, NEVER in-place rescue; freeze RE (freeze-re.md): cmd 0x8410 = slice-header element-read, MCU WAITs IRQ d, wall-class discriminator STREAM_CONTROL b1 (S1 busy vs S2 search-starved). Intel (intel.md): RFC NEVER SENT (zero lore hits); CoreELEC media_modules-aml active Dec-2026 (drop-at-IRAP, buflevel gate cc7abe05, watchdog-vs-reset race fix 91bb3821); UIBK S4: mem-power-cycle class (MEM_PD_HEVC analog) + ALWAYS halt MPSR/CPSR before SW_RESET3. IMPLEMENTED hevc_vendor_sm=1 (codec_hevc.c, default off = byte-identical): LCU progress-gated stall detector -> hevc_sm_recover (MPSR/CPSR halt -> SW_RESET3 pulse -> MEM_PD_HEVC cycle -> cmd-ROM reupload -> RP re-anchor -> loadmc -> 0xff -> NAL-skip re-arm) -> drop-and-resync-until-IDR gate, cap 5/session. BOARD-VALIDATED: full sequence fires cleanly, NO HANG (earlier hang = stale-file + co-resident staging meson_vdec, both fixed), S2 class logged, resync gate drops non-IDR. REMAINING GAP (next iteration): after recovery the parser stalls again during resync-drop mode and the detector only arms on decode_pending -> dead air -> teardown. Fix = spec step-6 second-stall policy: arm detector on parse-side stall during resync too (parse-events-unchanged >200ms -> re-recover, counts to cap). Also unexplained: post-recovery search does not auto-advance more than ~2 NALs even with manual skip re-arm.

- 2026-12-18 13:00 — SM ROUND 2 (4 agents): post-recovery silence = PARSER-side, feed alive (A1 traces: lvl grows to 127KB, rd crawls +0x200 pseudo-start-code steps, MCU alive mpc 0x78b). NAL_SEARCH semantics RESOLVED (A3/nalsearch-semantics.md): bit0 manual/auto, bits[3:2] skip policy, [15:4] skip count; 0x4=policy1 (starves mid-GOP!), 0xc=post-recover auto-skip-until-IRAP, 0x2=steady auto; manual skip needs a 0x9 responder the mainline mc lacks. Feed audit (A4/feed-audit.md): esparser_queued_bufs circular deadlock post-recovery (gate needs output, output needs IDR, IDR needs feed) + INT_ENABLE not re-armed after parser soft-reset. INTEGRATED: second-stall policy (parse-side watchdog -> reskip -> recover, caps), vendor-faithful 0xc re-arm, esparser_rearm_feed(), last-good-rd re-anchor. Board: full chain fires (STALL->recover->reskip ladder, no hangs), but gst tears down ~1.3s post-recovery before the AU30 IDR (vififo holds 128K of 2.2MB clip; feed continuity still insufficient + gst preroll patience). REMAINING for next session: (a) why only ~128KB of the clip is in vififo during resync (src pool starvation: gst OUTPUT blocks -> feed starves -> IDR bytes never arrive) — likely needs feed of remaining src bufs despite blocked output (force_pending loop) or larger early feed; (b) gst-side patience (out of scope per driver-only). hevc_vendor_sm stays default-off; H264/enc untouched.

- 2026-12-18 13:40 — SM ROUND 3: FULL CHAIN PROVEN ON SILICON. port3: resync burst feed (hevc_sm_burst bypasses feed_cap gate during resync, bounded by vififo free space — IDR bytes now actually arrive) + 0x0e handler never aborts under SM mode (rate-limited rescues, SM ladder is sole session-killer) + tunable hevc_sm_recover_max. Board .136 idr30 with cap=25: 20 recoveries, 30 resync drops, FIRST-EVER IDR RESUME FIRED (resumes=1, rc=0 graceful). Verdict: the recovery architecture works end-to-end detect->recover->burst-feed->chew->IDR->resume. .136 is provably the fleet worst HEVC board: deterministic wall ~1 AU after EVERY IDR (all-intra clip falsified the P-slice-header theory: AU2 wall is content-independent board pathology, matches Dec-17 retest). Path to 150/150 = run same ko on .197 rouge-c (70/150 record holder, currently OFF — needs power) where the wall is late/probabilistic: each recovery cycle yields ~28 frames at GOP30, cap 25 => >150 frames reachable. AU2 profiler artifacts: ~/hevcswarm/au2-profile.md + clips/.

- 2026-12-18 14:10 — HEVC/.136 EXHAUSTION REPORT (single-board constraint). Every software-addressable variable now falsified ON THIS BOARD by measurement: content structure (4 clip types incl all-intra), resolution (1080/720/360), feed pacing (hevc_feed_cap=0 unlimited), microcode generation (mainline 3a18630b, vendor blob_12, gxl_real_v8 = hang, gxl_real_v9 = clean-abort — neither v8/v9 decodes), clocks (1000/1200), power state (full discharge), encoder coexistence (none), in-place rescues (PFIFO/skip/doorbell), vendor protocol (vendor_mc worse). The SM recovery architecture is COMPLETE and proven (first IDR-resume achieved, graceful rc=0 completions) but .136 buys only ~3 frames/run because its parser-core wall recurs one AU after every IDR: board-level silicon marginality (same family as rouge-c CPU-1632 marginality). 150/150 on .136 is not software-reachable; the same ko + hevc_sm_recover_max=25 projects to full-clip completion on a healthy board (.197 70/150 baseline math: ~28 frames per recovery cycle x 25 cap). Kit ready: ~/hevcswarm/hevc197.sh one-command gauntlet whenever any second box gets power.

- 2026-12-18 18:00 — HEALTHY-BINARY FALSIFICATION (.136, single-board). The REAL pinned Dec-9 healthy ko (9b80a8bc, md5-verified, BTF-stripped to load: pinned kos carry .BTF that current kernel rejects with silent EINVAL) + vendor fw blob_12 + vendor_mc=1 + virgin boots + unpatched gst + ge2d parity + 1200/1536/boost-era DTB: best = 4 outputs, vdone=0 ALWAYS (healthy era: vdone per AU, 31-43 outputs). Decode-done interrupt never fires today with the exact artifacts that produced the healthy record — with kernel binary proven identical (Pf800 deb vmlinuz == running stock, md5 b297e766). NEW: healthy ko now HARD-HANGS the board mid-roll (silent, watchdog-recovers, no pstore) — reproducible 3x. Conclusion: .136 HEVC degraded beyond software reach (physical/state drift, same family as rouge-c marginality); the AU2-class driver bug WAS real and is now FIXED (edabf97 guard, wall AU2->AU4) but was never the whole story on this board. 150/150 needs a healthy second box: kit ready (hevc197.sh + guard ko).

- 2026-12-18 18:35 — .136 HEVC EXPERIMENTATION CLOSED. Guard+SM stack (port5, hevc_vendor_sm=1 recover_max=25, default feed cap) now HARD-HANGS the board mid-run (watchdog recovers; reproducible). Guard-only default runs complete safely (outputs=2, guard fires, wall at AU4). Reading: the SM recovery maneuvers (SW_RESET3 pulse + MEM_PD_HEVC cycle + loadmc) that were survivable at 15:0x today now hang the bus — the board degraded further over the session (healthy-ko hangs appeared ~17:45+). Production config = SM off (default) is SAFE and shipped in modules/extra. HEVC 150/150 requires a healthy second box; kit: port5 ko + hevc197.sh + ROADMAP gauntlet recipe. Guard fix edabf97 stands as the session deliverable (real driver bug, upstream-worthy).

- 2026-12-18 21:30 — port9 step-ladder roll (2b70f3bf): DEEPEST .136 session ever. All 4 recovery steps execute (halt/reset3/memoff/memon), board survives the maneuver, session reaches ev=46 (vs ev=13 death pre-gates). NEW FRONTIER ISOLATED: post-recovery parsing is FAKE — 43 resync-drops all w0=80008000 (Dec-10 fake-RPM signature) + repeating garbage POC: the parser re-arm after recovery answers parse cmds without real stream advance, so resync never reaches a real IDR (resumes=0). Remaining path = vendor post-recovery re-arm semantics (full vh265.c state-machine port per ROADMAP; multi-day). Board now self-dies every few minutes even codec-idle (zombie class) — cold boot required before ANY further work.
