#!/bin/bash
# H13 step-code capture session — v2 ordering (entry 80 lesson).
# ONE powered window now covers H13 (step codes) + H17 (C band, cband=1)
# + H15/H16 (parser window + shift regs, parserwin=1) via h13poll v9
# (v6 = R31 fold-in: ELEMENT_RESULT 0xc43c + PARSER_INT_STATUS 0xc484
# bit0/bit8 toggle arbiter, docs/re-r31-fieldmap.md;
# v7 = R32 fold-in: += STREAM_WR_PTR 0xc410, SHIFT_STARTCODE 0xc424,
# PARSER_CORE_CONTROL 0xc44c, LCU_START 0xc490, MEM_RD/WR_ADDR
# 0xc4b0/0xc4b4 + R32-VERDICT line, docs/re-r32-parserwindow.md;
# v8 = R33 fold-in: += CMD_STATUS 0xc454 pcst field decode (fn[9:5]==31 +
# st[4:0]==0 = wall substate), MANUAL_CMD read-map (parser_command==0x29 +
# cabac_ready bit21), LCU_INFO uiLin position witness, QUANT_READ
# marker-bit arbiter + R33-VERDICT line, docs/re-r33-parserfields.md;
# v9 = R34 fold-in: += CABAC_LEFT_INFO 0xc478 in pw set (mcu inject-arm
# gate, R33 correction), MANUAL_CMD[20:16]-vs-CMD_STATUS[4:0] equality
# arbiter + decodeBin[31]/cabac_ready[21] starvation arbiter at the wall
# + R34-VERDICT line, docs/re-r34-cmdstatus.md.
# ENTRY 139 FIX: remote md5 gate was stale at v6 while scp shipped v7 —
# would have aborted every session; all three sites now v9.)
# CRITICAL: hevc-assist register reads are ONLY safe while a decode session
# holds the VDEC block powered. A read while idle/clock-gated SILENTLY
# HARD-HUNG board-A (no pstore). So: start the roll FIRST, insmod the poller
# 3 s in with duration ending BEFORE the gst KILL, rmmod while session alive.
# Usage: h13-session.sh <board-ssh> <ko-dir-on-board>   (run from workstation)
# Board must be board-D (board-D-wifi, UART-recoverable) — NOT board-A (production).
set -u
SSH_BASE=${1:?"ssh target e.g. root@board-D-wifi"}
SSH="ssh -o ConnectTimeout=8 -o BatchMode=yes -i ~/Code/gxl-venc/deploy_key $SSH_BASE"
POLLER_MD5=2c0585ba769021027632e965488d445e
ROLL_S=50; POLL_DELAY=3; POLL_DUR_MS=40000

timeout 12 $SSH true || { echo "H13: board unreachable"; exit 1; }
# BOARD ALLOWLIST (doctrine): board-D only — never board-A production, never others.
HN=$(timeout 10 $SSH 'hostname' 2>/dev/null)
case "$HN" in
  board-D|board-D) ;;
  *) echo "H13: board hostname '$HN' NOT ALLOWED (board-D/board-D-wifi only) — refusing"; exit 1 ;;
esac
BID=$(timeout 10 $SSH 'cut -c1-8 /proc/sys/kernel/random/boot_id')
echo "H13: boot=$BID"
timeout 20 scp -q -i ~/Code/gxl-venc/deploy_key ~/hevc-unattended/ko/h13poll-v9.ko "$SSH_BASE:/tmp/h13poll.ko" || { echo "H13: scp poller failed"; exit 1; }
timeout 20 scp -q -i ~/Code/gxl-venc/deploy_key ~/hevc-unattended/ko/p4off-5663e867-meson-vdec.ko "$SSH_BASE:/tmp/meson-vdec-live.ko" || { echo "H13: scp ko failed"; exit 1; }

