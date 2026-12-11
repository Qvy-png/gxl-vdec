#!/bin/bash
# B1 A/B ladder (tick 92 pre-code): event-driven parse-next mpc-gate.
# docs/chunk-feed-port-design.md §6 Branch B1: only issue the host parse-next
# 4-kick when the MCU has LEFT the named re-serve spin windows (CMD_FETCH
# 0x1d5..0x1e5, STREAM_RD-ack 0x3e6..0x3f5, VLD-halt 0x6e8..0x701); defer up
# to hevc_b1_wait_ms then kick anyway (TIMEOUT = old behavior, no regression).
# RUN ONLY IF the P13 verdict lands Branch B (AUTONOMOUS=0 with provable arm).
# ROLLS-PER-BOOT discipline (p13 model): rmmod/insmod per roll; sysfs flip of
# hevc_b1_mpcgate (0644) when the module ref is held by a KILL-zombie.
# Arms: b1=1, b1=0 (baseline) alternating; config p4=0 p5=1 p8a=100
# h11=0 h10=0 p13=0 FIXED (one variable per roll).
# Stream: ORIGINAL hevc_1080p30.h265.
# Verdict space:
#   - b1=1 EXIT kicks dominate + band >= baseline => collision theory holds,
#     gate folds into known-best; chase exact exit condition (H13 v3).
#   - b1=1 TIMEOUT kicks dominate at the wall => MCU never leaves the spin
#     there (consistent with re-serve-waiting-on-dead-resource); gate is
#     hygiene only, Branch B needs B2/GET_DATA or the collision premise dies.
#   - band drop on b1=1 => gate itself harmful; Branch B1 dead.
# Usage: b1-ab.sh [rolls_per_arm] [board]   (default 2 rolls/arm, board 178)
#   board: 178 = qvy@192.168.1.178 crash-lottery (deploy_key, sudo 'q')
#          104 = ONLY after .178 proves the arm survives (doctrine).
set -u
BOARD_ID=${2:-178}
DIR=/home/qvy/hevc-unattended
KO=$DIR/ko/b1-f9874fad-meson-vdec.ko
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
  *) echo "b1-ab: only boards 104/178 sanctioned (.136/.197 VDEC-fault)"; exit 1 ;;
esac
SSH="ssh -o ConnectTimeout=8 -o BatchMode=yes -o StrictHostKeyChecking=accept-new $KEYOPT"
SCP="scp -q -o ConnectTimeout=8 -o BatchMode=yes $KEYOPT"
LOG=$DIR/b1-ab${BOARD_ID}.log
STREAM=/home/qvy/Code/meson-vdec-hevc/testdata/hevc_1080p30.h265
STREAM_MD5=320bacb16d663e0f322eb6467f6996e0

[ -f "$KO" ] || { echo "ABORT: ko not pinned: $KO"; exit 1; }
[ -f "$KO.md5" ] || { echo "ABORT: missing md5 sidecar $KO.md5"; exit 1; }
KO_MD5=$(awk '{print $1}' "$KO.md5")
EXPECT_MD5=$(md5sum "$KO" | awk '{print $1}')
[ "$EXPECT_MD5" = "$KO_MD5" ] || { echo "ABORT: host ko md5 $EXPECT_MD5 != sidecar $KO_MD5"; exit 1; }
EXPECT_SMD5=$(md5sum "$STREAM" | awk '{print $1}')
[ "$EXPECT_SMD5" = "$STREAM_MD5" ] || { echo "ABORT: host stream md5 $EXPECT_SMD5 != $STREAM_MD5"; exit 1; }

# board-side per-roll runner. $1=b1 val, $2=ko md5, $3=stream md5, $4=wd gate cmd.
BOARD_RUN=$(mktemp /tmp/hevc-run-b1.XXXXXX.sh)
cat > "$BOARD_RUN" <<'EOF'
#!/bin/bash
B1=$1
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
  insmod /tmp/meson-vdec-live.ko hevc_vendor_mc=1 hevc_pswd_ms=100 hevc_p4_starve=0 hevc_p5_nib6=1 hevc_p8a_swait_ms=100 hevc_h11_skip=0 hevc_h10_sticky=0 hevc_p13_search=0 hevc_b1_mpcgate=$B1 || { echo "LOAD: insmod failed rc=$?"; dmesg | tail -5; exit 1; }
