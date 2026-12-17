# R3 — vdone-without-output: the gate is host-side, plus the mcu's decode-done echo proven

Executed 2026-12-10 (hevc-re work log entry 5, workstation-only). Question: which mcu state
emits vdone but never triggers pic output (our `outputs=0 vdone=195 dpb=0` wall)?
Answer from combined static-fw + vendor-host + archived-log analysis: **no mcu state
does** — `vdone` in our harness is a host-side arbiter acceptance of the INTR_REQ
`0x5xy` LEVEL, and the storm rolls show it consuming a level that provably means
"decode command NOT yet consumed". Artifacts: `scripts/mc_r3_gates.py` (segmented
CFG + echo tracker).

## 1. Metric anatomy (what the wall signature actually counts)

From `~/hevc-unattended/clk*-roll.sh`: `vdone = grep -ci 'vendor done'` — the
`hevc-pol: vendor done` print in `codec_hevc_decode_poll` (codec_hevc.c:2581),
fired when `hevc_vendor_mc && decode_pending && (INTR_REQ & 0xff0) == 0x500`.
`dpb = grep -c 'DPB: +poc'` (prepare_new_frame success). `outputs = 'done, ts'`.
So vdone=195/dpb=0 does NOT mean "HW decoded 195 frames" — it means the poll
arbiter declared done 195 times while the parse→prepare chain never produced a
single DPB entry.

## 2. Log-mining discriminator (offline, existing testdata captures)

`vendor done` lines across all archived runs, grouped by INTR nibble + DEC_STATUS:

| signature | count | runs |
|---|--:|---|
| `intr=504 st=05` | **292** | storm-class logs only (p5-roll7, p3b, p6×2, p7, pswd) |
| `intr=500 st=05` | 159 | healthy-class (board-dmesg-34945259-p2-fullfeed: 30 done = 30 DPB = 30 outputs, 1:1) |
| `intr=502/506 st=05` | 4 | mixed |

The nibble is the command the mcu last ACKed (4 = parse-echo ack, per P3(b) notes);
`st=05` = host's decode command still latched. So at every storm "done" the mcu
had **not consumed the 5-kick** — the level `0x504` is the stale parse-ack, and our
arbiter's `(inq & 0xff0) == 0x500` test accepts any nibble, including 4. Healthy
runs show nibble 0 (mcu went idle after really servicing the decode). The vendor
never lets this stand: its INTR level is consumed only in matched command context
(vh265.c threaded ISR routes explicit DEC_STATUS echoes, not a level scan).

Mechanistic chain of the storm: P4's ungated parked STARVE takeover commands a
decode (5-kick) while the mcu is mid-parse → mcu never services it (nibble stays 4)
→ poll sees 0x504 → hollow "vendor done" → `codec_hevc_vendor_done` → parse-next
4-kick → repeat at poll cadence → vdone climbs past the clip length, dpb=0.
This is consistent with the entry-61 bisect note (live-vs-flash regression pointing
at the two UNGATED parked-side mechanisms).

## 3. Firmware proof: the mcu's real decode-done echo is DEC_STATUS=0xe

Segmented CFG over blob_12 (`mc_r3_gates.py`, echo = LI→DMEM→SCRATCH_0 propagation):
window 0xc92–0xd02 is a NAL-dispatch table staging vendor-enum echo constants —
`LI r9,0xc` (SEI_DAT), `0xd` (SEI_DAT_DONE), **`0xe` (NAL_DECODE_DONE)**, `0xf`
(DISCARD_NAL) — with the segment's resolved `st [SCRATCH_0],r9` store propagating
**echo=14 (0xe)**. Cross-check vendor host: `vh265.c:7441–7510` routes
`DECPIC_DATA_DONE (0xa)` and `NAL_DECODE_DONE (0xe)` to the **pic_done** path
(`read_decode_info` → `decoding_pic=NULL` → `DEC_RESULT_DONE`), never to the parse
path. Our ISR (codec_hevc.c:3647–3659) coerces every `st <= 0x27` except 4/5/8 —
including 0xa/0xe — into the parse path, where `process_rpm` rejects the
decode-phase RPM. In the archived logs the ISR-side `vendor NAL` print count is 0,
so 0xa/0xe echoes (if emitted) are landing parked-side in `stq`, where the
PARKED-ACK gate also routes them to parse-done. Second gate, same misroute.

## 4. H4 mechanism REFUTED (correction)

H4 assumed the mcu's MPRED_INT_STATUS poll can never be satisfied because mainline
never programs `HEVC_MPRED_INT_EN (0xc80c)`. New evidence: the **vendor host never
programs it either** — the only MPRED_CTRL1 bit24 write in vh265.c lives inside
`config_hevc_clk_forced_on()`, a dead `#ifdef CONFIG_HEVC_CLK_FORCED_ON` knob with
zero call sites (already tested: hangs the board). And the mcu writes no 0xc80c
(R2 store inventory: MPRED window = VERSION×6, CTRL1, PIC_SIZE_EXT×2, DBG_MODE0,
DBG2_DATA_0). So `INT_EN==0` is the vendor-normal state; the poll must read raw
status bits. H4's read is still a useful diagnostic but its "gap" premise is dead.

## 5. R3 verdict — candidate gates, ranked

1. **G-A (host arbiter)**: nibble-4 stale parse-ack consumed as decode-done (§2).
   Pure host-side, one-condition fix + doorbell re-kick fallback. → H7.
2. **G-C (echo misroute)**: mcu decode-phase echoes 0xa/0xe forced into parse path
   (§3). Host-side routing fix, needs one board run to confirm emission. → H8.
3. **G-B (mcu poll gates)**: MPRED/SAO INT_STATUS polls (segs 0x16d/0xf26) — H4's
   why changed (raw status, not EN-gated); readback still localizes where the mcu
   parks when a decode IS commanded and consumed. → H9 (replaces H4).

## 6. Next

R4 (feed-path diff) is unblocked and partially pre-answered by §2: the handshake
diff at the wall is not WAIT_FLAG/INT_CONTROL (P6 proved healthy values) but the
**completion-consumption context** — vendor consumes done only in matched
command+nibble state, mainline arbiter level-scans. Fold that into R4's writeup.
