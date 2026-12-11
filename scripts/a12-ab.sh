#!/bin/bash
# A1+A2 reactive-arm A/B ladder (tick 109 pre-code): Branch A test.
# docs/chunk-feed-port-design.md §6 Branch A: if P13 shows AUTONOMOUS>0 with
# the engine vendor-armed (p13=7), the reactive chain EXISTS — A1 stops the
# host 4-kick at the P8a FALLBACK (bounded no-kick extensions) and A2 answers
# the MCU's 0x9 NAL_SEARCH_DONE with the vendor parse_type selection
# (vh265.c:7604-7778: VPS->1 SPS->2 PPS->3 slice->4 else f0) instead of the
# dialect remap's DECODE-on-stale-RPM misroute.
# RUN ONLY IF the P13 verdict lands Branch A (aut>0 on some p13 arm).
# ROLLS-PER-BOOT discipline (b1 model): rmmod/insmod per roll; sysfs flip of
# hevc_a1_nokick/hevc_a2_search (0644) when the module ref is held by a
# KILL-zombie.
# Arms: A=1 (a1_nokick=15 a2_search=1), A=0 baseline alternating; config
# p4=0 p5=1 p8a=100 h11=0 h10=0 p13=7 FIXED (p13=7 = full vendor session
# arm: Branch A premise; A=0 arm is exactly the P13-7 control).
# Stream: ORIGINAL hevc_1080p30.h265.
# Verdict space:
#   - A=1 s9>0 (0x9 events arrive via ISR) + band >= baseline => reactive
#     chain alive: fold into known-best, then unbounded no-kick + 0x8 route.
#   - A=1 s9=0 + a1ext>0 + fb after exhaustion => 0x9 never pulses (level
#     delivery or no chaining): Branch A dead, Branch B confirmed.
#   - band drop on A=1 => the MCU was waiting for the host kick: the
#     collision premise itself dies; re-baseline before any further port.
# Usage: a12-ab.sh [rolls_per_arm] [board]   (default 2 rolls/arm, board 178)
#   board: 178 = qvy@192.168.1.178 crash-lottery (deploy_key, sudo 'q')
#          104 = ONLY after .178 proves the arm survives (doctrine).
set -u
BOARD_ID=${2:-178}
DIR=/home/qvy/hevc-unattended
KO=$DIR/ko/a12-c8bf5704-meson-vdec.ko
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
  *) echo "a12-ab: only boards 104/178 sanctioned (.136/.197 VDEC-fault)"; exit 1 ;;
esac
SSH="ssh -o ConnectTimeout=8 -o BatchMode=yes -o StrictHostKeyChecking=accept-new $KEYOPT"
SCP="scp -q -o ConnectTimeout=8 -o BatchMode=yes $KEYOPT"
LOG=$DIR/a12-ab${BOARD_ID}.log
STREAM=/home/qvy/Code/meson-vdec-hevc/testdata/hevc_1080p30.h265
STREAM_MD5=320bacb16d663e0f322eb6467f6996e0

[ -f "$KO" ] || { echo "ABORT: ko not pinned: $KO"; exit 1; }
[ -f "$KO.md5" ] || { echo "ABORT: missing md5 sidecar $KO.md5"; exit 1; }
KO_MD5=$(awk '{print $1}' "$KO.md5")
EXPECT_MD5=$(md5sum "$KO" | awk '{print $1}')
[ "$EXPECT_MD5" = "$KO_MD5" ] || { echo "ABORT: host ko md5 $EXPECT_MD5 != sidecar $KO_MD5"; exit 1; }
EXPECT_SMD5=$(md5sum "$STREAM" | awk '{print $1}')
[ "$EXPECT_SMD5" = "$STREAM_MD5" ] || { echo "ABORT: host stream md5 $EXPECT_SMD5 != $STREAM_MD5"; exit 1; }

# board-side per-roll runner. $1=A arm (0/1), $2=ko md5, $3=stream md5, $4=wd gate cmd.
BOARD_RUN=$(mktemp /tmp/hevc-run-a12.XXXXXX.sh)
cat > "$BOARD_RUN" <<'EOF'
#!/bin/bash
A=$1
KOMD5=$2
SMD5=$3
if [ "$A" = "1" ]; then A1V=15; A2V=1; else A1V=0; A2V=0; fi
bash -c "$4" || { echo "LOAD: no watchdog holder — refuse"; exit 1; }
md5sum /tmp/meson-vdec-live.ko | grep -q "$KOMD5" || { echo "LOAD: ko md5 mismatch on board"; exit 1; }
md5sum /tmp/hevc_orig.h265 | grep -q "$SMD5" || { echo "LOAD: stream md5 mismatch"; exit 1; }
pgrep -x gst-launch-1.0 >/dev/null && { echo "LOAD: gst running — refuse"; exit 1; }
RELOAD=ko
if lsmod | grep -q '^meson_vdec '; then
  rmmod meson_vdec 2>/dev/null
