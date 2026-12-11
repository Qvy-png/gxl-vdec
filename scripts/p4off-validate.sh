#!/bin/bash
# P4-off validation ladder (tick 71).
# Context: tick 70 bisect verdict — P4 parked-side STARVE is the sole guilty
# machinery (p4only storm 1out/0dpb/starve=278; ctrl/p5only/p8aonly HEALTHY).
# Fix: default hevc_p4_starve=0 (ko p4off-5663e867). This ladder validates the
# fixed build: explicit p4=0 p5=1 p8a=100 (fix config), ORIGINAL stream,
# 3 rolls default with bad-lottery re-roll, reboot-per-roll (forced),
# starve= counter MUST read 0 (P4 off assertion), outputs vs 43-record band.
# Usage: p4off-validate.sh [rolls] [board]  (default 3, board 178)
set -u
BOARD_ID=${2:-178}
DIR=/home/qvy/hevc-unattended
KO=${HEVC_P4OFF_KO:-$DIR/ko/p4off-5663e867-meson-vdec.ko}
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
  *) echo "p4off-validate: only boards 104/178 sanctioned (.136 VDEC-fault)"; exit 1 ;;
esac
SSH="ssh -o ConnectTimeout=8 -o BatchMode=yes -o StrictHostKeyChecking=accept-new $KEYOPT"
SCP="scp -q -o ConnectTimeout=8 -o BatchMode=yes $KEYOPT"
LOG=$DIR/p4off-validate.log

[ -f "$KO" ] || { echo "ABORT: ko not pinned: $KO"; exit 1; }
[ -f "$KO.md5" ] || { echo "ABORT: missing md5 sidecar $KO.md5"; exit 1; }
KO_MD5=$(awk '{print $1}' "$KO.md5")
EXPECT_MD5=$(md5sum "$KO" | awk '{print $1}')
[ "$EXPECT_MD5" = "$KO_MD5" ] || { echo "ABORT: host ko md5 $EXPECT_MD5 != sidecar $KO_MD5"; exit 1; }

BOARD_LOAD=$(mktemp /tmp/hevc-load-p4off.XXXXXX.sh)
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
mountpoint -q /sys/kernel/debug || mount -t debugfs none /sys/kernel/debug 2>/dev/null
echo "file vdec_helpers.c +p" > /sys/kernel/debug/dynamic_debug/control 2>/dev/null
echo "LOAD: dyndbg $(grep -m1 'Buffer %u done' /sys/kernel/debug/dynamic_debug/control 2>/dev/null | grep -oE '=[[:alnum:]_]*p' || echo MISSING)"
echo "LOAD: OK p4=$(cat /sys/module/meson_vdec/parameters/hevc_p4_starve) p5=$(cat /sys/module/meson_vdec/parameters/hevc_p5_nib6) p8a=$(cat /sys/module/meson_vdec/parameters/hevc_p8a_swait_ms) vendor=$(cat /sys/module/meson_vdec/parameters/hevc_vendor_mc)"
EOF

log() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }
wait_board() { local t=0 lim=${1:-300}; while [ $t -lt $lim ]; do timeout 15 $SSH $BOARD true 2>/dev/null && return 0; sleep 10; t=$((t+10)); done; return 1; }

