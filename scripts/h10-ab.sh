#!/bin/bash
# H10 A/B ladder (entry 81): WAIT_FLAG bit1 SENTRYY on vendor-mode parse-next rungs.
# R4/R6: vendor steady state wf=0x3 from first accepted slice to EOS; bit1 is
# cleared ONLY on skip paths. Our port clears it at parse_next_kick + the ff-ladder
# 4-kick rung, so the mcu samples wf=1 where vendor samples 3.
# ROLLS-PER-BOOT discipline (h11 model): rmmod/insmod per roll; sysfs flip of
# hevc_h10_sticky (0644, read per site) when the module ref is held by a KILL-zombie.
# Arms: h10=1 (sticky) vs h10=0 (current) alternating, config p4=0 p5=1 p8a=100
# h11=0 FIXED (one variable per roll — H11 verdict is its own ladder).
# Stream: ORIGINAL hevc_1080p30.h265.
# Verdict space (RE-ROADMAP H10): sticky arm changes the stall class —
#   park-time wf (last 'hevc-pswd: SILENT ... wf=') == 00000003 on h10=1 vs
#   00000001 on h10=0 (arm-effect self-check; wf=1 on the sticky arm means the
#   generic done tail or another rung still leaks bit1 -> report, extend gate),
#   AND outputs > baseline band (~70 on board-D-wifi) or a clean stall with
#   vdone==real-decode-count; hollow intr=504 nibble-4 dones drop.
# Usage: h10-ab.sh [rolls_per_arm] [board]   (default 2 rolls/arm, board 178)
#   board: 178 = root@board-D-wifi board-D crash-lottery (deploy_key, sudo 'q')
#          104 = root@board-A wall panel (sudo 'q', gate=hevc-wd) — ONLY
#          after board-D-wifi proves the arm survives (doctrine: untested ko paths never
#          touch the soak lab first).
set -u
BOARD_ID=${2:-178}
DIR=~/hevc-unattended
KO=$DIR/ko/h10-145a77f2-meson-vdec.ko
KEYOPT=""
SUDO="echo q | sudo -S -p ''"

case "$BOARD_ID" in
  104)
    BOARD=root@board-A
    WD_GATE="systemctl is-active --quiet hevc-wd"
    ;;
  178)
    BOARD=root@board-D-wifi
    KEYOPT="-i ~/Code/gxl-venc/deploy_key"
    WD_GATE="systemctl show -p RuntimeWatchdogUSec --value | grep -q min || systemctl is-active --quiet hevc-wd"
    ;;
  *) echo "h10-ab: only boards 104/178 sanctioned (board-B/board-C VDEC-fault)"; exit 1 ;;
esac
SSH="ssh -o ConnectTimeout=8 -o BatchMode=yes -o StrictHostKeyChecking=accept-new $KEYOPT"
SCP="scp -q -o ConnectTimeout=8 -o BatchMode=yes $KEYOPT"
LOG=$DIR/h10-ab${BOARD_ID}.log
STREAM=~/Code/meson-vdec-hevc/testdata/hevc_1080p30.h265
STREAM_MD5=320bacb16d663e0f322eb6467f6996e0

[ -f "$KO" ] || { echo "ABORT: ko not pinned: $KO"; exit 1; }
[ -f "$KO.md5" ] || { echo "ABORT: missing md5 sidecar $KO.md5"; exit 1; }
KO_MD5=$(awk '{print $1}' "$KO.md5")
EXPECT_MD5=$(md5sum "$KO" | awk '{print $1}')
[ "$EXPECT_MD5" = "$KO_MD5" ] || { echo "ABORT: host ko md5 $EXPECT_MD5 != sidecar $KO_MD5"; exit 1; }
EXPECT_SMD5=$(md5sum "$STREAM" | awk '{print $1}')
[ "$EXPECT_SMD5" = "$STREAM_MD5" ] || { echo "ABORT: host stream md5 $EXPECT_SMD5 != $STREAM_MD5"; exit 1; }