timeout 15 $SSH 'cat > /tmp/h13-run.sh' <<'REMOTE'
#!/bin/bash
set -u
md5sum /tmp/h13poll.ko | grep -q 2c0585ba769021027632e965488d445e || { echo "H13: poller md5 mismatch"; exit 1; }
md5sum /tmp/meson-vdec-live.ko | grep -q 5663e8675c54129e5f90781bfb871f67 || { echo "H13: p4off md5 mismatch"; exit 1; }
pgrep -x gst-launch-1.0 >/dev/null && { echo "H13: gst already running — refuse"; exit 1; }
rmmod meson_vdec 2>/dev/null
insmod /tmp/meson-vdec-live.ko hevc_vendor_mc=1 hevc_pswd_ms=100 || { echo "H13: insmod p4off failed"; exit 1; }
echo "file vdec_helpers.c +p" > /sys/kernel/debug/dynamic_debug/control 2>/dev/null
dmesg -C
# roll in background; poller INSIDE the live-session window only
RSTART=$(date +%s)
timeout -s KILL 50 gst-launch-1.0 -q filesrc location=/root/hevc_1080p30.h265 ! h265parse ! v4l2h265dec ! fakesink sync=false >/tmp/h13.gst.log 2>&1 &
GPID=$!
sleep 3
# SESSION-POWER GATE (entry-80 hang class): the assist block is read-safe ONLY
# while a live decode session holds it powered. Wait up to 10 s for proof of
# vdec activity in dmesg; no proof => kill roll, SKIP the poller entirely.
GATED=0
for i in $(seq 1 20); do
  if dmesg | grep -qE 'done, ts|vendor done'; then GATED=1; break; fi
  sleep 0.5
done
if [ "$GATED" != 1 ]; then
  echo "H13: RESULT rc=skip-no-session outputs=0 vdone=0 dpb=0 samples=0 step_samples=0 changes=0 histbuckets=0 (poller NOT insmodded — block may be unpowered)"
  kill $GPID 2>/dev/null; wait $GPID 2>/dev/null
  exit 0
fi
# DURATION MATH (entry-97 audit fix): the gate wait above can burn up to 10 s,
# so a FIXED duration_ms=40000 could push the last readl to T~53 s — PAST the
# 50 s gst KILL, i.e. reading a torn-down (clock-gated) block = entry-80 hang
# class. Compute the window to END at T=45 s (5 s teardown margin); if less
# than 5 s remain, skip the poller entirely.
NOW=$(date +%s); DUR=$(( (45 - (NOW - RSTART)) * 1000 ))
if [ "$DUR" -lt 5000 ]; then
  echo "H13: RESULT rc=skip-short-window outputs=0 vdone=0 dpb=0 samples=0 step_samples=0 changes=0 histbuckets=0 (gate ate the budget: remaining=${DUR}ms)"
  kill $GPID 2>/dev/null; wait $GPID 2>/dev/null
  exit 0