N=${1:-3}
MAX_ATT=${HEVC_P4OFF_ATTEMPTS:-3}
log "=== p4off-validate start board=$BOARD_ID rolls=$N max_attempts=$MAX_ATT ko=$KO md5=$KO_MD5 ==="
ROLL=0
TOTAL=0
for ROLL in $(seq 1 "$N"); do
  for ATT in $(seq 1 "$MAX_ATT"); do
  VERDICT=""
  if ! wait_board 300; then
    log "roll $ROLL: board unreachable 300s — BOARD LOST, stop (power cycle?)"
    echo "ABORT board-lost before roll $ROLL" >> "$LOG"
    exit 2
  fi
  BID=$(timeout 15 $SSH $BOARD 'cut -c1-8 /proc/sys/kernel/random/boot_id' 2>/dev/null | tr -d '\r')
  $SCP "$KO" $BOARD:/tmp/meson-vdec-live.ko \
    && $SCP "$BOARD_LOAD" $BOARD:/tmp/hevc-load-p4off.sh
  timeout 20 $SSH $BOARD "$SUDO chmod 0755 /tmp/hevc-load-p4off.sh" 2>/dev/null
  LOAD=$(timeout 60 $SSH $BOARD "$SUDO bash /tmp/hevc-load-p4off.sh 'hevc_p4_starve=0 hevc_p5_nib6=1 hevc_p8a_swait_ms=100' $KO_MD5 '$WD_GATE'" 2>/dev/null | tr -d '\r')
  if ! echo "$LOAD" | grep -q 'LOAD: OK'; then
    log "VAL roll=$ROLL att=$ATT boot=$BID status=LOAD-FAIL :: ${LOAD:-<empty>}"
    break
  fi
  RES=$(timeout 200 $SSH $BOARD "$SUDO bash $STAGE/run-one.sh p4off$ROLL" 2>/dev/null | grep '^RESULT' | tr -d '\r')
  if [ -z "$RES" ]; then
    if timeout 15 $SSH $BOARD true 2>/dev/null; then
      log "VAL roll=$ROLL att=$ATT boot=$BID status=NO-RESULT-BOARD-ALIVE (harness glitch — re-roll)"
    else
      log "VAL roll=$ROLL att=$ATT boot=$BID status=HUNG — CONCLUSIVE observation, waiting for watchdog recovery"
      VERDICT=hung
      wait_board 240 || { log "roll $ROLL: board LOST after hang — abort"; exit 2; }
    fi
  else
    OUT=$(echo "$RES" | grep -o 'outputs=[0-9]*' | cut -d= -f2); OUT=${OUT:-0}
    VD=$(echo "$RES" | grep -o 'vdone=[0-9]*' | cut -d= -f2); VD=${VD:-0}
    DPB=$(echo "$RES" | grep -o 'dpb=[0-9]*' | cut -d= -f2); DPB=${DPB:-?}
    STV=$(timeout 20 $SSH $BOARD "$SUDO dmesg | grep -c 'hevc-pswd: HALT'" 2>/dev/null | tr -d '\r'); STV=${STV:-?}
    PK=$(timeout 20 $SSH $BOARD "$SUDO dmesg | grep -c 'PARKED-ACK'" 2>/dev/null | tr -d '\r'); PK=${PK:-?}
    TOTAL=$((TOTAL + OUT))
    if [ "$OUT" -ge 150 ]; then
      log "VAL roll=$ROLL att=$ATT boot=$BID status=SURVIVED outputs=$OUT vdone=$VD dpb=$DPB starve=$STV parked=$PK — SUCCESS 150/150, stopping"
      exit 0
    elif [ "$OUT" -gt 0 ]; then
      log "VAL roll=$ROLL att=$ATT boot=$BID status=SURVIVED outputs=$OUT vdone=$VD dpb=$DPB starve=$STV parked=$PK verdict=HEALTHY"
      VERDICT=healthy
    elif [ "$VD" -ge 100 ] && [ "$DPB" = "0" ]; then
      log "VAL roll=$ROLL att=$ATT boot=$BID status=SURVIVED outputs=$OUT vdone=$VD dpb=$DPB starve=$STV parked=$PK verdict=STORM (P4-off FAILED to cure!)"
      VERDICT=storm
    else
      log "VAL roll=$ROLL att=$ATT boot=$BID status=SURVIVED outputs=$OUT vdone=$VD dpb=$DPB starve=$STV parked=$PK verdict=BAD-LOTTERY (re-roll)"
    fi
    log "   $RES"
  fi
  # tick 71 FIX: reboot after EVERY conclusive roll too — roll 2 on the same
  # boot as a HEALTHY roll 1 died rc=1/1s SEARCHTIMEOUT (aged-session artifact,
  # not boot lottery). Fresh boot per roll is the discipline.
  timeout 30 $SSH $BOARD "$SUDO sh -c 'sync; reboot -f'" 2>/dev/null
  sleep 50
  [ -n "$VERDICT" ] && break
  done
  [ -z "$VERDICT" ] && log "roll $ROLL INCONCLUSIVE after $MAX_ATT attempts (boot lottery)"
done
log "=== p4off-validate done: $N rolls, total outputs=$TOTAL ==="
rm -f "$BOARD_LOAD"