fi
if ! lsmod | grep -q '^meson_vdec '; then
  insmod /tmp/meson-vdec-live.ko hevc_vendor_mc=1 hevc_pswd_ms=100 hevc_p4_starve=0 hevc_p5_nib6=1 hevc_p8a_swait_ms=100 hevc_h11_skip=0 hevc_h10_sticky=0 hevc_p13_search=7 hevc_a1_nokick=$A1V hevc_a2_search=$A2V || { echo "LOAD: insmod failed rc=$?"; dmesg | tail -5; exit 1; }
else
  # module ref held (zombie teardown) — flip the arms via sysfs instead
  echo $A1V > /sys/module/meson_vdec/parameters/hevc_a1_nokick 2>/dev/null || { echo "LOAD: rmmod busy AND sysfs toggle failed"; exit 1; }
  echo $A2V > /sys/module/meson_vdec/parameters/hevc_a2_search 2>/dev/null || { echo "LOAD: sysfs a2 toggle failed"; exit 1; }
  RELOAD=sysfs
fi
echo 0 > /sys/module/meson_vdec/parameters/hevc_feed_cap 2>/dev/null
mountpoint -q /sys/kernel/debug || mount -t debugfs none /sys/kernel/debug 2>/dev/null
echo "file vdec_helpers.c +p" > /sys/kernel/debug/dynamic_debug/control 2>/dev/null
echo "LOAD: dyndbg $(grep -m1 'Buffer %u done' /sys/kernel/debug/dynamic_debug/control 2>/dev/null | grep -oE '=[[:alnum:]_]*p' || echo MISSING)"
echo "LOAD: OK reload=$RELOAD a1=$(cat /sys/module/meson_vdec/parameters/hevc_a1_nokick) a2=$(cat /sys/module/meson_vdec/parameters/hevc_a2_search) p13=$(cat /sys/module/meson_vdec/parameters/hevc_p13_search) p8a=$(cat /sys/module/meson_vdec/parameters/hevc_p8a_swait_ms) vendor=$(cat /sys/module/meson_vdec/parameters/hevc_vendor_mc)"
dmesg -C
timeout -s KILL 45 gst-launch-1.0 -q filesrc location=/tmp/hevc_orig.h265 ! h265parse ! v4l2h265dec ! fakesink sync=false > /tmp/a12-gst.log 2>&1
RC=$?
OUT=$(dmesg | grep -c 'done, ts'); OUT=${OUT:-0}
VD=$(dmesg | grep -c 'vendor done'); VD=${VD:-0}
DPB=$(dmesg | grep -c 'frame created'); DPB=${DPB:-0}
FB=$(dmesg | grep -c 'P8a FALLBACK'); FB=${FB:-0}
AUT=$(dmesg | grep -c 'P8a AUTONOMOUS'); AUT=${AUT:-0}
A1X=$(dmesg | grep -c 'hevc-a1: no-kick'); A1X=${A1X:-0}
S9=$(dmesg | grep -c 'hevc-a2: SEARCH_DONE'); S9=${S9:-0}
HDR=$(dmesg | grep -c 'hevc-a2: header'); HDR=${HDR:-0}
echo "RESULT rc=$RC outputs=$OUT vdone=$VD dpb=$DPB fb=$FB aut=$AUT a1ext=$A1X s9=$S9 hdr=$HDR a1=$(cat /sys/module/meson_vdec/parameters/hevc_a1_nokick) a2=$(cat /sys/module/meson_vdec/parameters/hevc_a2_search)"
echo "=== dmesg excerpt:"
dmesg | grep -E 'hevc-pre|hevc-a1|hevc-a2|hevc-p13|hevc-pswd|PARKED-ACK|search timeout|NOREF|BUFEMPTY|error|failed' | tail -25
echo "=== gst stderr:"
tail -15 /tmp/a12-gst.log 2>/dev/null
EOF

log() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }
wait_board() { local t=0 lim=${1:-300}; while [ $t -lt $lim ]; do timeout 15 $SSH $BOARD true 2>/dev/null && return 0; sleep 10; t=$((t+10)); done; return 1; }