else
  # module ref held (zombie teardown) — flip the arm via sysfs instead
  echo $B1 > /sys/module/meson_vdec/parameters/hevc_b1_mpcgate 2>/dev/null || { echo "LOAD: rmmod busy AND sysfs toggle failed"; exit 1; }
  RELOAD=sysfs
fi
echo 0 > /sys/module/meson_vdec/parameters/hevc_feed_cap 2>/dev/null
mountpoint -q /sys/kernel/debug || mount -t debugfs none /sys/kernel/debug 2>/dev/null
echo "file vdec_helpers.c +p" > /sys/kernel/debug/dynamic_debug/control 2>/dev/null
echo "LOAD: dyndbg $(grep -m1 'Buffer %u done' /sys/kernel/debug/dynamic_debug/control 2>/dev/null | grep -oE '=[[:alnum:]_]*p' || echo MISSING)"
echo "LOAD: OK reload=$RELOAD b1=$(cat /sys/module/meson_vdec/parameters/hevc_b1_mpcgate) wait=$(cat /sys/module/meson_vdec/parameters/hevc_b1_wait_ms) p8a=$(cat /sys/module/meson_vdec/parameters/hevc_p8a_swait_ms) vendor=$(cat /sys/module/meson_vdec/parameters/hevc_vendor_mc)"
dmesg -C
timeout -s KILL 45 gst-launch-1.0 -q filesrc location=/tmp/hevc_orig.h265 ! h265parse ! v4l2h265dec ! fakesink sync=false > /tmp/b1-gst.log 2>&1
RC=$?
OUT=$(dmesg | grep -c 'done, ts'); OUT=${OUT:-0}
VD=$(dmesg | grep -c 'vendor done'); VD=${VD:-0}
DPB=$(dmesg | grep -c 'frame created'); DPB=${DPB:-0}
FB=$(dmesg | grep -c 'P8a FALLBACK'); FB=${FB:-0}
DEF=$(dmesg | grep -c 'hevc-b1: mpc'); DEF=${DEF:-0}
EXK=$(dmesg | grep -c 'hevc-b1: EXIT'); EXK=${EXK:-0}
TOK=$(dmesg | grep -c 'hevc-b1: TIMEOUT'); TOK=${TOK:-0}
echo "RESULT rc=$RC outputs=$OUT vdone=$VD dpb=$DPB fb=$FB defers=$DEF exitk=$EXK toutk=$TOK b1=$(cat /sys/module/meson_vdec/parameters/hevc_b1_mpcgate)"
echo "=== dmesg excerpt:"
dmesg | grep -E 'hevc-pre|hevc-b1|hevc-pswd|PARKED-ACK|search timeout|NOREF|BUFEMPTY|error|failed' | tail -25
echo "=== gst stderr:"
tail -15 /tmp/b1-gst.log 2>/dev/null
EOF

log() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }
wait_board() { local t=0 lim=${1:-300}; while [ $t -lt $lim ]; do timeout 15 $SSH $BOARD true 2>/dev/null && return 0; sleep 10; t=$((t+10)); done; return 1; }

