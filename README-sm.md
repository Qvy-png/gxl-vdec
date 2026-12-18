# hevc_vendor_sm: ABANDON-AND-RESYNC-AT-IDR recovery

Deliverable of the HEVC-wall strategy (see `../vendor-spec.md` §4-L3/L4,
`../freeze-re.md` §6, `../intel.md` L1/L4 + L2/UIBK). Everything is gated
behind the existing module param **`hevc_vendor_sm`** (default **0** =
byte-identical behavior to the pre-SM driver; the SM code paths are pure
insertions + gated early-returns). The 0x0e PFIFO-rescue handler
(commit cc83fe6) is untouched and remains the `hevc_vendor_sm=0` behavior.

Build: `sm-recovery.patch` (git diff of `codec_hevc.c` vs merge-hcodec
HEAD 085611b, includes the vendor-sm skeleton base) + `meson_hcodec.ko`
(built with the fatbird podman recipe; md5 in `results.log` convention).

## Flow

```
decode_poll (work ctx, ~2ms cadence, decode_pending && DEC_STATUS==0x5)
   │
   ├─ sample HEVC_PARSER_LCU_START (0xc490)
   │     changed  -> reset tracker (LCU advance = progress)
   │     unchanged >=2 samples AND >200ms window (vendor
   │     decode_timeout_val=200ms, decode_timeout_count=2)
   │     AND not yet triggered for this ev_seq (once per picture)
   │
   ├─ WALL-CLASS LOG (reads only):
   │     STREAM_CONTROL bit1 set  -> "hevc-sm: wall S1(busy)"
   │     else                     -> "hevc-sm: wall S2(search-starved)"
   │     (line carries sc/ss/vl/fl/lvl/rd/plcu for the discriminator)
   │
   ├─ recovers >= 5 (HEVC_SM_RECOVER_MAX) -> amvdec_abort (old abort path)
   │
   ├─ hevc_sm_recover()            ── the full core recovery (below)
   ├─ sm.resync = 1                ── drop-and-resync gate armed
   └─ codec_hevc_pswd_arm()        ── keep the watchdog alive through
                                      the post-recovery boot handshake

ISR body (parse-done / RPM path, codec_hevc_isr_body):
   while sm.resync (or wait_keyframe):
      nal != IDR (19/20)  -> skip decode: DEC_STATUS=4 + MAIN_REQ
                             re-arm next parse, NO decode, NO output
      nal == IDR          -> clear sm.resync, resume normal chain
                             (IDR resets DPB semantics anyway)
```

## Recovery rung — `hevc_sm_recover()` exact order

Extends `codec_hevc_p10_recover` (the faithful vendor `hevc_recover`
port) with the two levers the vendor lacks but the RE demands: the UIBK
**MEM power-cycle** (the "register resets don't help" class — the frozen
cmd-26 element-read sequencer state lives in the core's internal
memories) and the **uCode reload** that the power-cycle makes mandatory
(the vendor's `amhevc_loadmc` is commented out precisely because it
never cycles the memories).

1. **amhevc stop**: `HEVC_MPSR=0` + `HEVC_CPSR=0`, `msleep(20)`
   — UIBK rule: AMRISC fully halted BEFORE SW_RESET3.
2. **`DOS_SW_RESET3` pulse** bits {3,4,8,11,12,14,15,17,18,19} then 0
   (vendor vh265.c:7131 bit set; bit3 parser, bit4 parser_state,
   bit14 iqit mem-init).
3. **MEM power-cycle**: `DOS_MEM_PD_HEVC=0xffffffff`, `udelay(500)`,
   `=0`; then re-assert `DOS_GCLK_EN3=0xffffffff` (clocks kept ON —
   never write ucode into a clock-gated core).
4. **Re-init (p10 body)**: parser engine regs (SHIFT/CABAC/
   PARSER_CORE/PARSER_VERSION/PARSER_IF), **37-word cmd-ROM reupload**
   via `HEVC_PARSER_CMD_WRITE` + SKIP_CFG_0..2, stream regs reseed at
   the saved rd/wr (legal now: core halted — NEVER write STREAM_RD_PTR
   while live), SHIFT_BYTE_COUNT rebaseline, DECODE_SIZE restore,
   esparser PFIFO reset (0x00 BIT15 pulse, 0x18/0x1c=0, 0x30=0xffff).
5. **MAN_RD_PTR bracket** (vendor vh265.c:7106/10121):
   `PARSER_ES_CONTROL |= ES_VID_MAN_RD_PTR` → `PARSER_VIDEO_RP =
   current STREAM_RD_PTR` → clear `ES_VID_MAN_RD_PTR`; then
   `esparser_refetch_region(rd..wr)`.
6. **loadmc**: `request_firmware(sess->fmt_out->firmware_path)` + IMEM
   DMA (mirror of `vdec_hevc_load_firmware`, vdec_hevc.c:33).
7. **Boot**: scratch restore + AUX, INT/SHIFT re-init,
   `NAL_SEARCH_CTL=0x4` auto, `WAIT_FLAG=1`, MBOX1 clr+mask (+MBOX0),
   `MPSR=1`.
8. **Kick**: `DEC_STATUS=0xff ACTION_DONE` + `AMRISC_MAIN_REQ`.

## Register offsets used