N_ARM=${1:-2}
AGED_STREAK=0
log "=== a12-ab (rolls-per-boot) start board=$BOARD_ID rolls_per_arm=$N_ARM ko=$KO md5=$KO_MD5 stream=orig ==="
ROLL=0
for i in $(seq 1 "$N_ARM"); do
  for A in 1 0; do
    ROLL=$((ROLL+1))
    if ! wait_board 300; then
      log "roll $ROLL: board unreachable 300s — BOARD LOST, stop (power cycle?)"
      echo "ABORT board-lost before roll $ROLL" >> "$LOG"; exit 2
    fi
    BID=$(timeout 15 $SSH $BOARD 'cut -c1-8 /proc/sys/kernel/random/boot_id' 2>/dev/null | tr -d '\r')
    $SCP "$KO" $BOARD:/tmp/meson-vdec-live.ko \
      && $SCP "$STREAM" $BOARD:/tmp/hevc_orig.h265 \
      && $SCP "$BOARD_RUN" $BOARD:/tmp/hevc-run-a12.sh
    timeout 20 $SSH $BOARD "$SUDO chmod 0755 /tmp/hevc-run-a12.sh" 2>/dev/null
    RUN=$(timeout 200 $SSH $BOARD "$SUDO bash /tmp/hevc-run-a12.sh $A $KO_MD5 $STREAM_MD5 '$WD_GATE'" 2>/dev/null | tr -d '\r')
    # persist FULL per-roll evidence to host (tick-78 rule: never trust a death without its log)
    mkdir -p "$DIR/a12-evidence"
    EVID=$DIR/a12-evidence/a12-roll${ROLL}-a${A}-boot${BID:-none}-$(date +%H%M%S).log
    printf '%s\n' "$RUN" > "$EVID"
    if ! echo "$RUN" | grep -q '^RESULT'; then
      if echo "$RUN" | grep -q 'LOAD:'; then
        log "AB roll=$ROLL a=$A boot=$BID status=LOAD-FAIL :: $(echo "$RUN" | grep LOAD | tr '\n' ' ')"
        break 2
      elif timeout 15 $SSH $BOARD true 2>/dev/null; then
        log "AB roll=$ROLL a=$A boot=$BID status=NO-RESULT-BOARD-ALIVE (harness glitch)"
      else
        log "AB roll=$ROLL a=$A boot=$BID status=HUNG — CONCLUSIVE, waiting for watchdog recovery"
        wait_board 240 || { log "roll $ROLL: board LOST after hang — abort"; exit 2; }
      fi
    else
      RES=$(echo "$RUN" | grep '^RESULT')
      RL=$(echo "$RUN" | grep -o 'reload=[a-z]*' | head -1); RL=${RL:-reload=?}
      OUT=$(echo "$RES" | grep -o 'outputs=[0-9]*' | cut -d= -f2); OUT=${OUT:-0}
      RC=$(echo "$RES" | grep -o 'rc=[0-9]*' | cut -d= -f2); RC=${RC:-?}
      S9X=$(echo "$RES" | grep -o 's9=[0-9]*' | cut -d= -f2); S9X=${S9X:-0}
      A1X=$(echo "$RES" | grep -o 'a1ext=[0-9]*' | cut -d= -f2); A1X=${A1X:-0}
      FBX=$(echo "$RES" | grep -o 'fb=[0-9]*' | cut -d= -f2); FBX=${FBX:-0}
      log "AB roll=$ROLL a=$A boot=$BID status=SURVIVED $RL $RES"
      # arm-effect self-checks
      if [ "$A" = "0" ] && [ "$((S9X + A1X))" -gt 0 ]; then log "  SELF-CHECK FAIL: baseline arm shows s9=$S9X a1ext=$A1X (param not in effect?)"; fi
      if [ "$A" = "1" ] && [ "$FBX" -gt 0 ] && [ "$A1X" = "0" ]; then log "  SELF-CHECK WARN: fb=$FBX but a1ext=0 — no-kick arm not reached?"; fi
      if [ "$A" = "1" ] && [ "$S9X" -gt 0 ]; then log "  *** 0x9 SEARCH_DONE events ARRIVED via ISR (s9=$S9X): reactive chaining observable — Branch A alive ***"; fi
      if [ "$A" = "1" ] && [ "$S9X" = "0" ] && [ "$A1X" -gt 0 ]; then log "  *** no 0x9 pulses despite $A1X no-kick extensions: ISR-path delivery dead — check level-delivery hypothesis before closing Branch A ***"; fi
      if [ "$OUT" -ge 150 ]; then log "SUCCESS 150/150 on a=$A — stopping"; exit 0; fi
      if [ "$RC" = "1" ] && [ "$OUT" -le 2 ]; then
        if [ "$AGED_STREAK" -lt 1 ]; then
          AGED_STREAK=1
          log "roll $ROLL: rc=1 outputs=$OUT — settle 30 s + SAME-BOOT retry (NO reboot: tick-78 rule)"
          sleep 30
          ROLL=$((ROLL-1))
          continue
        fi
        log "roll $ROLL: rc=1 outputs=$OUT AGAIN after same-boot retry — REAL DEATH (see $EVID) — continuing sequence"
      fi
      AGED_STREAK=0
    fi
    sleep 15   # kill-poison settle between rolls (tick-71)
  done
done
rm -f "$BOARD_RUN"
log "=== a12-ab done: $ROLL rolls (no per-roll reboots unless HUNG) ==="
