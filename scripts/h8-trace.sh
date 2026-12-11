#!/bin/bash
# H8 trace-only ladder (tick 67, from RE-loop R3-G-C hypothesis).
# Context: the mcu stages DEC_STATUS echoes 0xa/0xe (NAL_DECODE_DONE,
# fw seg 0xc92 proof) which our ISR/parked/vdone-poll paths coerce into
# the parse route. H8 = pure observation: param hevc_h8_hist=N dumps a
# per-site st histogram every N notes (sites: isr / park / vdone).
# Config = storm config (defaults p4=1 p5=1 p8a=100, h7=0) so the roll
# reproduces the vdone=195 wall WITH the histogram on.
# Verdict space:
#   0xa/0xe buckets PRESENT at vdone/park sites at the wall
#     => H8 confirmed: route those to vendor_done bookkeeping (next ko).
#   only 04/05 buckets => H8 dead for this class (echo never reaches us).
# Usage: h8-trace.sh [rolls] [board]  (default 2, board 178)
set -u
BOARD_ID=${2:-178}
DIR=/home/qvy/hevc-unattended
KO=${HEVC_H8_KO:-$DIR/ko/h8-f1c33d24-meson-vdec.ko}
KEYOPT=""

case "$BOARD_ID" in
  104)
    BOARD=qvy@192.168.1.104
    SUDO="echo q | sudo -S -p ''"
    WD_GATE="systemctl is-active --quiet hevc-wd"
    STAGE=/home/qvy/hevc-stage
    ;;
  178)
    BOARD=qvy@192.168.1.178
    KEYOPT="-i /home/qvy/Code/gxl-venc/deploy_key"
    SUDO="echo q | sudo -S -p ''"
    WD_GATE="systemctl show -p RuntimeWatchdogUSec --value | grep -q min || systemctl is-active --quiet hevc-wd"
    STAGE=/home/qvy/hevc-stage
    ;;
  *) echo "h8-trace: only boards 104/178 sanctioned (.136 VDEC-fault)"; exit 1 ;;
esac
SSH="ssh -o ConnectTimeout=8 -o BatchMode=yes -o StrictHostKeyChecking=accept-new $KEYOPT"
SCP="scp -q -o ConnectTimeout=8 -o BatchMode=yes $KEYOPT"
LOG=$DIR/h8-trace.log

[ -f "$KO" ] || { echo "ABORT: h8 ko not pinned: $KO"; exit 1; }
[ -f "$KO.md5" ] || { echo "ABORT: missing md5 sidecar $KO.md5"; exit 1; }
KO_MD5=$(awk '{print $1}' "$KO.md5")
EXPECT_MD5=$(md5sum "$KO" | awk '{print $1}')
[ "$EXPECT_MD5" = "$KO_MD5" ] || { echo "ABORT: host ko md5 $EXPECT_MD5 != sidecar $KO_MD5"; exit 1; }

BOARD_LOAD=$(mktemp /tmp/hevc-load-h8.XXXXXX.sh)
cat > "$BOARD_LOAD" <<'EOF'
#!/bin/bash
# $1 = arm params, $2 = ko md5, $3 = watchdog gate. Runs as root on the board after boot.
PARAMS="$1"
bash -c "$3" || { echo "LOAD: no watchdog holder — refuse"; exit 1; }
md5sum /tmp/meson-vdec-live.ko | grep -q "$2" || { echo "LOAD: ko md5 mismatch on board"; exit 1; }
pgrep -x gst-launch-1.0 >/dev/null && { echo "LOAD: gst running — refuse"; exit 1; }
rmmod meson_vdec 2>/dev/null
# shellcheck disable=SC2086
insmod /tmp/meson-vdec-live.ko hevc_vendor_mc=1 hevc_pswd_ms=100 $PARAMS || { echo "LOAD: insmod failed rc=$?"; dmesg | tail -5; exit 1; }
echo 0 > /sys/module/meson_vdec/parameters/hevc_feed_cap 2>/dev/null
# tick-69 FIX: outputs counter greps dev_dbg "Buffer done, ts" (vdec_helpers.c:324) —
# invisible unless dyndbg armed THIS boot (old controller did it via prep.sh; ladders bypass it).
mountpoint -q /sys/kernel/debug || mount -t debugfs none /sys/kernel/debug 2>/dev/null
echo "file vdec_helpers.c +p" > /sys/kernel/debug/dynamic_debug/control 2>/dev/null
echo "LOAD: dyndbg $(grep -m1 'Buffer %u done' /sys/kernel/debug/dynamic_debug/control 2>/dev/null | grep -oE '=[[:alnum:]_]*p' || echo MISSING)"
echo "LOAD: OK h8=$(cat /sys/module/meson_vdec/parameters/hevc_h8_hist) h7=$(cat /sys/module/meson_vdec/parameters/hevc_h7_nib4) vendor=$(cat /sys/module/meson_vdec/parameters/hevc_vendor_mc)"
EOF

log() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }
wait_board() { local t=0 lim=${1:-300}; while [ $t -lt $lim ]; do timeout 15 $SSH $BOARD true 2>/dev/null && return 0; sleep 10; t=$((t+10)); done; return 1; }

N=${1:-2}
log "=== h8-trace start board=$BOARD_ID rolls=$N ko=$KO md5=$KO_MD5 ==="
ROLL=1
for ROLL in $(seq 1 "$N"); do
  if ! wait_board 300; then
    log "roll $ROLL: board unreachable 300s — BOARD LOST, stop (power cycle?)"
    exit 2
  fi
  BID=$(timeout 15 $SSH $BOARD 'cut -c1-8 /proc/sys/kernel/random/boot_id' 2>/dev/null | tr -d '\r')
  $SCP "$KO" $BOARD:/tmp/meson-vdec-live.ko \
    && $SCP "$BOARD_LOAD" $BOARD:/tmp/hevc-load-h8.sh
  timeout 20 $SSH $BOARD "$SUDO chmod 0755 /tmp/hevc-load-h8.sh" 2>/dev/null
  LOAD=$(timeout 60 $SSH $BOARD "$SUDO bash /tmp/hevc-load-h8.sh 'hevc_h8_hist=64 hevc_h7_nib4=0' $KO_MD5 '$WD_GATE'" 2>/dev/null | tr -d '\r')
  if ! echo "$LOAD" | grep -q 'LOAD: OK'; then
    log "TRACE roll=$ROLL boot=$BID status=LOAD-FAIL :: ${LOAD:-<empty>}"
    exit 1
  fi
  RES=$(timeout 200 $SSH $BOARD "$SUDO bash $STAGE/run-one.sh h8t$ROLL" 2>/dev/null | grep '^RESULT' | tr -d '\r')
  if [ -z "$RES" ]; then
    if timeout 15 $SSH $BOARD true 2>/dev/null; then
      log "TRACE roll=$ROLL boot=$BID status=NO-RESULT-BOARD-ALIVE (harness glitch)"
    else
      log "TRACE roll=$ROLL boot=$BID status=HUNG — CONCLUSIVE observation, waiting for watchdog recovery"
      wait_board 240 || { log "roll $ROLL: board LOST after hang — abort"; exit 2; }
    fi
  else
    OUT=$(echo "$RES" | grep -o 'outputs=[0-9]*' | cut -d= -f2); OUT=${OUT:-0}
    VD=$(echo "$RES" | grep -o 'vdone=[0-9]*' | cut -d= -f2); VD=${VD:-0}
    DPB=$(echo "$RES" | grep -o 'dpb=[0-9]*' | cut -d= -f2); DPB=${DPB:-?}
    if [ "$OUT" -gt 0 ]; then VERDICT=HEALTHY; elif [ "$VD" -ge 100 ] && [ "$DPB" = "0" ]; then VERDICT=STORM; else VERDICT=BAD-LOTTERY; fi
    log "TRACE roll=$ROLL boot=$BID status=SURVIVED outputs=$OUT vdone=$VD dpb=$DPB verdict=$VERDICT"
    log "   $RES"
    # The histogram: last dumps are the most complete (cumulative counters)
    timeout 20 $SSH $BOARD "$SUDO dmesg | grep 'hevc-h8:' | tail -9" 2>/dev/null | tr -d '\r' | sed 's/^/   /' | tee -a "$LOG"
  fi
  timeout 30 $SSH $BOARD "$SUDO sh -c 'sync; reboot -f'" 2>/dev/null
  sleep 50
done
log "=== h8-trace done ==="
rm -f "$BOARD_LOAD"
