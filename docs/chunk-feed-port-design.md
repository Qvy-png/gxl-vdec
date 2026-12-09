# Vendor state-machine port — design (P-core, started tick 31)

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

Observed wall (ticks 3-5, 26-30, all consistent): healthy chain ~30 pictures at
7.7 fps, then host vendor-DONE -> 4-kick; MCU answers as INTR_REQ=0x504 LEVEL
with NO mbox1 pulse (already-serviced command), parser core freezes mid-parse
(pcst=a41f03e0, rd frozen, mpc hot 0x6f1-0x6f3). All host-side state is provably
correct at that moment (P6: control bits == healthy == init; P7: dsz/sbc pair
consistent). The only semantic mismatch left between us and the vendor is
ARCHITECTURAL: we send a parse command the vendor never sends, into an MCU that
in vendor semantics is expected to raise its own 0x9 when it has searched ahead.
The 4-kick racing the MCU's autonomous search is the prime suspect for the
mid-parse core freeze.

## 4. Port decomposition (bounded, one step per tick)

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

Board .104 (primary) + .136 (second arm once provisioned): prep.sh hygiene,
run-one.sh (45 s KILL gst), outputs count, dmesg grep AUTONOMOUS/FALLBACK +
existing PARKED-ACK/pswd lines. Same-boot A/B (old ko vs P8a ko via
force-live.sh), >=3 rolls before any verdict (lottery spread, tick-27 rule).
Record ko md5 per roll. Evidence -> testdata/rouge-p8a-boot<id>-roll<N>.txt.
