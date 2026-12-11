#!/bin/bash
# B2 A/B ladder (tick 94 pre-code): vendor BUFEMPTY GET_DATA top-up response.
# docs/chunk-feed-port-design.md §6 Branch B2: answer 0x20/0x24 with
# DECODE_SIZE top-up + DEC_STATUS=(st==0x24 ? ff : fd) — vendor vh265.c:9109
# dialect (no 0x5 re-command, no MAIN_REQ kick, no WAIT_FLAG bit1 clear) —
# instead of the current re-command recipe. lvl < 0x200 falls through to the
# old recipe (vendor retry threshold, behavior floor).
# RUN ONLY IF the P13 verdict lands Branch B (AUTONOMOUS=0 with provable arm).
# ROLLS-PER-BOOT discipline (b1 model): rmmod/insmod per roll; sysfs flip of
# hevc_b2_getdata (0644) when the module ref is held by a KILL-zombie.
# Arms: b2=1, b2=0 (baseline) alternating; config p4=0 p5=1 p8a=100
# h11=0 h10=0 p13=0 b1=0 FIXED (one variable per roll).
# Stream: ORIGINAL hevc_1080p30.h265.
# Verdict space:
#   - b2=1 answers fire (ff/fd>0) + band >= baseline => vendor starvation
#     dialect is at least harmless; watch whether the wall class shifts.
#   - b2=1 answers fire + band IMPROVES => BUFEMPTY dialect collision was a
#     real contributor; fold into known-best config.
#   - b2=1 ans=0 (no BUFEMPTY events on good rolls) => B2 is untestable on
#     this stream/config — no verdict, hygiene only.
#   - band DROP on b2=1 => ff/fd answers stall the MCU; Branch B2 dead,
#     old 0x5 re-command dialect is correct for blob_12.
# Usage: b2-ab.sh [rolls_per_arm] [board]   (default 2 rolls/arm, board 178)
#   board: 178 = qvy@192.168.1.178 crash-lottery (deploy_key, sudo 'q')
#          104 = ONLY after .178 proves the arm survives (doctrine).
set -u
BOARD_ID=${2:-178}
DIR=/home/qvy/hevc-unattended
KO=$DIR/ko/b2-37fb7c62-meson-vdec.ko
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
  *) echo "b2-ab: only boards 104/178 sanctioned (.136/.197 VDEC-fault)"; exit 1 ;;
esac
SSH="ssh -o ConnectTimeout=8 -o BatchMode=yes -o StrictHostKeyChecking=accept-new $KEYOPT"
SCP="scp -q -o ConnectTimeout=8 -o BatchMode=yes $KEYOPT"
LOG=$DIR/b2-ab${BOARD_ID}.log
STREAM=/home/qvy/Code/meson-vdec-hevc/testdata/hevc_1080p30.h265
STREAM_MD5=320bacb16d663e0f322eb6467f6996e0

[ -f "$KO" ] || { echo "ABORT: ko not pinned: $KO"; exit 1; }
[ -f "$KO.md5" ] || { echo "ABORT: missing md5 sidecar $KO.md5"; exit 1; }
KO_MD5=$(awk '{print $1}' "$KO.md5")
EXPECT_MD5=$(md5sum "$KO" | awk '{print $1}')
[ "$EXPECT_MD5" = "$KO_MD5" ] || { echo "ABORT: host ko md5 $EXPECT_MD5 != sidecar $KO_MD5"; exit 1; }
EXPECT_SMD5=$(md5sum "$STREAM" | awk '{print $1}')
[ "$EXPECT_SMD5" = "$STREAM_MD5" ] || { echo "ABORT: host stream md5 $EXPECT_SMD5 != $STREAM_MD5"; exit 1; }

