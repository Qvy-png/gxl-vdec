#!/bin/bash
# P10 A/B ladder: vendor-style one-shot parser+MCU reset at parked pswd exhaustion,
# tested on the IDR-30 stream (recovery resumes at the next IDR, so the fixture is
# mandatory). Same-ko (p4off-5663e867 = P4-fixed known-best, has hevc_p4_starve +
# hevc_p10_recover) hevc_p10_recover=1 vs 0, alternating arms, reboot-per-roll
# (kill-teardown poisoning discipline).
# TICK 128 FIX: previous ko e937c52b PREDATED the tick-70/71 P4 bisect verdict — it
# carries the P4 starve machinery with NO off-switch (no hevc_p4_starve param), i.e.
# every roll would have run storm-configured — exactly the contamination H12 warns
# about. H12 requires the P4-fixed ko; p4off-5663e867 is it (default p4_starve=0,
# pinned + md5-verified tick 123). p11/p12 left at build default 0 per H12 note.
# Self-contained: stages its own stream + runner (no dependency on board run-one.sh).
# Usage: p10-ab.sh [rolls_per_arm] [board]   (default 2 rolls/arm, board 178)
#   board: 178 = qvy@192.168.1.178 aml-4 crash-lottery (deploy_key, sudo 'q',
#                gate=PID1 watchdog min OR hevc-wd) — H12 doctrine board
#          104 = qvy@192.168.1.104 (sudo 'q', gate=hevc-wd) — ONLY after .178
#                proves the arm survives (untested ko paths never touch soak lab)
#          136 = root@192.168.1.136 (key auth, gate=hevc-wd OR PID1 watchdog0;
#                GE2D lease guard: refuses before 2026-12-10 08:30 unless FORCE=1)
# Output: one AB line per roll:
#   AB roll=N p10=X boot=<bid> status=SURVIVED|LOAD-FAIL|HUNG outputs=Y recover=R
# plus the raw RESULT line. Stops early on outputs>=150 or board-lost.
set -u
BOARD_ID=${2:-178}
SSH="ssh -o ConnectTimeout=8 -o BatchMode=yes -o StrictHostKeyChecking=accept-new"
DIR=/home/qvy/hevc-unattended
KO=$DIR/ko/p4off-5663e867-meson-vdec.ko
KO_MD5=5663e8675c54129e5f90781bfb871f67
KEYOPT=""
SCP="scp -q -o ConnectTimeout=8 -o BatchMode=yes"
STREAM=/home/qvy/Code/meson-vdec-hevc/testdata/hevc_1080p30_idr30.h265
STREAM_MD5=de4be8f209717738984f0171f9e601a4

case "$BOARD_ID" in
  104)
    BOARD=qvy@192.168.1.104
    SUDO="echo q | sudo -S -p ''"
    WD_GATE="systemctl is-active --quiet hevc-wd"
    ;;
  178)
    BOARD=qvy@192.168.1.178
    KEYOPT="-i /home/qvy/Code/gxl-venc/deploy_key"
    SSH="$SSH $KEYOPT"; SCP="$SCP $KEYOPT"
    SUDO="echo q | sudo -S -p ''"
    WD_GATE="systemctl show -p RuntimeWatchdogUSec --value | grep -q min || systemctl is-active --quiet hevc-wd"
    ;;
  136)
    if [ -z "${FORCE:-}" ] && [ "$(date +%s)" -lt "$(date -d '2026-12-10 08:30' +%s)" ]; then
      echo "ABORT: .136 is leased to GE2D until 2026-12-10 08:30 CET (FORCE=1 to override)"; exit 3
    fi
    BOARD=root@192.168.1.136
    SUDO=""
    WD_GATE="systemctl is-active --quiet hevc-wd || readlink /proc/1/fd/* 2>/dev/null | grep -q watchdog0"
    ;;
  *) echo "unknown board '$BOARD_ID' (use 104|136|178)"; exit 1 ;;
esac
LOG=$DIR/p10-ab${BOARD_ID}.log

# board-side per-roll loader+runner: insmod staged ko, run gst on the idr30 stream,
# emit RESULT. $1 = p10 value, $2 = ko md5, $3 = stream md5, $4 = watchdog gate cmd.
BOARD_RUN=$(mktemp /tmp/hevc-run-p10.XXXXXX.sh)
cat > "$BOARD_RUN" <<'EOF'
#!/bin/bash
P10=$1
KOMD5=$2
SMD5=$3
bash -c "$4" || { echo "LOAD: no watchdog holder — refuse"; exit 1; }
md5sum /tmp/meson-vdec-live.ko | grep -q "$KOMD5" || { echo "LOAD: ko md5 mismatch on board"; exit 1; }
md5sum /tmp/hevc_idr30.h265 | grep -q "$SMD5" || { echo "LOAD: stream md5 mismatch"; exit 1; }
pgrep -x gst-launch-1.0 >/dev/null && { echo "LOAD: gst running — refuse"; exit 1; }
rmmod meson_vdec 2>/dev/null
insmod /tmp/meson-vdec-live.ko hevc_vendor_mc=1 hevc_pswd_ms=100 hevc_p4_starve=0 hevc_p10_recover=$P10 || { echo "LOAD: insmod failed rc=$?"; dmesg | tail -5; exit 1; }
echo 0 > /sys/module/meson_vdec/parameters/hevc_feed_cap 2>/dev/null
echo "LOAD: OK p10=$(cat /sys/module/meson_vdec/parameters/hevc_p10_recover) p4=$(cat /sys/module/meson_vdec/parameters/hevc_p4_starve) vendor=$(cat /sys/module/meson_vdec/parameters/hevc_vendor_mc)"
dmesg -C
timeout -s KILL 45 gst-launch-1.0 -q filesrc location=/tmp/hevc_idr30.h265 ! h265parse ! v4l2h265dec ! fakesink sync=false > /tmp/p10-gst.log 2>&1
RC=$?
OUT=$(grep -c 'Buffer .* done, ts' /tmp/p10-gst.log); OUT=${OUT:-0}
REC=$(dmesg | grep -c 'hevc-p10: RECOVER')
echo "RESULT p10=$P10 outputs=$OUT recover=$REC rc=$RC boot=$(cut -c1-8 /proc/sys/kernel/random/boot_id)"
EOF

log() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }
wait_board() { local t=0 lim=${1:-300}; while [ $t -lt $lim ]; do timeout 15 $SSH $BOARD true 2>/dev/null && return 0; sleep 10; t=$((t+10)); done; return 1; }

EXPECT_MD5=$(md5sum "$KO" | awk '{print $1}')
[ "$EXPECT_MD5" = "$KO_MD5" ] || { log "ABORT: host ko md5 $EXPECT_MD5 != $KO_MD5"; exit 1; }
EXPECT_SMD5=$(md5sum "$STREAM" | awk '{print $1}')
[ "$EXPECT_SMD5" = "$STREAM_MD5" ] || { log "ABORT: host stream md5 $EXPECT_SMD5 != $STREAM_MD5"; exit 1; }

N_ARM=${1:-2}
log "=== p10-ab start board=$BOARD_ID rolls_per_arm=$N_ARM ko=$KO stream=$STREAM ==="
TOTAL=$((N_ARM * 2))
ROLL=1
while [ $ROLL -le $TOTAL ]; do
  # alternate arms: odd rolls p10=1, even p10=0 (boot-lottery spread hits both arms)
  if [ $((ROLL % 2)) -eq 1 ]; then P10=1; else P10=0; fi
  if ! wait_board 300; then
    log "roll $ROLL (p10=$P10): board unreachable 300s — BOARD LOST, stop (power cycle?)"
    echo "ABORT board-lost before roll $ROLL" >> "$LOG"
    exit 2
  fi
  BID=$(timeout 15 $SSH $BOARD 'cut -c1-8 /proc/sys/kernel/random/boot_id' 2>/dev/null | tr -d '\r')
  # stage ko + stream + runner to /tmp (tmpfs — must redo every boot)
  $SCP "$KO" $BOARD:/tmp/meson-vdec-live.ko \
    && $SCP "$STREAM" $BOARD:/tmp/hevc_idr30.h265 \
    && $SCP "$BOARD_RUN" $BOARD:/tmp/hevc-run-p10.sh
  timeout 20 $SSH $BOARD "$SUDO chmod 0755 /tmp/hevc-run-p10.sh" 2>/dev/null
  RUN=$(timeout 200 $SSH $BOARD "$SUDO bash /tmp/hevc-run-p10.sh $P10 $KO_MD5 $STREAM_MD5 '$WD_GATE'" 2>/dev/null | tr -d '\r')
  if ! echo "$RUN" | grep -q 'LOAD: OK'; then
    log "AB roll=$ROLL p10=$P10 boot=$BID status=LOAD-FAIL :: ${RUN:-<empty>}"
  else
    RES=$(echo "$RUN" | grep '^RESULT')
    if [ -z "$RES" ]; then
      if timeout 15 $SSH $BOARD true 2>/dev/null; then
        log "AB roll=$ROLL p10=$P10 boot=$BID status=NO-RESULT-BOARD-ALIVE (check /tmp/p10-gst.log on board)"
      else
        log "AB roll=$ROLL p10=$P10 boot=$BID status=HUNG — waiting for watchdog recovery"
        wait_board 240 || { log "roll $ROLL: board LOST after hang — abort"; exit 2; }
      fi
    else
      OUT=$(echo "$RES" | grep -o 'outputs=[0-9]*' | cut -d= -f2); OUT=${OUT:-0}
      REC=$(echo "$RES" | grep -o 'recover=[0-9]*' | cut -d= -f2); REC=${REC:-?}
      log "AB roll=$ROLL p10=$P10 boot=$BID status=SURVIVED outputs=$OUT recover=$REC"
      log "   $RES"
      if [ "$OUT" -ge 150 ]; then log "SUCCESS: 150/150 on roll $ROLL (p10=$P10) — stopping"; exit 0; fi
    fi
  fi
  # reboot for next roll (reload-per-roll discipline)
  timeout 30 $SSH $BOARD "$SUDO sh -c 'sync; reboot -f'" 2>/dev/null
  sleep 50
  ROLL=$((ROLL + 1))
done
log "=== p10-ab done: $TOTAL rolls ==="
rm -f "$BOARD_RUN"
# per-arm mean outputs + total recovers
grep 'status=SURVIVED' "$LOG" | awk '{for(i=1;i<=NF;i++){if($i~/^p10=/)a=$i;if($i~/^outputs=/)split($i,o,"=");if($i~/^recover=/)split($i,r,"=")};s[a]+=o[2];c[a]++;rc[a]+=r[2]} END{for(k in s) printf "%s mean=%.1f n=%d recovers=%d\n", k, s[k]/c[k], c[k], rc[k]}' | tee -a "$LOG"
