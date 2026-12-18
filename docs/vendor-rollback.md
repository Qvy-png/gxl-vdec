# Vendor restore_decode_state — full recipe (decoded 2026-12-18 late)

Source: ~/hevcswarm/vh265_android-tv-13.0.0_r0.2.c (Android-tv-13.0.0_r0.2 media_modules)

## Model
The vendor survives a stalled picture by **software checkpoint + re-decode of the SAME
picture**, not by skipping forward. Module param `data_resend_policy = 1` DEFAULT ON
(line 201; bit0 gates the whole path).

## Checkpoint sites (backup_decode_state, line 2205)
1. Session init (line 2381) — baseline snapshot.
2. **Per-picture, in vh265_start (line 13896)** — immediately before arming the
   process-time watchdog and kicking the decode command. Fields saved (2206-2214):
   m_pocRandomAccess, curr_POC, iPrevPOC, iPrevTid0POC, start_parser_type,
   start_decoding_flag, rps_set_id, pic_decoded_lcu_idx, decode_idx.

## Rollback (restore_decode_state, line 2218), called ONLY as pair with amhevc_stop (10655-10656)
Call context: DEC_RESULT path when the MCU requests data resend for the in-flight
picture (frame-based vdec, data_resend_policy bit0):
1. If no more input: just record LCU_START and return (EOS special case).
2. Discard decoding_pic: clear error_mark/output_ready/show_frame/output_mark/
   referenced, POC=INVALID_POC, put_mv_buf (release capture buffer),
   release_aux_data, NULL it.
3. If decode_idx - decode_idx_bak > 1: walk ALL MAX_REF_PIC_NUM slots; any pic with
   decode_idx >= bak AND != (decode_idx-1) gets the same discard treatment
   ("release error buffer") — i.e. every DPB picture created after the checkpoint dies.
4. Restore the 9 saved fields from _bak.
5. pic_list_init_flag 1->0.
6. Caller sets DEC_RESULT_AGAIN -> vh265_start re-issues the decode command for the
   same AU from the restored state.

## Why our reskip approach fails on .136
Skip-until-IRAP (NAL_SEARCH_CTL=0xc) needs a WORKING search engine; on .136 the
search rejects everything ~10 ms after the first park (port12 trace: reskip fired
20x, every one answered by dst=0e in 10-20 ms). Backward retry re-uses the last
state that demonstrably produced output — it never asks the dead search for help.

## port13 mapping to mainline codec_hevc.c
- Checkpoint fields (struct codec_hevc additions): curr_poc, collocated_{mx,my,enabled,
  slice_type}, slice_addr/slice_segment_addr, plus a generation counter mirroring
  decode_idx; save site = codec_hevc_decode (just before the 5-kick / DEC_CMD decode
  command), mirroring vh265_start:13896.
- Rollback site = hevc_sm stall path BEFORE hevc_sm_recover's HW maneuvers:
  amvdec_abort-equivalent halt (MPSR/CPSR=0 — already step1), then:
  1. discard hevc->cur_frame (vb2_buf_done STATE_QUEUED to return buffer without output)
  2. free frames_list entries with gen > checkpoint gen (keep ref_frames_list as of
     checkpoint: mark referenced per saved state — mainline frames carry .referenced)
  3. restore saved fields
  4. re-command decode of the same AU (5-kick + doorbell) — NOT parse-next.
- Gate: hevc_vendor_sm only (default-off byte-identical), one rollback per park
  (retry_bak guard), then fall through to existing recover ladder if retry fails.

## Test protocol (needs a live board)
port12 gauntlet recipe + new counter: "hevc-p13: rollback gen=%u" lines; success =
outputs climbing past the park WITHOUT resumes (retry, not skip) and no pcst park
recurrence at the same rd.