# board-side per-roll runner. $1=b2 val, $2=ko md5, $3=stream md5, $4=wd gate cmd.
BOARD_RUN=$(mktemp /tmp/hevc-run-b2.XXXXXX.sh)
cat > "$BOARD_RUN" <<'EOF'
#!/bin/bash
B2=$1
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
  insmod /tmp/meson-vdec-live.ko hevc_vendor_mc=1 hevc_pswd_ms=100 hevc_p4_starve=0 hevc_p5_nib6=1 hevc_p8a_swait_ms=100 hevc_h11_skip=0 hevc_h10_sticky=0 hevc_p13_search=0 hevc_b1_mpcgate=0 hevc_b2_getdata=$B2 || { echo "LOAD: insmod failed rc=$?"; dmesg | tail -5; exit 1; }
else
  # module ref held (zombie teardown) — flip the arm via sysfs instead
  echo $B2 > /sys/module/meson_vdec/parameters/hevc_b2_getdata 2>/dev/null || { echo "LOAD: rmmod busy AND sysfs toggle failed"; exit 1; }
  RELOAD=sysfs
fi
echo 0 > /sys/module/meson_vdec/parameters/hevc_feed_cap 2>/dev/null
mountpoint -q /sys/kernel/debug || mount -t debugfs none /sys/kernel/debug 2>/dev/null
echo "file vdec_helpers.c +p" > /sys/kernel/debug/dynamic_debug/control 2>/dev/null
echo "LOAD: dyndbg $(grep -m1 'Buffer %u done' /sys/kernel/debug/dynamic_debug/control 2>/dev/null | grep -oE '=[[:alnum:]_]*p' || echo MISSING)"
echo "LOAD: OK reload=$RELOAD b2=$(cat /sys/module/meson_vdec/parameters/hevc_b2_getdata) p8a=$(cat /sys/module/meson_vdec/parameters/hevc_p8a_swait_ms) vendor=$(cat /sys/module/meson_vdec/parameters/hevc_vendor_mc)"
dmesg -C
timeout -s KILL 45 gst-launch-1.0 -q filesrc location=/tmp/hevc_orig.h265 ! h265parse ! v4l2h265dec ! fakesink sync=false > /tmp/b2-gst.log 2>&1
RC=$?
OUT=$(dmesg | grep -c 'done, ts'); OUT=${OUT:-0}
VD=$(dmesg | grep -c 'vendor done'); VD=${VD:-0}
DPB=$(dmesg | grep -c 'frame created'); DPB=${DPB:-0}
BE=$(dmesg | grep -cE 'hevc-ev: BUFEMPTY st=(20|24)'); BE=${BE:-0}
FF=$(dmesg | grep -c 'hevc-b2: GET_DATA.*resp=ff'); FF=${FF:-0}
FD=$(dmesg | grep -c 'hevc-b2: GET_DATA.*resp=fd'); FD=${FD:-0}
LAST=$(dmesg | grep 'hevc-b2: GET_DATA' | tail -1)
BEL=$(echo "$LAST" | grep -o 'below=[0-9]*' | cut -d= -f2); BEL=${BEL:-0}
echo "RESULT rc=$RC outputs=$OUT vdone=$VD dpb=$DPB be=$BE ans=$((FF + FD)) ff=$FF fd=$FD below=$BEL b2=$(cat /sys/module/meson_vdec/parameters/hevc_b2_getdata)"
echo "=== dmesg excerpt:"
dmesg | grep -E 'hevc-pre|hevc-b2|hevc-ev|hevc-pswd|PARKED-ACK|search timeout|NOREF|error|failed' | tail -25
echo "=== gst stderr:"
tail -15 /tmp/b2-gst.log 2>/dev/null
EOF

log() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }
wait_board() { local t=0 lim=${1:-300}; while [ $t -lt $lim ]; do timeout 15 $SSH $BOARD true 2>/dev/null && return 0; sleep 10; t=$((t+10)); done; return 1; }

