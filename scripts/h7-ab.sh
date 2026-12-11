#!/bin/bash
# H7 A/B ladder (tick 66, from RE-loop R3-G-A hypothesis).
# Context: live-era ko storms outputs=0 vdone=195 dpb=0 on every boot.
# R3 log-mining: storm "vendor done" lines are intr=504 st=05 x292 (stale
# parse-ack consumed as decode-done); healthy runs show intr=500 1:1 with
# outputs. H7 fix: param hevc_h7_nib4=1 rejects nibble-4+st=05 at the
# vendor-done gate and re-commands the decode (MBOX0 + config_decode_size
# + DEC_STATUS=5 + kick, bounded 5, then old done-route).
# Arms (same ko 7bb9177f, defaults p4=1 p5=1 p8a=100 = storm config):
#   base  (hevc_h7_nib4=0) -> expect STORM (ladder reproduces the wall)
#   h7    (hevc_h7_nib4=1) -> storm killed => HEALTHY or clean stall
# Verdict: h7 arm STORM too => H7 mechanism dead for this class.
#          base STORM + h7 HEALTHY => H7 confirmed, fold into fix.
# Usage: h7-ab.sh [rolls_per_arm] [board]  (default 1, board 178)
set -u
BOARD_ID=${2:-178}
DIR=/home/qvy/hevc-unattended
KO=${HEVC_H7_KO:-$DIR/ko/h7-7bb9177f-meson-vdec.ko}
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
  *) echo "h7-ab: only boards 104/178 sanctioned (.136 VDEC-fault)"; exit 1 ;;
esac
SSH="ssh -o ConnectTimeout=8 -o BatchMode=yes -o StrictHostKeyChecking=accept-new $KEYOPT"
SCP="scp -q -o ConnectTimeout=8 -o BatchMode=yes $KEYOPT"
LOG=$DIR/h7-ab.log

[ -f "$KO" ] || { echo "ABORT: h7 ko not pinned: $KO"; exit 1; }
[ -f "$KO.md5" ] || { echo "ABORT: missing md5 sidecar $KO.md5"; exit 1; }
KO_MD5=$(awk '{print $1}' "$KO.md5")
EXPECT_MD5=$(md5sum "$KO" | awk '{print $1}')
[ "$EXPECT_MD5" = "$KO_MD5" ] || { echo "ABORT: host ko md5 $EXPECT_MD5 != sidecar $KO_MD5"; exit 1; }

BOARD_LOAD=$(mktemp /tmp/hevc-load-h7.XXXXXX.sh)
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
echo "LOAD: OK h7=$(cat /sys/module/meson_vdec/parameters/hevc_h7_nib4) p4=$(cat /sys/module/meson_vdec/parameters/hevc_p4_starve) p5=$(cat /sys/module/meson_vdec/parameters/hevc_p5_nib6) p8a=$(cat /sys/module/meson_vdec/parameters/hevc_p8a_swait_ms) vendor=$(cat /sys/module/meson_vdec/parameters/hevc_vendor_mc)"
EOF

log() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }
wait_board() { local t=0 lim=${1:-300}; while [ $t -lt $lim ]; do timeout 15 $SSH $BOARD true 2>/dev/null && return 0; sleep 10; t=$((t+10)); done; return 1; }

