# Vendor state-machine port — design (P-core, started entry 31)

Goal context: every bounded ko-level lever is exhausted (events P3b/P5/P4, control
bits P6, counter pair P7). Best sustained = 43/150 (boot lottery). The wall is the
MCU-internal parser-core freeze (pcst=a41f03e0/84100013, rd frozen, host commands
land nowhere) arriving right after a host "parse next" (4-kick) at pic ~30.
This doc maps the vendor single-instance state machine and decomposes the port
into bounded, individually-testable steps.

## 1. Vendor architecture (vh265.c, khadas 1bd6972c = S905W Android lineage)

**The vendor driver is purely REACTIVE in single-instance mode (m_ins_flag==0),
which is the GXL box case.** The host never commands "parse the next picture".

DEC_STATUS vocabulary (vh265.c:579-606):
  1/2/3 = parse VPS/SPS/PPS | 4 = parse CODED_SLICE_SEGMENT (header)
  5 = SEGMENT_DAT (decode the slice) | 8 = SLICE_SEGMENT_DONE (host event)
  9 = NAL_SEARCH_DONE (host event) | a = DECPIC_DATA_DONE | c/d = SEI
  20/22/24 = BUFEMPTY class | f0 = DISCARD_NAL | fd = DEC_CONT | ff = ACTION_DONE (search)

Session start — `run()` (vh265.c:9461), ONCE per session, not per picture:
  1. hevc_reset_core, vdec_prepare_input -> chunk (one AU-aligned pull)
  2. start_shift_bytes = READ(HEVC_SHIFT_BYTE_COUNT)
  3. amhevc_vdec_loadmc_ex("vh265_mc") — mc loaded per session
  4. vh265_hw_ctx_restore (reprograms SCRATCH backup regs + parser state)
  5. vdec_enable_input — esparser feed runs continuously underneath
  6. WRITE(DEC_STATUS, ACTION_DONE=0xff)   <-- starts the SEARCH engine
  7. frame-based only: WRITE(SHIFT_BYTE_COUNT, 0); WRITE(DECODE_SIZE, r)
  8. backup_decode_state; mod_timer(check_timer); amhevc_start()

Steady loop — every host action is an ISR-thread RESPONSE to an MCU event
(`vh265_isr` 8076 latches DEC_STATUS -> `vh265_isr_thread_fn` 7331):

  MCU event            host response (always DEC_STATUS write PAIRED with
                       AMRISC_MAIN_REQ; WAIT_FLAG BIT(1) cleared on skip paths)
  ---------            --------------------------------------------------------
  0x9 SEARCH_DONE      read CUR_NAL_UNIT_TYPE -> parse_type:
                         VPS->1, SPS->2, PPS->3,
                         IDR/CRA/BLA...->4 (+have_valid_start_slice=1),
                         slice w/ vps+sps+pps->4, else f0 DISCARD;
                         when all headers seen: NAL_SEARCH_CTL=0x2 (auto),
                         config_decode_mode
  0x8 SEGMENT_DONE     get RPM (dma_sync + word copy), vui/bit-depth,
                       hevc_slice_segment_header_process (DPB: new_pic,
                       apply_ref_pic_set @2987, output_pic) then:
                         ret==0 -> WRITE(5 SEGMENT_DAT)+MAIN_REQ  (decode)
                         ret<0  -> AGAIN/restore (m_ins) or stall
                         ret>0  -> skip: WAIT_FLAG&=~2, WRITE(ff)+MAIN_REQ
  0xc SEI_DAT          process_nal_sei -> WRITE(d SEI_DAT_DONE)
  0x20/0x24 BUFEMPTY   (stream-based) dec_result=GET_DATA -> vh265_work
                       9109: DECODE_SIZE += r; if DEC_STATUS==24 -> ff else fd
  0x23 OVER_SIZE       fatal_error, return
  EOS naltype          flush_output, WRITE(f0)+MAIN_REQ

**Critical property: after the host commands decode (5), the MCU decodes the
slice AND searches to the next AU on its own, then raises 0x9. There is NO
"4 after decode-done" anywhere in the vendor single-instance flow.** The
per-picture loop is: 9 -> 4 -> 8 -> 5 -> (MCU: decode+search) -> 9 -> ...

`vh265_work` DEC_RESULT_DONE (9226) is the m_ins path; single-instance output
bookkeeping happens inside header process / apply_ref_pic_set / flush_output,
not on a decode-done event.

## 2. Mainline architecture (codec_hevc.c, our tree @ e6310969 lineage)