N_ARM=${1:-2}
AGED_STREAK=0
log "=== b2-ab (rolls-per-boot) start board=$BOARD_ID rolls_per_arm=$N_ARM ko=$KO md5=$KO_MD5 stream=orig ==="
ROLL=0
for i in $(seq 1 "$N_ARM"); do
  for B2 in 1 0; do
    ROLL=$((ROLL+1))
    if ! wait_board 300; then
      log "roll $ROLL: board unreachable 300s — BOARD LOST, stop (power cycle?)"
      echo "ABORT board-lost before roll $ROLL" >> "$LOG"; exit 2
    fi
    BID=$(timeout 15 $SSH $BOARD 'cut -c1-8 /proc/sys/kernel/random/boot_id' 2>/dev/null | tr -d '\r')
    $SCP "$KO" $BOARD:/tmp/meson-vdec-live.ko \
      && $SCP "$STREAM" $BOARD:/tmp/hevc_orig.h265 \
      && $SCP "$BOARD_RUN" $BOARD:/tmp/hevc-run-b2.sh
    timeout 20 $SSH $BOARD "$SUDO chmod 0755 /tmp/hevc-run-b2.sh" 2>/dev/null
    RUN=$(timeout 200 $SSH $BOARD "$SUDO bash /tmp/hevc-run-b2.sh $B2 $KO_MD5 $STREAM_MD5 '$WD_GATE'" 2>/dev/null | tr -d '\r')
    # persist FULL per-roll evidence to host (tick-78 rule: never trust a death without its log)
    mkdir -p "$DIR/b2-evidence"
    EVID=$DIR/b2-evidence/b2-roll${ROLL}-b${B2}-boot${BID:-none}-$(date +%H%M%S).log
    printf '%s\n' "$RUN" > "$EVID"
    if ! echo "$RUN" | grep -q '^RESULT'; then
      if echo "$RUN" | grep -q 'LOAD:'; then
        log "AB roll=$ROLL b2=$B2 boot=$BID status=LOAD-FAIL :: $(echo "$RUN" | grep LOAD | tr '\n' ' ')"
        break 2
      elif timeout 15 $SSH $BOARD true 2>/dev/null; then
        log "AB roll=$ROLL b2=$B2 boot=$BID status=NO-RESULT-BOARD-ALIVE (harness glitch)"
      else
        log "AB roll=$ROLL b2=$B2 boot=$BID status=HUNG — CONCLUSIVE, waiting for watchdog recovery"
        wait_board 240 || { log "roll $ROLL: board LOST after hang — abort"; exit 2; }
      fi
    else
      RES=$(echo "$RUN" | grep '^RESULT')
      RL=$(echo "$RUN" | grep -o 'reload=[a-z]*' | head -1); RL=${RL:-reload=?}
      OUT=$(echo "$RES" | grep -o 'outputs=[0-9]*' | cut -d= -f2); OUT=${OUT:-0}
      RC=$(echo "$RES" | grep -o 'rc=[0-9]*' | cut -d= -f2); RC=${RC:-?}
      ANS=$(echo "$RES" | grep -o 'ans=[0-9]*' | cut -d= -f2); ANS=${ANS:-0}
      BEX=$(echo "$RES" | grep -o 'be=[0-9]*' | cut -d= -f2); BEX=${BEX:-0}
      BELX=$(echo "$RES" | grep -o 'below=[0-9]*' | cut -d= -f2); BELX=${BELX:-0}
      log "AB roll=$ROLL b2=$B2 boot=$BID status=SURVIVED $RL $RES"
      # arm-effect self-checks
      if [ "$B2" = "0" ] && [ "$ANS" -gt 0 ]; then log "  SELF-CHECK FAIL: baseline arm shows ans=$ANS (param not in effect?)"; fi
      if [ "$B2" = "1" ] && [ "$BEX" -gt 0 ] && [ "$ANS" -eq 0 ]; then log "  NOTE: $BEX BUFEMPTY(20/24) events but zero b2 answers — check vendor_mc + below= on the roll log"; fi
      if [ "$B2" = "1" ] && [ "$ANS" -gt 0 ] && [ "$((ANS + BELX))" -ne "$BEX" ]; then log "  SELF-CHECK WARN: ans=$ANS below=$BELX != be=$BEX (an event bypassed the gate?)"; fi
      if [ "$OUT" -ge 150 ]; then log "SUCCESS 150/150 on b2=$B2 — stopping"; exit 0; fi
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
log "=== b2-ab done: $ROLL rolls (no per-roll reboots unless HUNG) ==="
