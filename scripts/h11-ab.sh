#!/bin/bash
# H11 A/B ladder (tick 76): skip the vendor-mode SCRATCH_F strobe wait+ack and the
# RPM FIFO drain (R7: mcu NEVER writes SCRATCH_F -> every event burns a 50000-iter
# dead spin ~150 ms + fetch_rpm up to 2x3000 FIFO timeouts).
# ROLLS-PER-BOOT discipline (h12 v2 model): rmmod/insmod per roll; sysfs flip of
# hevc_h11_skip (0644, read per event) when the module ref is held by a KILL-zombie.
# Arms: h11=1 (skip) vs h11=0 (current) alternating, config p4=0 p5=1 p8a=100 fixed.
# Stream: ORIGINAL hevc_1080p30.h265 (throughput hypothesis, not recovery).
# Verdict space (RE-ROADMAP H11): h11=1 outputs MEANINGFULLY > h11=0 band (~70 on
# .178) AND strb=0 on the skip arm => dead spin was a real cost, keep the skip +
# re-tune settle. Same outputs => H11 dead for perf (spin overlaps MCU work anyway).
# Self-check: 'hevc-strb' count must be 0 when skip=1, >0 when skip=0 — if not,
# the arm did not take effect (LOAD line prints the live param value).
# Usage: h11-ab.sh [rolls_per_arm] [board]   (default 2 rolls/arm, board 178)
#   board: 178 = qvy@192.168.1.178 p295 crash-lottery (deploy_key, sudo 'q')
#          104 = qvy@192.168.1.104 wall panel (sudo 'q', gate=hevc-wd) — ONLY the
#          validated config; h11=1 arm is an UNTESTED ko path: run on .104 only
#          after .178 proves it survives.
set -u
BOARD_ID=${2:-178}
DIR=/home/qvy/hevc-unattended
KO=$DIR/ko/h11-f473d04b-meson-vdec.ko
KEYOPT=""
SUDO="echo q | sudo -S -p ''"

case "$BOARD_ID" in
  104)
    BOARD=qvy@192.168.1.104
    WD_GATE="systemctl is-active --quiet hevc-wd"
    ;;
  178)
    BOARD=qvy@192.168.1.178
    KEYOPT="-i /home/qvy/Code/gxl-venc/deploy_key"
    WD_GATE="systemctl show -p RuntimeWatchdogUSec --value | grep -q min || systemctl is-active --quiet hevc-wd"
    ;;
  *) echo "h11-ab: only boards 104/178 sanctioned (.136 VDEC-fault)"; exit 1 ;;
esac
SSH="ssh -o ConnectTimeout=8 -o BatchMode=yes -o StrictHostKeyChecking=accept-new $KEYOPT"
SCP="scp -q -o ConnectTimeout=8 -o BatchMode=yes $KEYOPT"
LOG=$DIR/h11-ab${BOARD_ID}.log
STREAM=/home/qvy/Code/meson-vdec-hevc/testdata/hevc_1080p30.h265
STREAM_MD5=320bacb16d663e0f322eb6467f6996e0

[ -f "$KO" ] || { echo "ABORT: ko not pinned: $KO"; exit 1; }
[ -f "$KO.md5" ] || { echo "ABORT: missing md5 sidecar $KO.md5"; exit 1; }
KO_MD5=$(awk '{print $1}' "$KO.md5")
EXPECT_MD5=$(md5sum "$KO" | awk '{print $1}')
[ "$EXPECT_MD5" = "$KO_MD5" ] || { echo "ABORT: host ko md5 $EXPECT_MD5 != sidecar $KO_MD5"; exit 1; }
EXPECT_SMD5=$(md5sum "$STREAM" | awk '{print $1}')
[ "$EXPECT_SMD5" = "$STREAM_MD5" ] || { echo "ABORT: host stream md5 $EXPECT_SMD5 != $STREAM_MD5"; exit 1; }

# board-side per-roll runner. $1=h11 val, $2=ko md5, $3=stream md5, $4=wd gate cmd.
BOARD_RUN=$(mktemp /tmp/hevc-run-h11.XXXXXX.sh)
cat > "$BOARD_RUN" <<'EOF'
#!/bin/bash
H11=$1
KOMD5=$2
SMD5=$3
bash -c "$4" || { echo "LOAD: no watchdog holder — refuse"; exit 1; }
md5sum /tmp/meson-vdec-live.ko | grep -q "$KOMD5" || { echo "LOAD: ko md5 mismatch on board"; exit 1; }
md5sum /tmp/hevc_orig.h265 | grep -q "$SMD5" || { echo "LOAD: stream md5 mismatch"; exit 1; }
pgrep -x gst-launch-1.0 >/dev/null && { echo "LOAD: gst running — refuse"; exit 1; }
RELOAD=ko
if lsmod | grep -q '^meson_vdec '; then
  rmmod meson_vdec 2>/dev/null