| name | offset | window | role |
|---|---|---|---|
| HEVC_DEC_STATUS_REG (SCRATCH_0) | 0xc300 | DOS | st==0x5 gate, 0xff tail |
| HEVC_MPSR / HEVC_CPSR | 0xcc04 / 0xcc84 | DOS | amhevc stop/boot |
| HEVC_MCPU_INTR_REQ | 0xcc14 | DOS | AMRISC_MAIN_REQ=0x04 kick |
| HEVC_ASSIST_MBOX1_CLR/MASK, MBOX0_CLR/MASK | 0xc1d4/0xc1d8, 0xc1c0/0xc1c8 | DOS | irq re-arm |
| HEVC_WAIT_FLAG (SCRATCH_E) | 0xc338 | DOS | =1 tail |
| NAL_SEARCH_CTL (SCRATCH_I) | 0xc348 | DOS | 0x4 auto-search |
| HEVC_DECODE_SIZE (SCRATCH_N) | 0xc35c | DOS | watermark restore |
| HEVC_AUX_ADR / AUX_DATA_SIZE (SCRATCH_L/M) | 0xc354 / 0xc358 | DOS | aux re-arm |
| HEVC_STREAM_CONTROL | 0xc404 | DOS | bit1 fetch-busy (RO), bit0/bit3 reseed |
| HEVC_STREAM_START/END/WR/RD/LEVEL/FIFO_CTL | 0xc408/0xc40c/0xc410/0xc414/0xc418/0xc41c | DOS | reseed at live rd |
| HEVC_SHIFT_STATUS | 0xc42c | DOS | bit2 startcode-searching (class), bit1\|0 re-latch |
| HEVC_SHIFT_BYTE_COUNT | 0xc434 | DOS | rebaseline (nb math) |
| HEVC_CABAC_CONTROL / PARSER_CORE_CONTROL | 0xc440 / 0xc44c | DOS | engine re-init |
| HEVC_PARSER_CMD_WRITE | 0xc448 | DOS | 37-word cmd-ROM (BIT16 first) |
| HEVC_PARSER_INT_CONTROL | 0xc480 | DOS | irq routing re-init |
| HEVC_PARSER_LCU_START | 0xc490 | DOS | **stall detector sample** |
| HEVC_PARSER_CMD_SKIP_0..2 | 0xc4a0..0xc4a8 | DOS | skip cfgs |
| HEVC_IMEM_DMA_ADR/COUNT/CTRL | 0xcd04/0xcd08/0xcd00 | DOS | loadmc DMA |
| DOS_SW_RESET3 | 0xfcd0 | DOS | reset pulse (order step 2) |
| DOS_MEM_PD_HEVC | 0xfccc | DOS | **MEM power-cycle (order step 3)** |
| DOS_GCLK_EN3 | 0xfcd4 | DOS | clock re-assert before loadmc |
| PARSER_ES_CONTROL | +0x5c | parser | bit0 ES_VID_MAN_RD_PTR bracket |
| PARSER_VIDEO_RP | +0x8c | parser | = STREAM_RD_PTR under MAN_RD_PTR |
| PARSER_VIDEO_LEVEL | +0x90 | parser | wall-class log |
| PARSER_FETCH_LEVEL (fl) | +0x10 | parser | wall-class log |
| PARSER_CONTROL / PFIFO_WR / PFIFO_RD / INT_STATUS | 0x00 / 0x18 / 0x1c / 0x30 | parser | PFIFO reset |

## Log lines (grep on .136)

- `hevc-sm: wall S1(busy) ...` / `hevc-sm: wall S2(search-starved) ...` — class at trigger
- `hevc-sm: STALL plcu=... >200ms -> recover N/5 + resync-at-IDR`
- `hevc-sm: RECOVER rd=... sbc=...->...` / `hevc-sm: dsz cleared by reset`
- `hevc-sm: loadmc <n> bytes meson/vdec/gxl_hevc.bin ok|FAIL`
- `hevc-sm: recovery done, ACTION_DONE kicked`
- `hevc-sm: resync drop nal=<t>` (rate-limited, per dropped picture)
- `hevc-ev: IDR reached, resume decode` — resync gate released
- `hevc-sm: recover cap 5 reached -> abort`
- `hevc-sm: stop state=... recovers=N resync=S` — session summary

## Tunables

- `hevc_vendor_sm` (bool, default 0) — master gate for everything above.
- `hevc_sm_wait_ms` (int, default 50) — skeleton wait-for-consume
  checkpoints (unchanged from the skeleton).
- Compile-time: `HEVC_SM_STALL_MS=200`, `HEVC_SM_STALL_COUNT=2`,
  `HEVC_SM_RECOVER_MAX=5` (vendor decode_timeout_val/count; cap per task).

## Explicitly NOT changed

- `hevc_vendor_sm=0` path: detector block, resync gate and recovery are
  unreachable; the only ungated additions are the inert struct fields,
  the `#include <linux/firmware.h>` and the IDR-clear of the never-set
  `sm.resync` (no-op).
- The 0x0e handler (capped PFIFO rescues) stays as-is for the old mode.
- H264 / MPEG / VP9 / encoder code paths untouched (single-file diff).
- `codec_hevc_p10_recover` untouched (still available under
  `hevc_p10_recover` for A/B).