# board-side per-roll runner. $1=h10 val, $2=ko md5, $3=stream md5, $4=wd gate cmd.
BOARD_RUN=$(mktemp /tmp/hevc-run-h10.XXXXXX.sh)
cat > "$BOARD_RUN" <<'EOF'
#!/bin/bash
H10=$1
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
  insmod /tmp/meson-vdec-live.ko hevc_vendor_mc=1 hevc_pswd_ms=100 hevc_p4_starve=0 hevc_p5_nib6=1 hevc_p8a_swait_ms=100 hevc_h11_skip=0 hevc_h10_sticky=$H10 || { echo "LOAD: insmod failed rc=$?"; dmesg | tail -5; exit 1; }
else
  # module ref held (zombie teardown) — flip the arm via sysfs instead
  echo $H10 > /sys/module/meson_vdec/parameters/hevc_h10_sticky 2>/dev/null || { echo "LOAD: rmmod busy AND sysfs toggle failed"; exit 1; }
  RELOAD=sysfs
fi
echo 0 > /sys/module/meson_vdec/parameters/hevc_feed_cap 2>/dev/null
mountpoint -q /sys/kernel/debug || mount -t debugfs none /sys/kernel/debug 2>/dev/null
echo "file vdec_helpers.c +p" > /sys/kernel/debug/dynamic_debug/control 2>/dev/null
echo "LOAD: dyndbg $(grep -m1 'Buffer %u done' /sys/kernel/debug/dynamic_debug/control 2>/dev/null | grep -oE '=[[:alnum:]_]*p' || echo MISSING)"
echo "LOAD: OK reload=$RELOAD h10=$(cat /sys/module/meson_vdec/parameters/hevc_h10_sticky) h11=$(cat /sys/module/meson_vdec/parameters/hevc_h11_skip) p4=$(cat /sys/module/meson_vdec/parameters/hevc_p4_starve) vendor=$(cat /sys/module/meson_vdec/parameters/hevc_vendor_mc)"
dmesg -C
timeout -s KILL 45 gst-launch-1.0 -q filesrc location=/tmp/hevc_orig.h265 ! h265parse ! v4l2h265dec ! fakesink sync=false > /tmp/h10-gst.log 2>&1
RC=$?
OUT=$(dmesg | grep -c 'done, ts'); OUT=${OUT:-0}
VD=$(dmesg | grep -c 'vendor done'); VD=${VD:-0}
DPB=$(dmesg | grep -c 'frame created'); DPB=${DPB:-0}
WF=$(dmesg | grep 'hevc-pswd: SILENT' | grep -o 'wf=[0-9a-f]*' | tail -1); WF=${WF:-wf=none}
echo "RESULT rc=$RC outputs=$OUT vdone=$VD dpb=$DPB $WF h10=$(cat /sys/module/meson_vdec/parameters/hevc_h10_sticky)"
echo "=== dmesg excerpt:"
dmesg | grep -E 'hevc-pswd|PARKED-ACK|search timeout|NOREF|BUFEMPTY|error|failed' | tail -25
echo "=== gst stderr:"
tail -15 /tmp/h10-gst.log 2>/dev/null
EOF

log() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }
wait_board() { local t=0 lim=${1:-300}; while [ $t -lt $lim ]; do timeout 15 $SSH $BOARD true 2>/dev/null && return 0; sleep 10; t=$((t+10)); done; return 1; }

