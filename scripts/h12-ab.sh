#!/bin/bash
# H12 A/B ladder v2 (tick 75): P10 vendor-style one-shot recovery on the CLEAN p4off
# base, idr30 stream. ROLLS-PER-BOOT discipline (tick-74 CONT fix): the v1
# reboot-per-roll design burned 2 physical power cycles on .178's warm-reboot
# unreliability (4th loss). v2 runs every roll on one boot:
#   - primary: rmmod + insmod per roll (fresh module session, tick-70 p45 model —
#     proven 4 arms on one boot)
#   - fallback: if rmmod is blocked (KILL-zombie holds ref), flip
#     hevc_p10_recover via sysfs (0644; p10_n is per-context so a new gst
#     session gets a fresh one-shot budget regardless)
#   - AGED-SESSION death (rc=1 outputs<=2 fast SEARCHTIMEOUT, tick-71 class):
#     ONE forced reboot (sync; reboot -f, tick-65 discipline) then retry the roll
#   - HUNG: wait for watchdog reboot, continue
# Arms: p10=1 vs p10=0 alternating, config p4=0 p5=1 p8a=100 fixed.
# Verdict space (RE-ROADMAP H12): p10=1 roll fires 'hevc-p10: recovery done' AND
# post-recovery pcst CHANGES from a41f03e0 AND outputs pass the pre-wall count =>
# parser reset works -> prevention follow-up. done but pcst unchanged / outputs
# same => P10 dead -> full chunk-feed port.
# Usage: h12-ab.sh [rolls_per_arm] [board]   (default 2 rolls/arm, board 178)
#   board: 178 = qvy@192.168.1.178 p295 crash-lottery (deploy_key, sudo 'q')
#          104 = qvy@192.168.1.104 wall panel (sudo 'q', gate=hevc-wd)
# Output: one AB line per roll:
#   AB roll=N p10=X boot=<bid> status=SURVIVED|LOAD-FAIL|HUNG reload=ko|sysfs outputs=Y recover=R done=D pcst=<last>
set -u
BOARD_ID=${2:-178}
DIR=/home/qvy/hevc-unattended
KO=$DIR/ko/p4off-5663e867-meson-vdec.ko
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
  *) echo "h12-ab: only boards 104/178 sanctioned (.136 VDEC-fault)"; exit 1 ;;
esac
SSH="ssh -o ConnectTimeout=8 -o BatchMode=yes -o StrictHostKeyChecking=accept-new $KEYOPT"
SCP="scp -q -o ConnectTimeout=8 -o BatchMode=yes $KEYOPT"
LOG=$DIR/h12-ab${BOARD_ID}.log
STREAM=/home/qvy/Code/meson-vdec-hevc/testdata/hevc_1080p30_idr30.h265
STREAM_MD5=de4be8f209717738984f0171f9e601a4

[ -f "$KO" ] || { echo "ABORT: ko not pinned: $KO"; exit 1; }
[ -f "$KO.md5" ] || { echo "ABORT: missing md5 sidecar $KO.md5"; exit 1; }
KO_MD5=$(awk '{print $1}' "$KO.md5")
EXPECT_MD5=$(md5sum "$KO" | awk '{print $1}')
[ "$EXPECT_MD5" = "$KO_MD5" ] || { echo "ABORT: host ko md5 $EXPECT_MD5 != sidecar $KO_MD5"; exit 1; }
EXPECT_SMD5=$(md5sum "$STREAM" | awk '{print $1}')
[ "$EXPECT_SMD5" = "$STREAM_MD5" ] || { echo "ABORT: host stream md5 $EXPECT_SMD5 != $STREAM_MD5"; exit 1; }