fi
# RESIDUAL (accepted): on a NATURAL early gst exit (full-150 roll EOS ~20 s)
# the poller can do <=1 extra readl (~2.4 ms interval) between streamoff and
# the rmmod below — ms-scale, on the UART-recoverable board-D-wifi only (allowlist).
insmod /tmp/h13poll.ko duration_ms=$DUR interval_us=2000 delay_ms=0 cband=1 parserwin=1 || { echo "H13: insmod poller failed (session may be dead already)"; exit 1; }
wait $GPID; RC=$?
rmmod h13poll 2>/dev/null
dmesg > /tmp/h13-evidence.log
echo "H13: RESULT rc=$RC outputs=$(grep -c 'done, ts' /tmp/h13-evidence.log) vdone=$(grep -ci 'vendor done' /tmp/h13-evidence.log) dpb=$(grep -c 'DPB: +poc' /tmp/h13-evidence.log) samples=$(grep -oP 'SUMMARY samples=\K[0-9]+' /tmp/h13-evidence.log) step_samples=$(grep -oP 'step_samples=\K[0-9]+' /tmp/h13-evidence.log) changes=$(grep -oP 'SUMMARY samples=[0-9]+ step_samples=[0-9]+ changes=\K[0-9]+' /tmp/h13-evidence.log) histbuckets=$(grep -oP 'HIST buckets=\K[0-9]+' /tmp/h13-evidence.log) csp_changes=$(grep -oP 'CBAND name=CSP off=\S+ changes=\K[0-9]+' /tmp/h13-evidence.log) cband_live=$(grep -oP 'CBAND-VERDICT.*live_regs=\K[0-9]+' /tmp/h13-evidence.log) cband_verdict=$(grep -oP 'CBAND-VERDICT.*=> \K(LIVE|STATIC)' /tmp/h13-evidence.log) manual_pending=$(grep -oP 'PW-VERDICT manual_pending=\K[0-9]+' /tmp/h13-evidence.log) fetch_1000=$(grep -oP 'PW-VERDICT.*fetch_1000=\K[0-9]+' /tmp/h13-evidence.log) shift_bit20=$(grep -oP 'PW-VERDICT.*shift_bit20=\K[0-9]+' /tmp/h13-evidence.log) pw_live=$(grep -oP 'PW-VERDICT.*live_regs=\K[0-9]+' /tmp/h13-evidence.log) pw_verdict=$(grep -oP 'PW-VERDICT.*=> \K(MANUAL-PENDING|MANUAL-CONSUMED)' /tmp/h13-evidence.log) pis_b0_tgl=$(grep -oP 'R31-VERDICT pis_bit0_tgl=\K[0-9]+' /tmp/h13-evidence.log) pis_b8_tgl=$(grep -oP 'R31-VERDICT.*pis_bit8_tgl=\K[0-9]+' /tmp/h13-evidence.log) er_nz=$(grep -oP 'R31-VERDICT.*er_nonzero=\K[0-9]+' /tmp/h13-evidence.log) r31_verdict=$(grep -oP 'R31-VERDICT.*=> \K(BIT8-MOVE|INVERT-MODEL|PIS-STATIC)' /tmp/h13-evidence.log) core_dis=$(grep -oP 'R32-VERDICT core_dis_samples=\K[0-9]+' /tmp/h13-evidence.log) shuttle=$(grep -oP 'R32-VERDICT.*shuttle_phase=\K[0-9]+' /tmp/h13-evidence.log) fbusy=$(grep -oP 'R32-VERDICT.*fetch_busy=\K[0-9]+' /tmp/h13-evidence.log) fready=$(grep -oP 'R32-VERDICT.*fetch_ready=\K[0-9]+' /tmp/h13-evidence.log) sc_last=$(grep -oP 'R32-VERDICT.*sc_last=0x\K[0-9a-f]+' /tmp/h13-evidence.log) r32_verdict=$(grep -oP 'R32-VERDICT.*=> \K.*' /tmp/h13-evidence.log | tr -d ',' | tr ' ' '+') pcst_fn31=$(grep -oP 'R33-VERDICT pcst_fn31=\K[0-9]+' /tmp/h13-evidence.log) pcst_wall=$(grep -oP 'R33-VERDICT.*pcst_wall=\K[0-9]+' /tmp/h13-evidence.log) cmdst_last=$(grep -oP 'R33-VERDICT.*cmdst_last=0x\K[0-9a-f]+' /tmp/h13-evidence.log) manual29=$(grep -oP 'R33-VERDICT.*manual_cmd29=\K[0-9]+' /tmp/h13-evidence.log) cab_ready=$(grep -oP 'R33-VERDICT.*cabac_ready=\K[0-9]+' /tmp/h13-evidence.log) lcu_lin=$(grep -oP 'R33-VERDICT.*lcu_lin=\K[0-9]+' /tmp/h13-evidence.log) r33_verdict=$(grep -oP 'R33-VERDICT.*=> \K.*' /tmp/h13-evidence.log | tr -d ',' | tr ' ' '+') mcst_eq=$(grep -oP 'R34-VERDICT mcst_eq=\K[0-9]+' /tmp/h13-evidence.log) mcst_ne=$(grep -oP 'R34-VERDICT.*mcst_ne=\K[0-9]+' /tmp/h13-evidence.log) db_starved=$(grep -oP 'R34-VERDICT.*db_starved=\K[0-9]+' /tmp/h13-evidence.log) db_ready=$(grep -oP 'R34-VERDICT.*db_ready=\K[0-9]+' /tmp/h13-evidence.log) left_last=$(grep -oP 'R34-VERDICT.*left_last=0x\K[0-9a-f]+' /tmp/h13-evidence.log) r34_verdict=$(grep -oP 'R34-VERDICT.*=> \K.*' /tmp/h13-evidence.log | tr -d ',' | tr ' ' '+')"
grep -E "h13: (START|SUMMARY|HIST|CBAND|PWAND|PW-VERDICT|R31-VERDICT|R32-VERDICT|R33-VERDICT|R34-VERDICT)" /tmp/h13-evidence.log
grep "h13: STEP" /tmp/h13-evidence.log | head -25
REMOTE
timeout 15 $SSH 'md5sum /tmp/h13-run.sh'
timeout 120 $SSH 'echo q | sudo -S bash /tmp/h13-run.sh 2>&1' | grep -v password
echo "H13: fetch evidence:"; timeout 20 scp -q -i ~/Code/gxl-venc/deploy_key "$SSH_BASE:/tmp/h13-evidence.log" ~/hevc-unattended/h11-evidence/h13-evidence-boot${BID}-$(date +%H%M%S).log && echo "H13: evidence saved"