fi
if ! lsmod | grep -q '^meson_vdec '; then
  insmod /tmp/meson-vdec-live.ko hevc_vendor_mc=1 hevc_pswd_ms=100 hevc_p4_starve=0 hevc_p5_nib6=1 hevc_p8a_swait_ms=100 hevc_h11_skip=$H11 || { echo "LOAD: insmod failed rc=$?"; dmesg | tail -5; exit 1; }
else
  # module ref held (zombie teardown) — flip the arm via sysfs instead
  echo $H11 > /sys/module/meson_vdec/parameters/hevc_h11_skip 2>/dev/null || { echo "LOAD: rmmod busy AND sysfs toggle failed"; exit 1; }
  RELOAD=sysfs
fi
echo 0 > /sys/module/meson_vdec/parameters/hevc_feed_cap 2>/dev/null
mountpoint -q /sys/kernel/debug || mount -t debugfs none /sys/kernel/debug 2>/dev/null
echo "file vdec_helpers.c +p" > /sys/kernel/debug/dynamic_debug/control 2>/dev/null
echo "LOAD: dyndbg $(grep -m1 'Buffer %u done' /sys/kernel/debug/dynamic_debug/control 2>/dev/null | grep -oE '=[[:alnum:]_]*p' || echo MISSING)"
echo "LOAD: OK reload=$RELOAD h11=$(cat /sys/module/meson_vdec/parameters/hevc_h11_skip) p4=$(cat /sys/module/meson_vdec/parameters/hevc_p4_starve) vendor=$(cat /sys/module/meson_vdec/parameters/hevc_vendor_mc)"
dmesg -C
timeout -s KILL 45 gst-launch-1.0 -q filesrc location=/tmp/hevc_orig.h265 ! h265parse ! v4l2h265dec ! fakesink sync=false > /tmp/h11-gst.log 2>&1
RC=$?
OUT=$(dmesg | grep -c 'done, ts'); OUT=${OUT:-0}
VD=$(dmesg | grep -c 'vendor done'); VD=${VD:-0}
DPB=$(dmesg | grep -c 'frame created'); DPB=${DPB:-0}
STRB=$(dmesg | grep -c 'hevc-strb'); STRB=${STRB:-0}
RPMF=$(dmesg | grep -c 'hevc-rpmF'); RPMF=${RPMF:-0}
echo "RESULT rc=$RC outputs=$OUT vdone=$VD dpb=$DPB strb=$STRB rpmF=$RPMF h11=$(cat /sys/module/meson_vdec/parameters/hevc_h11_skip)"
echo "=== dmesg excerpt:"
dmesg | grep -E 'hevc-pswd|hevc-strb|hevc-rpmF|PARKED-ACK|search timeout|NOREF|BUFEMPTY|error|failed' | tail -25
echo "=== gst stderr:"
tail -15 /tmp/h11-gst.log 2>/dev/null
EOF

log() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }
wait_board() { local t=0 lim=${1:-300}; while [ $t -lt $lim ]; do timeout 15 $SSH $BOARD true 2>/dev/null && return 0; sleep 10; t=$((t+10)); done; return 1; }
force_reboot() { timeout 15 $SSH $BOARD "$SUDO sh -c 'sync; reboot -f'" >/dev/null 2>&1; sleep 60; }

N_ARM=${1:-2}

# TICK 88 REORDER: H10 + P13 ladders run BEFORE the H11 rolls. Evidence from
# h11-ab178.log: same-boot A/B on healthy boot 2c712ed4 (22:36) — h11=0 baseline
# gave 70/150, h11=1 skip arm died outputs=2; the forced reboot that ladder then
# did (old script version) LOST the board -> hostile fake-RPM boot a688df68.
# The skip arm is the most board-hazardous roll in the queue, so bank the safe
# results (H10 sticky wf, P13 session-start) on a fresh boot first, H11 last.
if [ "$BOARD_ID" = "178" ]; then
  if [ -x /home/qvy/hevc-unattended/h10-ab.sh ]; then
    bash /home/qvy/hevc-unattended/h10-ab.sh 2 178 >> "$LOG" 2>&1
    log "=== pre-chained h10-ab rc=$? ==="
  fi
  if [ -x /home/qvy/hevc-unattended/p13-ab.sh ]; then
    bash /home/qvy/hevc-unattended/p13-ab.sh 2 178 >> "$LOG" 2>&1
    log "=== pre-chained p13-ab rc=$? ==="
  fi