Mainline mc model is HOST-DRIVEN: after decode-done the host explicitly writes
DEC_STATUS=4 + kick to command the next parse ("parse next"). Sites that do it:
  - ISR decode-done tail (~3105, non-vendor)
  - ISR DOORBELL-DONE (~3199, non-vendor)
  - decode_poll vendor DONE arbiter (~2964-2976): st=05-echo + INTR 0x500 +
    30 ms settle -> "vendor DONE -> parse next" 4-kick + pswd_arm
  - decode_poll generic done tail (~3105)
  - parked-side re-kicks: pswd (P3a), PARKED-ACK nibble 4/6 (P3b/P5),
    halt-window STARVE recipe (P4)

Our vendor_mc hybrid keeps the HOST-DRIVEN skeleton and bolts vendor semantics
onto it (prot_init replica, DECODE_SIZE watermark, NAL-dialect remap st<=0x27
-> parse-done, single arbiter). The 4-kick after decode-done REMAINS.

## 3. The delta this port attacks

Observed wall (entries 3-5, 26-30, all consistent): healthy chain ~30 pictures at
7.7 fps, then host vendor-DONE -> 4-kick; MCU answers as INTR_REQ=0x504 LEVEL
with NO mbox1 pulse (already-serviced command), parser core freezes mid-parse
(pcst=a41f03e0, rd frozen, mpc hot 0x6f1-0x6f3). All host-side state is provably
correct at that moment (P6: control bits == healthy == init; P7: dsz/sbc pair
consistent). The only semantic mismatch left between us and the vendor is
ARCHITECTURAL: we send a parse command the vendor never sends, into an MCU that
in vendor semantics is expected to raise its own 0x9 when it has searched ahead.
The 4-kick racing the MCU's autonomous search is the prime suspect for the
mid-parse core freeze.

## 4. Port decomposition (bounded, one step per entry)

P8a — REACTIVE decode-done (first empirical test, ko-level):
  In vendor_mc mode ONLY, at the vendor DONE arbiter (decode_poll ~2964):
  do the completion bookkeeping (pending=false, dpb/output as today) but
  DO NOT write DEC_STATUS=4+kick. Instead arm a search-wait poll
  (reuse decode_poll cadence, 20 ms):
    - if an MCU event arrives first (mbox1 -> ISR: 0x9 dialect or 0x8) ->
      log AUTONOMOUS, normal reactive path continues (ISR already maps
      st<=0x27 dialect -> parse-done).
    - after SW_TIMEOUT_MS (start 100 ms) with no event -> FALLBACK: send the
      old 4-kick, log FALLBACK (preserves today's behavior as floor).
  Counters printed at session end: autonomous vs fallback.
  VERDICT SPACE:
    autonomous >> fallback => vendor mc DOES chain decode->search; the 4-kick
      is poison; proceed to strip the other parse-next sites + P8b.
    fallback ~= 30 then freeze anyway => mc does NOT chain on this blob;
      reactive model dead; wall is elsewhere (report + RFC update).
    mixed => race; tune timeout.
  Safety: pure ko, live-deploy /tmp only, hevc-wd active, watchdog fallback
  keeps old behavior as floor — worst case = current wall.

P8b — session-start alignment (only if P8a autonomous):
  Move DECODE_SIZE/SBC init + ACTION_DONE to a once-per-session start like
  run() (currently per-picture config), keep continuous esparser feed
  (P2 proved feed is not the wall). Adopt skip-path WAIT_FLAG BIT(1) clear
  discipline exactly where vendor clears it.

P8c — full chunk-feed (last):
  vdec_prepare_input per-picture chunk + GET_DATA response discipline on
  BUFEMPTY (DECODE_SIZE += r then fd/ff). Only ported if P8a/b leave a gap;
  may turn out unnecessary.

## 5. Measurement protocol (unchanged harness)

Board board-A (primary) + board-B (second arm once provisioned): prep.sh hygiene,
run-one.sh (45 s KILL gst), outputs count, dmesg grep AUTONOMOUS/FALLBACK +
existing PARKED-ACK/pswd lines. Same-boot A/B (old ko vs P8a ko via
force-live.sh), >=3 rolls before any verdict (lottery spread, entry-27 rule).
Record ko md5 per roll. Evidence -> testdata/board-p8a-boot<id>-roll<N>.txt.

**SUPERSEDED by board doctrine v2 (entry 82+): board-D-wifi = crash-lottery board (all
risky kos, reboot-per-roll), board-A = validated-soak lab ONLY (never untested ko),
board-B/board-C = VDEC factory-dead (fake-RPM w0=80008000 class) — parse-side only.
§5's board list is dead; the harness scripts themselves survive (ladders now
rolls-per-boot, same-boot retry, no forced reboot after a death — entry-78).**

## 6. DELTA — post-P13 port plan (entry 91, host-side)

What changed since §1-§5 were written (entries 31-32):

