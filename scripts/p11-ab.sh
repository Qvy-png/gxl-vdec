#!/bin/bash
# P11 A/B ladder: one-shot PARSER_CMD_FETCH (0xc450) pulse at parked pswd exhaustion.
# Same-ko (108640b4, contains P9+P10+P11 params) hevc_p11_fetch arms 1 / 32768 / 0
# (0 = baseline park behavior; P9/P10 params left 0 to isolate P11), alternating
# arms, reboot-per-roll (kill-teardown poisoning discipline).
# ORIGINAL stream (not idr30): a pulse probe does not need recovery-at-IDR semantics.
# Usage: p11-ab.sh [rolls_per_arm] [board]   (default 1 roll/arm, board 104)
#   board: 104 = qvy@192.168.1.104 (sudo 'q', gate=hevc-wd)
#          136 = root@192.168.1.136 (key auth, gate=hevc-wd OR PID1 watchdog0;
#                GE2D lease guard: refuses before 2026-12-10 08:30 unless FORCE=1)
# Output: one AB line per roll:
#   AB roll=N p11=X boot=<bid> status=SURVIVED|LOAD-FAIL|HUNG outputs=Y pulses=P
# plus the raw RESULT line. Stops early on outputs>=150 or board-lost.
set -u
BOARD_ID=${2:-104}
SSH="ssh -o ConnectTimeout=8 -o BatchMode=yes -o StrictHostKeyChecking=accept-new"
DIR=/home/qvy/hevc-unattended
KO=$DIR/ko/108640b4-meson-vdec.ko
KO_MD5=108640b428c4ac4dc1b257f4d11f0fde
STREAM=/home/qvy/Code/meson-vdec-hevc/testdata/hevc_1080p30.h265
STREAM_MD5=320bacb16d663e0f322eb6467f6996e0

case "$BOARD_ID" in
  104)
    BOARD=qvy@192.168.1.104
    SUDO="echo q | sudo -S -p ''"
    WD_GATE="systemctl is-active --quiet hevc-wd"
    ;;
  136)
    if [ -z "${FORCE:-}" ] && [ "$(date +%s)" -lt "$(date -d '2026-12-10 08:30' +%s)" ]; then
      echo "ABORT: .136 is leased to GE2D until 2026-12-10 08:30 CET (FORCE=1 to override)"; exit 3
    fi
    BOARD=root@192.168.1.136
    SUDO=""
    WD_GATE="systemctl is-active --quiet hevc-wd || readlink /proc/1/fd/* 2>/dev/null | grep -q watchdog0"
    ;;
  *) echo "unknown board '$BOARD_ID' (use 104|136)"; exit 1 ;;
esac
LOG=$DIR/p11-ab${BOARD_ID/104/}.log

# board-side per-roll loader+runner: insmod staged ko, run gst on the original stream,
# emit RESULT. $1 = p11 OR-value, $2 = ko md5, $3 = stream md5, $4 = watchdog gate cmd.
BOARD_RUN=$(mktemp /tmp/hevc-run-p11.XXXXXX.sh)
cat > "$BOARD_RUN" <<'EOF'
#!/bin/bash
P11=$1
KOMD5=$2
SMD5=$3
bash -c "$4" || { echo "LOAD: no watchdog holder — refuse"; exit 1; }
md5sum /tmp/meson-vdec-live.ko | grep -q "$KOMD5" || { echo "LOAD: ko md5 mismatch on board"; exit 1; }
md5sum /tmp/hevc_p11.h265 | grep -q "$SMD5" || { echo "LOAD: stream md5 mismatch"; exit 1; }
pgrep -x gst-launch-1.0 >/dev/null && { echo "LOAD: gst running — refuse"; exit 1; }
rmmod meson_vdec 2>/dev/null
insmod /tmp/meson-vdec-live.ko hevc_vendor_mc=1 hevc_pswd_ms=100 hevc_p11_fetch=$P11 || { echo "LOAD: insmod failed rc=$?"; dmesg | tail -5; exit 1; }
echo 0 > /sys/module/meson_vdec/parameters/hevc_feed_cap 2>/dev/null
echo "LOAD: OK p11=$(cat /sys/module/meson_vdec/parameters/hevc_p11_fetch) vendor=$(cat /sys/module/meson_vdec/parameters/hevc_vendor_mc)"
dmesg -C
timeout -s KILL 45 gst-launch-1.0 -q filesrc location=/tmp/hevc_p11.h265 ! h265parse ! v4l2h265dec ! fakesink sync=false > /tmp/p11-gst.log 2>&1
RC=$?
OUT=$(grep -c 'Buffer .* done, ts' /tmp/p11-gst.log); OUT=${OUT:-0}
PUL=$(dmesg | grep -c 'hevc-p11: FETCH pulse')
echo "RESULT p11=$P11 outputs=$OUT pulses=$PUL rc=$RC boot=$(cut -c1-8 /proc/sys/kernel/random/boot_id)"
EOF

log() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }
wait_board() { local t=0 lim=${1:-300}; while [ $t -lt $lim ]; do timeout 15 $SSH $BOARD true 2>/dev/null && return 0; sleep 10; t=$((t+10)); done; return 1; }

EXPECT_MD5=$(md5sum "$KO" | awk '{print $1}')
[ "$EXPECT_MD5" = "$KO_MD5" ] || { log "ABORT: host ko md5 $EXPECT_MD5 != $KO_MD5"; exit 1; }
EXPECT_SMD5=$(md5sum "$STREAM" | awk '{print $1}')
[ "$EXPECT_SMD5" = "$STREAM_MD5" ] || { log "ABORT: host stream md5 $EXPECT_SMD5 != $STREAM_MD5"; exit 1; }

N_ARM=${1:-1}
ARMS=(1 32768 0)
log "=== p11-ab start board=$BOARD_ID rolls_per_arm=$N_ARM ko=$KO stream=$STREAM ==="
TOTAL=$((N_ARM * 3))
ROLL=1
while [ $ROLL -le $TOTAL ]; do
  # rotate arms: roll%3==1 -> fetch=1, ==2 -> fetch=32768, ==0 -> baseline 0
  P11=${ARMS[$(( (ROLL - 1) % 3 ))]}
  if ! wait_board 300; then
    log "roll $ROLL (p11=$P11): board unreachable 300s — BOARD LOST, stop (power cycle?)"
    echo "ABORT board-lost before roll $ROLL" >> "$LOG"
    exit 2
  fi
  BID=$(timeout 15 $SSH $BOARD 'cut -c1-8 /proc/sys/kernel/random/boot_id' 2>/dev/null | tr -d '\r')
  # stage ko + stream + runner to /tmp (tmpfs — must redo every boot)
  scp -q -o ConnectTimeout=8 -o BatchMode=yes "$KO" $BOARD:/tmp/meson-vdec-live.ko \
    && scp -q -o ConnectTimeout=8 -o BatchMode=yes "$STREAM" $BOARD:/tmp/hevc_p11.h265 \
    && scp -q -o ConnectTimeout=8 -o BatchMode=yes "$BOARD_RUN" $BOARD:/tmp/hevc-run-p11.sh
  timeout 20 $SSH $BOARD "$SUDO chmod 0755 /tmp/hevc-run-p11.sh" 2>/dev/null
  RUN=$(timeout 200 $SSH $BOARD "$SUDO bash /tmp/hevc-run-p11.sh $P11 $KO_MD5 $STREAM_MD5 '$WD_GATE'" 2>/dev/null | tr -d '\r')
  if ! echo "$RUN" | grep -q 'LOAD: OK'; then
    log "AB roll=$ROLL p11=$P11 boot=$BID status=LOAD-FAIL :: ${RUN:-<empty>}"
  else
    RES=$(echo "$RUN" | grep '^RESULT')
    if [ -z "$RES" ]; then
      if timeout 15 $SSH $BOARD true 2>/dev/null; then
        log "AB roll=$ROLL p11=$P11 boot=$BID status=NO-RESULT-BOARD-ALIVE (check /tmp/p11-gst.log on board)"
      else
        log "AB roll=$ROLL p11=$P11 boot=$BID status=HUNG — waiting for watchdog recovery"
        wait_board 240 || { log "roll $ROLL: board LOST after hang — abort"; exit 2; }
      fi
    else
      OUT=$(echo "$RES" | grep -o 'outputs=[0-9]*' | cut -d= -f2); OUT=${OUT:-0}
      PUL=$(echo "$RES" | grep -o 'pulses=[0-9]*' | cut -d= -f2); PUL=${PUL:-?}
      log "AB roll=$ROLL p11=$P11 boot=$BID status=SURVIVED outputs=$OUT pulses=$PUL"
      log "   $RES"
      if [ "$OUT" -ge 150 ]; then log "SUCCESS: 150/150 on roll $ROLL (p11=$P11) — stopping"; exit 0; fi
    fi
  fi
  # reboot for next roll (reload-per-roll discipline)
  timeout 30 $SSH $BOARD "$SUDO sh -c 'sync; reboot -f'" 2>/dev/null
  sleep 50
  ROLL=$((ROLL + 1))
done
log "=== p11-ab done: $TOTAL rolls ==="
rm -f "$BOARD_RUN"
# per-arm mean outputs + total pulses
grep 'status=SURVIVED' "$LOG" | awk '{for(i=1;i<=NF;i++){if($i~/^p11=/)a=$i;if($i~/^outputs=/)split($i,o,"=");if($i~/^pulses=/)split($i,p,"=")};s[a]+=o[2];c[a]++;pl[a]+=p[2]} END{for(k in s) printf "%s mean=%.1f n=%d pulses=%d\n", k, s[k]/c[k], c[k], pl[k]}' | tee -a "$LOG"
