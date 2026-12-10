#!/bin/bash
# P9 A/B ladder: same-ko (5dd42fea) hevc_p9_rd=1 vs 0, alternating arms,
# reboot-per-roll (kill-teardown poisoning makes reload-per-roll mandatory;
# /tmp is wiped by each reboot so the ko is re-staged every roll).
# Usage: p9-ab.sh [rolls_per_arm] [board]   (default 3 rolls/arm, board 104)
#   board: 104 = qvy@192.168.1.104 (sudo 'q', gate=hevc-wd)
#          136 = root@192.168.1.136 (key auth, gate=hevc-wd OR PID1 watchdog0;
#                GE2D lease guard: refuses before 2026-12-10 08:30 unless FORCE=1)
# Prereq: board sshd reachable, watchdog holder active, stage kit on flash.
# Run under nohup/setsid.
# Output: one AB line per roll:
#   AB roll=N p9=X boot=<bid> status=SURVIVED|LOAD-FAIL|HUNG outputs=Y parked=P fresh=F
# plus the raw RESULT line. Stops early on outputs>=150 or board-lost.
set -u
BOARD_ID=${2:-104}
SSH="ssh -o ConnectTimeout=8 -o BatchMode=yes -o StrictHostKeyChecking=accept-new"
DIR=/home/qvy/hevc-unattended
KO=$DIR/ko/5dd42fea-meson-vdec.ko
KO_MD5=5dd42fea7c0e19d6380e13bc052cb94b

case "$BOARD_ID" in
  104)
    BOARD=qvy@192.168.1.104
    SUDO="echo q | sudo -S -p ''"
    WD_GATE="systemctl is-active --quiet hevc-wd"
    STAGE=/home/qvy/hevc-stage
    ;;
  136)
    if [ -z "${FORCE:-}" ] && [ "$(date +%s)" -lt "$(date -d '2026-12-10 08:30' +%s)" ]; then
      echo "ABORT: .136 is leased to GE2D until 2026-12-10 08:30 CET (FORCE=1 to override)"; exit 3
    fi
    BOARD=root@192.168.1.136
    SUDO=""
    # .136: systemd PID1 holds /dev/watchdog0 (RuntimeWatchdogSec=60); hevc-wd EBUSY-loops there
    WD_GATE="systemctl is-active --quiet hevc-wd || readlink /proc/1/fd/* 2>/dev/null | grep -q watchdog0"
    STAGE=""   # auto-detect below
    ;;
  *) echo "unknown board '$BOARD_ID' (use 104|136)"; exit 1 ;;
esac
LOG=$DIR/p9-ab${BOARD_ID/104/}.log

# .136: locate the stage kit (provisioned path may be /root or /home/qvy)
if [ -z "$STAGE" ]; then
  STAGE=$(timeout 15 $SSH $BOARD 'for d in /root/hevc-stage /home/qvy/hevc-stage; do [ -f "$d/run-one.sh" ] && { echo "$d"; break; }; done' 2>/dev/null | tr -d '\r')
  [ -n "$STAGE" ] || { echo "ABORT: no run-one.sh stage kit found on $BOARD"; exit 1; }
fi

# board-side per-roll loader: insmod staged ko with vendor params + p9 switch
BOARD_LOAD=$(mktemp /tmp/hevc-load-p9.XXXXXX.sh)
cat > "$BOARD_LOAD" <<'EOF'
#!/bin/bash
# $1 = p9 value, $2 = ko md5, $3 = watchdog gate command. Runs as root on the board right after a boot.
P9=$1
bash -c "$3" || { echo "LOAD: no watchdog holder — refuse"; exit 1; }
md5sum /tmp/meson-vdec-live.ko | grep -q "$2" || { echo "LOAD: ko md5 mismatch on board"; exit 1; }
pgrep -x gst-launch-1.0 >/dev/null && { echo "LOAD: gst running — refuse"; exit 1; }
rmmod meson_vdec 2>/dev/null
insmod /tmp/meson-vdec-live.ko hevc_vendor_mc=1 hevc_pswd_ms=100 || { echo "LOAD: insmod failed rc=$?"; dmesg | tail -5; exit 1; }
echo "$P9" > /sys/module/meson_vdec/parameters/hevc_p9_rd || { echo "LOAD: p9 param write failed"; exit 1; }
echo 0 > /sys/module/meson_vdec/parameters/hevc_feed_cap 2>/dev/null
echo "LOAD: OK p9=$(cat /sys/module/meson_vdec/parameters/hevc_p9_rd) vendor=$(cat /sys/module/meson_vdec/parameters/hevc_vendor_mc)"
EOF

log() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }
wait_board() { local t=0 lim=${1:-300}; while [ $t -lt $lim ]; do timeout 15 $SSH $BOARD true 2>/dev/null && return 0; sleep 10; t=$((t+10)); done; return 1; }

EXPECT_MD5=$(md5sum "$KO" | awk '{print $1}')
[ "$EXPECT_MD5" = "$KO_MD5" ] || { log "ABORT: host ko md5 $EXPECT_MD5 != $KO_MD5"; exit 1; }

N_ARM=${1:-3}
log "=== p9-ab start board=$BOARD_ID stage=$STAGE rolls_per_arm=$N_ARM ko=$KO ==="
TOTAL=$((N_ARM * 2))
ROLL=1
while [ $ROLL -le $TOTAL ]; do
  # alternate arms: odd rolls p9=1, even p9=0 (boot-lottery spread hits both arms)
  if [ $((ROLL % 2)) -eq 1 ]; then P9=1; else P9=0; fi
  if ! wait_board 300; then
    log "roll $ROLL (p9=$P9): board unreachable 300s — BOARD LOST, stop (power cycle?)"
    echo "ABORT board-lost before roll $ROLL" >> "$LOG"
    exit 2
  fi
  BID=$(timeout 15 $SSH $BOARD 'cut -c1-8 /proc/sys/kernel/random/boot_id' 2>/dev/null | tr -d '\r')
  # stage ko + loader to /tmp (tmpfs — must redo every boot)
  scp -q -o ConnectTimeout=8 -o BatchMode=yes "$KO" $BOARD:/tmp/meson-vdec-live.ko \
    && scp -q -o ConnectTimeout=8 -o BatchMode=yes "$BOARD_LOAD" $BOARD:/tmp/hevc-load-p9.sh
  timeout 20 $SSH $BOARD "$SUDO chmod 0755 /tmp/hevc-load-p9.sh" 2>/dev/null
  LOAD=$(timeout 60 $SSH $BOARD "$SUDO bash /tmp/hevc-load-p9.sh $P9 $KO_MD5 '$WD_GATE'" 2>/dev/null | tr -d '\r')
  if ! echo "$LOAD" | grep -q 'LOAD: OK'; then
    log "AB roll=$ROLL p9=$P9 boot=$BID status=LOAD-FAIL :: ${LOAD:-<empty>}"
    # not a hang — board answered ssh; retry once next roll after reboot
  else
    RES=$(timeout 200 $SSH $BOARD "$SUDO bash $STAGE/run-one.sh p9ab$ROLL" 2>/dev/null | grep '^RESULT' | tr -d '\r')
    if [ -z "$RES" ]; then
      # empty RESULT: distinguish hang from artifact miss — board still answering?
      if timeout 15 $SSH $BOARD true 2>/dev/null; then
        log "AB roll=$ROLL p9=$P9 boot=$BID status=NO-RESULT-BOARD-ALIVE (check run-one log)"
      else
        log "AB roll=$ROLL p9=$P9 boot=$BID status=HUNG — waiting for watchdog recovery"
        wait_board 240 || { log "roll $ROLL: board LOST after hang — abort"; exit 2; }
      fi
    else
      OUT=$(echo "$RES" | grep -o 'outputs=[0-9]*' | cut -d= -f2); OUT=${OUT:-0}
      PK=$(timeout 20 $SSH $BOARD "$SUDO dmesg | grep -c 'PARKED-ACK'" 2>/dev/null | tr -d '\r'); PK=${PK:-?}
      FR=$(timeout 20 $SSH $BOARD "$SUDO dmesg | grep -c 'fresh=rd'" 2>/dev/null | tr -d '\r'); FR=${FR:-?}
      log "AB roll=$ROLL p9=$P9 boot=$BID status=SURVIVED outputs=$OUT parked=$PK fresh=$FR"
      log "   $RES"
      if [ "$OUT" -ge 150 ]; then log "SUCCESS: 150/150 on roll $ROLL (p9=$P9) — stopping"; exit 0; fi
    fi
  fi
  # reboot for next roll (reload-per-roll discipline)
  timeout 30 $SSH $BOARD "$SUDO sh -c 'sync; reboot -f'" 2>/dev/null
  sleep 50
  ROLL=$((ROLL + 1))
done
log "=== p9-ab done: $TOTAL rolls ==="
rm -f "$BOARD_LOAD"
# quick aggregate: median outputs per arm
grep 'status=SURVIVED' "$LOG" | awk '{for(i=1;i<=NF;i++){if($i~/^p9=/)a=$i;if($i~/^outputs=/)split($i,o,"=")};s[a]+=o[2];c[a]++} END{for(k in s) printf "%s mean=%.1f n=%d\n", k, s[k]/c[k], c[k]}' | tee -a "$LOG"