N_ARM=${1:-2}
AGED_STREAK=0
log "=== h10-ab (rolls-per-boot) start board=$BOARD_ID rolls_per_arm=$N_ARM ko=$KO md5=$KO_MD5 stream=orig ==="
ROLL=0
for i in $(seq 1 "$N_ARM"); do
  for H10 in 1 0; do
    ROLL=$((ROLL+1))
    if ! wait_board 300; then
      log "roll $ROLL: board unreachable 300s — BOARD LOST, stop (power cycle?)"
      echo "ABORT board-lost before roll $ROLL" >> "$LOG"; exit 2
    fi
    BID=$(timeout 15 $SSH $BOARD 'cut -c1-8 /proc/sys/kernel/random/boot_id' 2>/dev/null | tr -d '\r')
    $SCP "$KO" $BOARD:/tmp/meson-vdec-live.ko \
      && $SCP "$STREAM" $BOARD:/tmp/hevc_orig.h265 \
      && $SCP "$BOARD_RUN" $BOARD:/tmp/hevc-run-h10.sh
    timeout 20 $SSH $BOARD "$SUDO chmod 0755 /tmp/hevc-run-h10.sh" 2>/dev/null
    RUN=$(timeout 200 $SSH $BOARD "$SUDO bash /tmp/hevc-run-h10.sh $H10 $KO_MD5 $STREAM_MD5 '$WD_GATE'" 2>/dev/null | tr -d '\r')
    # persist FULL per-roll evidence to host (entry-78 rule: never trust a death without its log)
    EVID=$DIR/h10-evidence/h10-roll${ROLL}-h${H10}-boot${BID:-none}-$(date +%H%M%S).log
    mkdir -p "$DIR/h10-evidence"
    printf '%s\n' "$RUN" > "$EVID"
    if ! echo "$RUN" | grep -q '^RESULT'; then
      if echo "$RUN" | grep -q 'LOAD:'; then
        log "AB roll=$ROLL h10=$H10 boot=$BID status=LOAD-FAIL :: $(echo "$RUN" | grep LOAD | tr '\n' ' ')"
        break 2
      elif timeout 15 $SSH $BOARD true 2>/dev/null; then
        log "AB roll=$ROLL h10=$H10 boot=$BID status=NO-RESULT-BOARD-ALIVE (harness glitch)"
      else
        log "AB roll=$ROLL h10=$H10 boot=$BID status=HUNG — CONCLUSIVE, waiting for watchdog recovery"
        wait_board 240 || { log "roll $ROLL: board LOST after hang — abort"; exit 2; }
      fi
    else
      RES=$(echo "$RUN" | grep '^RESULT')
      RL=$(echo "$RUN" | grep -o 'reload=[a-z]*' | head -1); RL=${RL:-reload=?}
      OUT=$(echo "$RES" | grep -o 'outputs=[0-9]*' | cut -d= -f2); OUT=${OUT:-0}
      RC=$(echo "$RES" | grep -o 'rc=[0-9]*' | cut -d= -f2); RC=${RC:-?}
      WFX=$(echo "$RES" | grep -o 'wf=[0-9a-fnone]*' | head -1); WFX=${WFX:-wf=?}
      log "AB roll=$ROLL h10=$H10 boot=$BID status=SURVIVED $RL $RES"
      # arm-effect self-check: park wf must be 3 on sticky, 1 on baseline
      if [ "$H10" = "1" ] && [ "$WFX" = "wf=00000001" ]; then log "  SELF-CHECK FAIL: sticky arm parks at wf=1 — another rung still clears bit1 (generic done tail?)" ; fi
      if [ "$H10" = "0" ] && [ "$WFX" = "wf=00000003" ]; then log "  SELF-CHECK FAIL: baseline arm parks at wf=3 (param not in effect?)" ; fi
      if [ "$OUT" -ge 150 ]; then log "SUCCESS 150/150 on h10=$H10 — stopping"; exit 0; fi
      if [ "$RC" = "1" ] && [ "$OUT" -le 2 ]; then
        if [ "$AGED_STREAK" -lt 1 ]; then
          AGED_STREAK=1
          log "roll $ROLL: rc=1 outputs=$OUT — settle 30 s + SAME-BOOT retry (NO reboot: entry-78 rule — warm reboots keep losing board-D-wifi; kill-poison clears in ~10 s)"
          sleep 30
          ROLL=$((ROLL-1))
          continue
        fi
        log "roll $ROLL: rc=1 outputs=$OUT AGAIN after same-boot retry — REAL DEATH (arm-effect or boot lottery; see $EVID) — continuing sequence"
      fi
      AGED_STREAK=0
    fi
    sleep 15   # kill-poison settle between rolls (entry-71: KILLed run poisons next ~10 s)
  done
done
rm -f "$BOARD_RUN"
log "=== h10-ab done: $ROLL rolls (no per-roll reboots unless HUNG) ==="