# board-side per-roll runner. $1=p10 val, $2=ko md5, $3=stream md5, $4=wd gate cmd.
# Rolls-per-boot: fresh rmmod/insmod when possible, sysfs toggle when the module
# ref is held by a KILL-zombie (tick-32 class).
BOARD_RUN=$(mktemp /tmp/hevc-run-h12.XXXXXX.sh)
cat > "$BOARD_RUN" <<'EOF'
#!/bin/bash
P10=$1
KOMD5=$2
SMD5=$3
bash -c "$4" || { echo "LOAD: no watchdog holder — refuse"; exit 1; }
md5sum /tmp/meson-vdec-live.ko | grep -q "$KOMD5" || { echo "LOAD: ko md5 mismatch on board"; exit 1; }
md5sum /tmp/hevc_idr30.h265 | grep -q "$SMD5" || { echo "LOAD: stream md5 mismatch"; exit 1; }
pgrep -x gst-launch-1.0 >/dev/null && { echo "LOAD: gst running — refuse"; exit 1; }
RELOAD=ko
if lsmod | grep -q '^meson_vdec '; then
  rmmod meson_vdec 2>/dev/null
fi
if ! lsmod | grep -q '^meson_vdec '; then
  insmod /tmp/meson-vdec-live.ko hevc_vendor_mc=1 hevc_pswd_ms=100 hevc_p4_starve=0 hevc_p5_nib6=1 hevc_p8a_swait_ms=100 hevc_p10_recover=$P10 || { echo "LOAD: insmod failed rc=$?"; dmesg | tail -5; exit 1; }
else
  # module ref held (zombie teardown) — flip the arm via sysfs instead
  echo $P10 > /sys/module/meson_vdec/parameters/hevc_p10_recover 2>/dev/null || { echo "LOAD: rmmod busy AND sysfs toggle failed"; exit 1; }
  RELOAD=sysfs
fi
echo 0 > /sys/module/meson_vdec/parameters/hevc_feed_cap 2>/dev/null
mountpoint -q /sys/kernel/debug || mount -t debugfs none /sys/kernel/debug 2>/dev/null
echo "file vdec_helpers.c +p" > /sys/kernel/debug/dynamic_debug/control 2>/dev/null
echo "LOAD: dyndbg $(grep -m1 'Buffer %u done' /sys/kernel/debug/dynamic_debug/control 2>/dev/null | grep -oE '=[[:alnum:]_]*p' || echo MISSING)"
echo "LOAD: OK reload=$RELOAD p10=$(cat /sys/module/meson_vdec/parameters/hevc_p10_recover) p4=$(cat /sys/module/meson_vdec/parameters/hevc_p4_starve) vendor=$(cat /sys/module/meson_vdec/parameters/hevc_vendor_mc)"
dmesg -C
timeout -s KILL 45 gst-launch-1.0 -q filesrc location=/tmp/hevc_idr30.h265 ! h265parse ! v4l2h265dec ! fakesink sync=false > /tmp/h12-gst.log 2>&1
RC=$?
OUT=$(dmesg | grep -c 'done, ts'); OUT=${OUT:-0}
VD=$(dmesg | grep -c 'vendor done'); VD=${VD:-0}
DPB=$(dmesg | grep -c 'frame created'); DPB=${DPB:-0}
REC=$(dmesg | grep -c 'hevc-p10: RECOVER'); REC=${REC:-0}
DON=$(dmesg | grep -c 'hevc-p10: recovery done'); DON=${DON:-0}
PCST=$(dmesg | grep -o 'pcst=[0-9a-f]*' | tail -1)
echo "RESULT rc=$RC outputs=$OUT vdone=$VD dpb=$DPB recover=$REC done=$DON ${PCST:-pcst=none}"
dmesg | grep -E 'hevc-p10|hevc-pswd|hevc-strb|PARKED-ACK|search timeout|NOREF|BUFEMPTY|pcst=' | tail -25
EOF

log() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }
wait_board() { local t=0 lim=${1:-300}; while [ $t -lt $lim ]; do timeout 15 $SSH $BOARD true 2>/dev/null && return 0; sleep 10; t=$((t+10)); done; return 1; }
force_reboot() { timeout 15 $SSH $BOARD "$SUDO sh -c 'sync; reboot -f'" >/dev/null 2>&1; sleep 60; }