N_ARM=${1:-2}
AGED_STREAK=0
log "=== b1-ab (rolls-per-boot) start board=$BOARD_ID rolls_per_arm=$N_ARM ko=$KO md5=$KO_MD5 stream=orig ==="
ROLL=0
for i in $(seq 1 "$N_ARM"); do
  for B1 in 1 0; do
    ROLL=$((ROLL+1))
    if ! wait_board 300; then
      log "roll $ROLL: board unreachable 300s — BOARD LOST, stop (power cycle?)"
      echo "ABORT board-lost before roll $ROLL" >> "$LOG"; exit 2
    fi
    BID=$(timeout 15 $SSH $BOARD 'cut -c1-8 /proc/sys/kernel/random/boot_id' 2>/dev/null | tr -d '\r')
    $SCP "$KO" $BOARD:/tmp/meson-vdec-live.ko \
      && $SCP "$STREAM" $BOARD:/tmp/hevc_orig.h265 \
      && $SCP "$BOARD_RUN" $BOARD:/tmp/hevc-run-b1.sh
    timeout 20 $SSH $BOARD "$SUDO chmod 0755 /tmp/hevc-run-b1.sh" 2>/dev/null
    RUN=$(timeout 200 $SSH $BOARD "$SUDO bash /tmp/hevc-run-b1.sh $B1 $KO_MD5 $STREAM_MD5 '$WD_GATE'" 2>/dev/null | tr -d '\r')
    # persist FULL per-roll evidence to host (tick-78 rule: never trust a death without its log)
    mkdir -p "$DIR/b1-evidence"
    EVID=$DIR/b1-evidence/b1-roll${ROLL}-b${B1}-boot${BID:-none}-$(date +%H%M%S).log
    printf '%s\n' "$RUN" > "$EVID"
    if ! echo "$RUN" | grep -q '^RESULT'; then
      if echo "$RUN" | grep -q 'LOAD:'; then
        log "AB roll=$ROLL b1=$B1 boot=$BID status=LOAD-FAIL :: $(echo "$RUN" | grep LOAD | tr '\n' ' ')"
        break 2
      elif timeout 15 $SSH $BOARD true 2>/dev/null; then
        log "AB roll=$ROLL b1=$B1 boot=$BID status=NO-RESULT-BOARD-ALIVE (harness glitch)"
      else
        log "AB roll=$ROLL b1=$B1 boot=$BID status=HUNG — CONCLUSIVE, waiting for watchdog recovery"
        wait_board 240 || { log "roll $ROLL: board LOST after hang — abort"; exit 2; }
      fi
    else
      RES=$(echo "$RUN" | grep '^RESULT')
      RL=$(echo "$RUN" | grep -o 'reload=[a-z]*' | head -1); RL=${RL:-reload=?}
      OUT=$(echo "$RES" | grep -o 'outputs=[0-9]*' | cut -d= -f2); OUT=${OUT:-0}
      RC=$(echo "$RES" | grep -o 'rc=[0-9]*' | cut -d= -f2); RC=${RC:-?}
      EXX=$(echo "$RES" | grep -o 'exitk=[0-9]*' | cut -d= -f2); EXX=${EXX:-0}
      TOX=$(echo "$RES" | grep -o 'toutk=[0-9]*' | cut -d= -f2); TOX=${TOX:-0}
      FBX=$(echo "$RES" | grep -o 'fb=[0-9]*' | cut -d= -f2); FBX=${FBX:-0}
      log "AB roll=$ROLL b1=$B1 boot=$BID status=SURVIVED $RL $RES"
      # arm-effect self-checks
      if [ "$B1" = "0" ] && [ "$((EXX + TOX))" -gt 0 ]; then log "  SELF-CHECK FAIL: baseline arm shows exitk=$EXX toutk=$TOX (param not in effect?)"; fi
      if [ "$B1" = "1" ] && [ "$FBX" -gt 0 ] && [ "$((EXX + TOX))" -ne "$FBX" ]; then log "  SELF-CHECK WARN: fb=$FBX but exitk+toutk=$((EXX + TOX)) — a FALLBACK bypassed the gate?"; fi
      if [ "$B1" = "1" ] && [ "$TOX" -gt 0 ] && [ "$EXX" = "0" ]; then log "  *** TIMEOUT-dominated: MCU never left the spin at the wall — re-serve waits on dead resource (Branch B1 hygiene-only) ***"; fi
      if [ "$OUT" -ge 150 ]; then log "SUCCESS 150/150 on b1=$B1 — stopping"; exit 0; fi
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
log "=== b1-ab done: $ROLL rolls (no per-roll reboots unless HUNG) ==="