1. **§4 P8a verdict RE-AUDITED as CONFOUNDED (entry 84).** AUTONOMOUS=0/FALLBACK=38
   was measured on an mc whose search engine was never armed vendor-style: the
   vendor arms ONCE per session with DEC_STATUS=0xff (run():9555) + NAL_SEARCH_CTL
   0xc init (:7182) + 0x2 skip-disarm after first full header (:7741); our hybrid
   does none of the three (CTL=0x4 forever, preroll 5-kick). "Reactive model dead"
   is NOT proven — it is PENDING on P13 (docs/p13-session-start-delta.md), which
   param-gates exactly those three disciplines (ko p13b-cad05477, ladder ready,
   queued pre-chain on board-D-wifi's next healthy boot). P8b is SUBSUMED by P13.
2. **The wall spin is now NAMED at firmware level (RE entries 20-21).** Minimal CFG
   model of blob_12 covers 40/40 observed mpc values; the a41f03e0-class wall
   substates are CMD_FETCH / STREAM_RD-ack RE-SERVE loops — the MCU is alive and
   hot-polling the parser-command registers, waiting on a re-serve condition the
   host never satisfies in our command dialect. This is consistent with §3's
   "4-kick racing the autonomous search" story but sharpens it: the freeze is the
   MCU re-serving a FETCH/ack handshake, not a crashed core. Host-side register
   hygiene is provably complete (P6/P7); the missing piece is the COMMAND SEQUENCE
   the vendor's 0xff/0xc/0x2 discipline establishes.
3. **RPM/strobe consumption is LOAD-BEARING (H11 finding, entries 88+90).** Same-boot
   A/B on healthy board-D-wifi boot 2c712ed4: h11=0 -> 70/150 vs h11=1 (skip the
   SCRATCH_F strobe wait+drain/ack) -> 2/150, strb=0. The mc gates its next step
   on the host CONSUMING the RPM strobe (SCRATCH_F FIFO drain + write-0 ack);
   the FIFO *data* never reaches the parse path (overlay clobbered by the DRAM
   read below — entry 90), so only the drain/ack half matters. ANY port step must
   preserve that consumption discipline at every 8/0x9-equivalent transition —
   it is the vendor's "get RPM" (§1 SEGMENT_DONE row) and it is not optional.
4. **Board-delta bands are real:** p4off known-best sustains 70/150 on board-D-wifi but
   only 31-32 on board-A (same ko, same stream) — verdicts must never be pooled
   across boards; A/B only same-boot same-board.

### Post-P13 decision tree (the actual remaining port)

**Branch A — P13 shows AUTONOMOUS>0 (p13=7 arm):** reactive chaining EXISTS when
armed vendor-style; §4's original plan revives with corrected premises:
  A1. Strip the vendor-DONE 4-kick ENTIRELY (no FALLBACK) at the decode_poll
      arbiter; per-picture loop becomes 9->4->8->5->(mcu decode+search)->9.
  A2. Port the 0x9 SEARCH_DONE response: read CUR_NAL_UNIT_TYPE -> parse_type
      1/2/3/4/f0 selection (§1 table) instead of blind next-parse.
  A3. Chunk-feed (old P8c) stays UNNECESSARY — P2 proved the continuous esparser
      feed delivers the whole clip; feed was never the wall.
  Expected payoff: the 4-kick collision disappears with the kick.

**Branch B — P13 still AUTONOMOUS=0 with engine provably armed** (ff-arm + CTL
disarm logged per session): blob_12 genuinely does not chain; the reactive model
is dead on SOUND evidence and §4's verdict space case-2 closes the P-core
direction. Remaining port = make the HOST-DRIVEN loop never collide:
  B1. Replace the timed vendor-DONE 4-kick with an EVENT-DRIVEN parse-next: only
      kick when the MCU has actually left the CMD_FETCH/STREAM_RD re-serve spin
      (mpc outside the named wall windows — the RE CFG model gives the exact
      mpc ranges; H8 histogram param is the existing probe).
  B2. Port the BUFEMPTY GET_DATA top-up discipline (§1: DECODE_SIZE += r, then
      ff if st==24 else fd) — the vendor's stream-starvation re-arm, untested
      territory for us since our feed never starves mid-session (P2).
  B3. H10 sticky-WAIT_FLAG result folds in here (bit1 clear sites).

**Branch C — P13 changes the outputs band WITHOUT aut>0** (any arm): session-start
itself matters; fold the winning bit-mask into the known-best config and re-baseline
the board-D-wifi band before any further port step.

Sequencing note: H11 confirmation (skip arm dead, 2/arm) runs LAST in the .178
chain (entry-88 reorder) — its verdict only re-validates constraint 3 above, it
does not gate A/B/C. H13 v3 tracer (session-gated register readout) is the
instrument for reading mpc/pcst INSIDE the wall spin if branch B1 needs the
exact re-serve exit condition.

Risk frame unchanged: all P13 values are vendor-native writes (0xc/0x2/0xff),
new TIMING only, no new offsets; every step lives behind a 0644 param, A/B-safe,
live-deploy /tmp on board-D-wifi only.