N_ARM=${1:-2}
AGED_STREAK=0
log "=== h12-ab v2 (rolls-per-boot) start board=$BOARD_ID rolls_per_arm=$N_ARM ko=$KO md5=$KO_MD5 stream=idr30 ==="
ROLL=0
for i in $(seq 1 "$N_ARM"); do
  for P10 in 1 0; do
    ROLL=$((ROLL+1))
    if ! wait_board 300; then
      log "roll $ROLL: board unreachable 300s — BOARD LOST, stop (power cycle?)"
      echo "ABORT board-lost before roll $ROLL" >> "$LOG"; exit 2
    fi
    BID=$(timeout 15 $SSH $BOARD 'cut -c1-8 /proc/sys/kernel/random/boot_id' 2>/dev/null | tr -d '\r')
    $SCP "$KO" $BOARD:/tmp/meson-vdec-live.ko \
      && $SCP "$STREAM" $BOARD:/tmp/hevc_idr30.h265 \
      && $SCP "$BOARD_RUN" $BOARD:/tmp/hevc-run-h12.sh
    timeout 20 $SSH $BOARD "$SUDO chmod 0755 /tmp/hevc-run-h12.sh" 2>/dev/null
    RUN=$(timeout 200 $SSH $BOARD "$SUDO bash /tmp/hevc-run-h12.sh $P10 $KO_MD5 $STREAM_MD5 '$WD_GATE'" 2>/dev/null | tr -d '\r')
    if ! echo "$RUN" | grep -q '^RESULT'; then
      if echo "$RUN" | grep -q 'LOAD:'; then
        log "AB roll=$ROLL p10=$P10 boot=$BID status=LOAD-FAIL :: $(echo "$RUN" | grep LOAD | tr '\n' ' ')"
        break 2
      elif timeout 15 $SSH $BOARD true 2>/dev/null; then
        log "AB roll=$ROLL p10=$P10 boot=$BID status=NO-RESULT-BOARD-ALIVE (harness glitch)"
      else
        log "AB roll=$ROLL p10=$P10 boot=$BID status=HUNG — CONCLUSIVE, waiting for watchdog recovery"
        wait_board 240 || { log "roll $ROLL: board LOST after hang — abort"; exit 2; }
      fi
    else
      RES=$(echo "$RUN" | grep '^RESULT')
      RL=$(echo "$RUN" | grep -o 'reload=[a-z]*' | head -1); RL=${RL:-reload=?}
      OUT=$(echo "$RES" | grep -o 'outputs=[0-9]*' | cut -d= -f2); OUT=${OUT:-0}
      RC=$(echo "$RES" | grep -o 'rc=[0-9]*' | cut -d= -f2); RC=${RC:-?}
      REC=$(echo "$RES" | grep -o 'recover=[0-9]*' | cut -d= -f2); REC=${REC:-?}
      DON=$(echo "$RES" | grep -o 'done=[0-9]*' | cut -d= -f2); DON=${DON:-?}
      PCST=$(echo "$RES" | grep -o 'pcst=[0-9a-f]*' | tail -1)
      log "AB roll=$ROLL p10=$P10 boot=$BID status=SURVIVED $RL $RES"
      echo "   $PCST" >> "$LOG"
      echo "$RUN" | grep -E 'LOAD:|hevc-p10|hevc-pswd|hevc-strb|PARKED-ACK|search timeout|NOREF|BUFEMPTY' | tail -20 | sed 's/^/   /' >> "$LOG"
      if [ "$OUT" -ge 150 ]; then log "SUCCESS 150/150 on p10=$P10 — stopping"; exit 0; fi
      # AGED-SESSION class (tick-71): fast SEARCHTIMEOUT death — module session
      # poisoned by the previous roll; one forced reboot heals, retry same roll.
      if [ "$RC" = "1" ] && [ "$OUT" -le 2 ]; then
        AGED_STREAK=$((AGED_STREAK+1))
        if [ "$AGED_STREAK" -ge 2 ]; then
          log "roll $ROLL: AGED-SESSION twice in a row even after reboot — ABORT (systematic, not aging)"
          echo "ABORT aged-session-loop" >> "$LOG"; exit 2
        fi
        log "roll $ROLL: AGED-SESSION signature (rc=1 outputs=$OUT) — forced reboot + retry"
        force_reboot
        ROLL=$((ROLL-1))
        continue
      fi
      AGED_STREAK=0
    fi
  done
done
rm -f "$BOARD_RUN"
log "=== h12-ab v2 done: $ROLL rolls (no per-roll reboots unless AGED/HUNG) ==="