fi
AGED_STREAK=0
log "=== h11-ab (rolls-per-boot) start board=$BOARD_ID rolls_per_arm=$N_ARM ko=$KO md5=$KO_MD5 stream=orig ==="
ROLL=0
for i in $(seq 1 "$N_ARM"); do
  for H11 in 1 0; do
    ROLL=$((ROLL+1))
    if ! wait_board 300; then
      log "roll $ROLL: board unreachable 300s — BOARD LOST, stop (power cycle?)"
      echo "ABORT board-lost before roll $ROLL" >> "$LOG"; exit 2
    fi
    BID=$(timeout 15 $SSH $BOARD 'cut -c1-8 /proc/sys/kernel/random/boot_id' 2>/dev/null | tr -d '\r')
    $SCP "$KO" $BOARD:/tmp/meson-vdec-live.ko \
      && $SCP "$STREAM" $BOARD:/tmp/hevc_orig.h265 \
      && $SCP "$BOARD_RUN" $BOARD:/tmp/hevc-run-h11.sh
    timeout 20 $SSH $BOARD "$SUDO chmod 0755 /tmp/hevc-run-h11.sh" 2>/dev/null
    RUN=$(timeout 200 $SSH $BOARD "$SUDO bash /tmp/hevc-run-h11.sh $H11 $KO_MD5 $STREAM_MD5 '$WD_GATE'" 2>/dev/null | tr -d '\r')
    # persist FULL per-roll evidence to host (tick-78: dmesg excerpt + gst stderr
    # were lost on the aged-retry reboot — never trust a death without its log)
    EVID=$DIR/h11-evidence/h11-roll${ROLL}-h${H11}-boot${BID:-none}-$(date +%H%M%S).log
    mkdir -p "$DIR/h11-evidence"
    printf '%s\n' "$RUN" > "$EVID"
    if ! echo "$RUN" | grep -q '^RESULT'; then
      if echo "$RUN" | grep -q 'LOAD:'; then
        log "AB roll=$ROLL h11=$H11 boot=$BID status=LOAD-FAIL :: $(echo "$RUN" | grep LOAD | tr '\n' ' ')"
        break 2
      elif timeout 15 $SSH $BOARD true 2>/dev/null; then
        log "AB roll=$ROLL h11=$H11 boot=$BID status=NO-RESULT-BOARD-ALIVE (harness glitch)"
      else
        log "AB roll=$ROLL h11=$H11 boot=$BID status=HUNG — CONCLUSIVE, waiting for watchdog recovery"
        wait_board 240 || { log "roll $ROLL: board LOST after hang — abort"; exit 2; }
      fi
    else
      RES=$(echo "$RUN" | grep '^RESULT')
      RL=$(echo "$RUN" | grep -o 'reload=[a-z]*' | head -1); RL=${RL:-reload=?}
      OUT=$(echo "$RES" | grep -o 'outputs=[0-9]*' | cut -d= -f2); OUT=${OUT:-0}
      RC=$(echo "$RES" | grep -o 'rc=[0-9]*' | cut -d= -f2); RC=${RC:-?}
      STRB=$(echo "$RES" | grep -o 'strb=[0-9]*' | cut -d= -f2); STRB=${STRB:-?}
      log "AB roll=$ROLL h11=$H11 boot=$BID status=SURVIVED $RL $RES"
      # arm-effect self-check
      if [ "$H11" = "1" ] && [ "$STRB" != "0" ]; then log "  SELF-CHECK FAIL: skip arm shows strb=$STRB (param not in effect?)"; fi
      if [ "$H11" = "0" ] && [ "$STRB" = "0" ]; then log "  SELF-CHECK FAIL: baseline arm shows strb=0 (dyndbg off?)"; fi
      if [ "$OUT" -ge 150 ]; then log "SUCCESS 150/150 on h11=$H11 — stopping"; exit 0; fi
      if [ "$RC" = "1" ] && [ "$OUT" -le 2 ]; then
        if [ "$AGED_STREAK" -lt 1 ]; then
          AGED_STREAK=1
          log "roll $ROLL: rc=1 outputs=$OUT — settle 30 s + SAME-BOOT retry (NO reboot: tick-78 rule — warm reboots keep losing .178; kill-poison clears in ~10 s)"
          sleep 30
          ROLL=$((ROLL-1))
          continue
        fi
        log "roll $ROLL: rc=1 outputs=$OUT AGAIN after same-boot retry — REAL DEATH (arm-effect or boot lottery; see $EVID) — continuing sequence"
      fi
      AGED_STREAK=0
    fi
    sleep 15   # kill-poison settle between rolls (tick-71: KILLed run poisons next ~10 s)
  done
done
rm -f "$BOARD_RUN"
log "=== h11-ab done: $ROLL rolls (no per-roll reboots unless AGED/HUNG) ==="
# TICK 88: h10-ab/p13-ab chain MOVED to the top (pre-chain) — H11 skip arm now
# runs LAST on a fresh boot (see reorder rationale at the pre-chain block).