N_ARM=${1:-1}
MAX_ATT=${HEVC_H7_ATTEMPTS:-3}
ARMS=("base hevc_h7_nib4=0" "h7 hevc_h7_nib4=1")
log "=== h7-ab start board=$BOARD_ID rolls_per_arm=$N_ARM max_attempts=$MAX_ATT ko=$KO md5=$KO_MD5 ==="
ROLL=1
for REP in $(seq 1 "$N_ARM"); do
for A in "${ARMS[@]}"; do
  set -- $A; ARM=$1; shift; PARAMS="$*"
  for ATT in $(seq 1 "$MAX_ATT"); do
  VERDICT=""
  if ! wait_board 300; then
    log "roll $ROLL ($ARM): board unreachable 300s — BOARD LOST, stop (power cycle?)"
    echo "ABORT board-lost before roll $ROLL ($ARM)" >> "$LOG"
    exit 2
  fi
  BID=$(timeout 15 $SSH $BOARD 'cut -c1-8 /proc/sys/kernel/random/boot_id' 2>/dev/null | tr -d '\r')
  $SCP "$KO" $BOARD:/tmp/meson-vdec-live.ko \
    && $SCP "$BOARD_LOAD" $BOARD:/tmp/hevc-load-h7.sh
  timeout 20 $SSH $BOARD "$SUDO chmod 0755 /tmp/hevc-load-h7.sh" 2>/dev/null
  LOAD=$(timeout 60 $SSH $BOARD "$SUDO bash /tmp/hevc-load-h7.sh '$PARAMS' $KO_MD5 '$WD_GATE'" 2>/dev/null | tr -d '\r')
  if ! echo "$LOAD" | grep -q 'LOAD: OK'; then
    log "AB roll=$ROLL arm=$ARM att=$ATT boot=$BID status=LOAD-FAIL :: ${LOAD:-<empty>}"
    break
  fi
  RES=$(timeout 200 $SSH $BOARD "$SUDO bash $STAGE/run-one.sh h7ab$ROLL" 2>/dev/null | grep '^RESULT' | tr -d '\r')
  if [ -z "$RES" ]; then
    if timeout 15 $SSH $BOARD true 2>/dev/null; then
      log "AB roll=$ROLL arm=$ARM att=$ATT boot=$BID status=NO-RESULT-BOARD-ALIVE (harness glitch — re-roll)"
    else
      log "AB roll=$ROLL arm=$ARM att=$ATT boot=$BID status=HUNG — CONCLUSIVE observation, waiting for watchdog recovery"
      VERDICT=hung
      wait_board 240 || { log "roll $ROLL: board LOST after hang — abort"; exit 2; }
    fi
  else
    OUT=$(echo "$RES" | grep -o 'outputs=[0-9]*' | cut -d= -f2); OUT=${OUT:-0}
    VD=$(echo "$RES" | grep -o 'vdone=[0-9]*' | cut -d= -f2); VD=${VD:-0}
    DPB=$(echo "$RES" | grep -o 'dpb=[0-9]*' | cut -d= -f2); DPB=${DPB:-?}
    H7=$(timeout 20 $SSH $BOARD "$SUDO dmesg | grep -c 'hevc-h7:'" 2>/dev/null | tr -d '\r'); H7=${H7:-?}
    PK=$(timeout 20 $SSH $BOARD "$SUDO dmesg | grep -c 'PARKED-ACK'" 2>/dev/null | tr -d '\r'); PK=${PK:-?}
    if [ "$OUT" -ge 150 ]; then
      log "AB roll=$ROLL arm=$ARM att=$ATT boot=$BID status=SURVIVED outputs=$OUT — SUCCESS 150/150, stopping"
      exit 0
    elif [ "$OUT" -gt 0 ]; then
      log "AB roll=$ROLL arm=$ARM att=$ATT boot=$BID status=SURVIVED outputs=$OUT vdone=$VD dpb=$DPB h7=$H7 parked=$PK verdict=HEALTHY"
      VERDICT=healthy
    elif [ "$VD" -ge 100 ] && [ "$DPB" = "0" ]; then
      log "AB roll=$ROLL arm=$ARM att=$ATT boot=$BID status=SURVIVED outputs=$OUT vdone=$VD dpb=$DPB h7=$H7 parked=$PK verdict=STORM"
      VERDICT=storm
    else
      log "AB roll=$ROLL arm=$ARM att=$ATT boot=$BID status=SURVIVED outputs=$OUT vdone=$VD dpb=$DPB h7=$H7 parked=$PK verdict=BAD-LOTTERY (re-roll same arm)"
    fi
    log "   $RES"
  fi
  [ -n "$VERDICT" ] && break
  timeout 30 $SSH $BOARD "$SUDO sh -c 'sync; reboot -f'" 2>/dev/null
  sleep 50
  ROLL=$((ROLL + 1))
  done
  [ -z "$VERDICT" ] && log "arm=$ARM INCONCLUSIVE after $MAX_ATT attempts (boot lottery)"
done
done
log "=== h7-ab done: $((ROLL-1)) rolls ==="
rm -f "$BOARD_LOAD"
grep 'status=SURVIVED' "$LOG" | awk '{for(i=1;i<=NF;i++){if($i~/^arm=/)a=$i;if($i~/^outputs=/)split($i,o,"=")};s[a]+=o[2];c[a]++} END{for(k in s) printf "%s mean=%.1f n=%d\n", k, s[k]/c[k], c[k]}' | tee -a "$LOG"
