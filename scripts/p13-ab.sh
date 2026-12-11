#!/bin/bash
# P13 A/B ladder (tick 85): vendor session-start & search-arm alignment.
# docs/p13-session-start-delta.md: vendor arms the NAL search engine ONCE per
# session (DEC_STATUS=0xff at run() + NAL_SEARCH_CTL=0xc) and disarms the skip
# engine (0x2) at the first validated picture. Our hybrid never did — so P8a's
# AUTONOMOUS=0 was confounded. P13a = bit0 (CTL 0xc + preroll 0xff arm),
# P13b = bit1 (CTL 0x2 disarm at first accepted slice-type parse-done).
# bit2 reserved: the reactive P8a wait is already live in the fixed config
# (p8a=100), so the AUTONOMOUS counter is the discriminator on every arm.
# ROLLS-PER-BOOT discipline (h10/h11 model): rmmod/insmod per roll; sysfs flip
# of hevc_p13_search (0644) when the module ref is held by a KILL-zombie.
# Arms: p13=1, p13=3, p13=0 (baseline) alternating; config p4=0 p5=1 p8a=100
# h11=0 h10=0 FIXED (one variable per roll).
# Stream: ORIGINAL hevc_1080p30.h265.
# Verdict space (spec §3):
#   - any p13 arm shows AUTONOMOUS>0 => blob_12 DOES chain decode->search when
#     armed vendor-style; P8a verdict formally reversed; host 4-kick sites
#     become the removal target.
#   - AUTONOMOUS=0 everywhere with ff-arm logged => reactive chaining genuinely
#     absent in this blob; P8a stands on sound evidence.
#   - outputs band shift on p13=1/3 either way => session-start matters alone.
# Usage: p13-ab.sh [rolls_per_arm] [board]   (default 2 rolls/arm, board 178)
#   board: 178 = qvy@192.168.1.178 p295 crash-lottery (deploy_key, sudo 'q')
#          104 = qvy@192.168.1.104 wall panel (sudo 'q', gate=hevc-wd) — ONLY
#          after .178 proves the arm survives (doctrine: untested ko paths never
#          touch the soak lab first).
set -u
BOARD_ID=${2:-178}
DIR=/home/qvy/hevc-unattended
KO=$DIR/ko/p13b-cad05477b3de048350530285d95c8519-meson-vdec.ko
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
  *) echo "p13-ab: only boards 104/178 sanctioned (.136/.197 VDEC-fault)"; exit 1 ;;
esac
SSH="ssh -o ConnectTimeout=8 -o BatchMode=yes -o StrictHostKeyChecking=accept-new $KEYOPT"
SCP="scp -q -o ConnectTimeout=8 -o BatchMode=yes $KEYOPT"
LOG=$DIR/p13-ab${BOARD_ID}.log
STREAM=/home/qvy/Code/meson-vdec-hevc/testdata/hevc_1080p30.h265
STREAM_MD5=320bacb16d663e0f322eb6467f6996e0

[ -f "$KO" ] || { echo "ABORT: ko not pinned: $KO"; exit 1; }
[ -f "$KO.md5" ] || { echo "ABORT: missing md5 sidecar $KO.md5"; exit 1; }
KO_MD5=$(awk '{print $1}' "$KO.md5")
EXPECT_MD5=$(md5sum "$KO" | awk '{print $1}')
[ "$EXPECT_MD5" = "$KO_MD5" ] || { echo "ABORT: host ko md5 $EXPECT_MD5 != sidecar $KO_MD5"; exit 1; }
EXPECT_SMD5=$(md5sum "$STREAM" | awk '{print $1}')
[ "$EXPECT_SMD5" = "$STREAM_MD5" ] || { echo "ABORT: host stream md5 $EXPECT_SMD5 != $STREAM_MD5"; exit 1; }

# board-side per-roll runner. $1=p13 val, $2=ko md5, $3=stream md5, $4=wd gate cmd.
BOARD_RUN=$(mktemp /tmp/hevc-run-p13.XXXXXX.sh)
cat > "$BOARD_RUN" <<'EOF'
#!/bin/bash
P13=$1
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
  insmod /tmp/meson-vdec-live.ko hevc_vendor_mc=1 hevc_pswd_ms=100 hevc_p4_starve=0 hevc_p5_nib6=1 hevc_p8a_swait_ms=100 hevc_h11_skip=0 hevc_h10_sticky=0 hevc_p13_search=$P13 || { echo "LOAD: insmod failed rc=$?"; dmesg | tail -5; exit 1; }
else
  # module ref held (zombie teardown) — flip the arm via sysfs instead
  echo $P13 > /sys/module/meson_vdec/parameters/hevc_p13_search 2>/dev/null || { echo "LOAD: rmmod busy AND sysfs toggle failed"; exit 1; }
  RELOAD=sysfs
fi
echo 0 > /sys/module/meson_vdec/parameters/hevc_feed_cap 2>/dev/null
mountpoint -q /sys/kernel/debug || mount -t debugfs none /sys/kernel/debug 2>/dev/null
echo "file vdec_helpers.c +p" > /sys/kernel/debug/dynamic_debug/control 2>/dev/null
echo "LOAD: dyndbg $(grep -m1 'Buffer %u done' /sys/kernel/debug/dynamic_debug/control 2>/dev/null | grep -oE '=[[:alnum:]_]*p' || echo MISSING)"
echo "LOAD: OK reload=$RELOAD p13=$(cat /sys/module/meson_vdec/parameters/hevc_p13_search) h10=$(cat /sys/module/meson_vdec/parameters/hevc_h10_sticky) h11=$(cat /sys/module/meson_vdec/parameters/hevc_h11_skip) p4=$(cat /sys/module/meson_vdec/parameters/hevc_p4_starve) vendor=$(cat /sys/module/meson_vdec/parameters/hevc_vendor_mc)"
dmesg -C
timeout -s KILL 45 gst-launch-1.0 -q filesrc location=/tmp/hevc_orig.h265 ! h265parse ! v4l2h265dec ! fakesink sync=false > /tmp/p13-gst.log 2>&1
RC=$?
OUT=$(dmesg | grep -c 'done, ts'); OUT=${OUT:-0}
VD=$(dmesg | grep -c 'vendor done'); VD=${VD:-0}
DPB=$(dmesg | grep -c 'frame created'); DPB=${DPB:-0}
AUT=$(dmesg | grep -c 'P8a AUTONOMOUS'); AUT=${AUT:-0}
FB=$(dmesg | grep -c 'P8a FALLBACK'); FB=${FB:-0}
FFA=$(dmesg | grep -c 'ff-arm'); FFA=${FFA:-0}
DIS=$(dmesg | grep -c 'hevc-p13: skip engine disarmed'); DIS=${DIS:-0}
echo "RESULT rc=$RC outputs=$OUT vdone=$VD dpb=$DPB aut=$AUT fb=$FB ffarm=$FFA dis=$DIS p13=$(cat /sys/module/meson_vdec/parameters/hevc_p13_search)"
echo "=== dmesg excerpt:"
dmesg | grep -E 'hevc-pre|hevc-p13|hevc-pswd|PARKED-ACK|search timeout|NOREF|BUFEMPTY|error|failed' | tail -25
echo "=== gst stderr:"
tail -15 /tmp/p13-gst.log 2>/dev/null
EOF

log() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }
wait_board() { local t=0 lim=${1:-300}; while [ $t -lt $lim ]; do timeout 15 $SSH $BOARD true 2>/dev/null && return 0; sleep 10; t=$((t+10)); done; return 1; }

N_ARM=${1:-2}
AGED_STREAK=0
log "=== p13-ab (rolls-per-boot) start board=$BOARD_ID rolls_per_arm=$N_ARM ko=$KO md5=$KO_MD5 stream=orig ==="
ROLL=0
for i in $(seq 1 "$N_ARM"); do
  for P13 in 1 3 0; do
    ROLL=$((ROLL+1))
    if ! wait_board 300; then
      log "roll $ROLL: board unreachable 300s — BOARD LOST, stop (power cycle?)"
      echo "ABORT board-lost before roll $ROLL" >> "$LOG"; exit 2
    fi
    BID=$(timeout 15 $SSH $BOARD 'cut -c1-8 /proc/sys/kernel/random/boot_id' 2>/dev/null | tr -d '\r')
    $SCP "$KO" $BOARD:/tmp/meson-vdec-live.ko \
      && $SCP "$STREAM" $BOARD:/tmp/hevc_orig.h265 \
      && $SCP "$BOARD_RUN" $BOARD:/tmp/hevc-run-p13.sh
    timeout 20 $SSH $BOARD "$SUDO chmod 0755 /tmp/hevc-run-p13.sh" 2>/dev/null
    RUN=$(timeout 200 $SSH $BOARD "$SUDO bash /tmp/hevc-run-p13.sh $P13 $KO_MD5 $STREAM_MD5 '$WD_GATE'" 2>/dev/null | tr -d '\r')
    # persist FULL per-roll evidence to host (tick-78 rule: never trust a death without its log)
    EVID=$DIR/p13-evidence/p13-roll${ROLL}-p${P13}-boot${BID:-none}-$(date +%H%M%S).log
    mkdir -p "$DIR/p13-evidence"
    printf '%s\n' "$RUN" > "$EVID"
    if ! echo "$RUN" | grep -q '^RESULT'; then
      if echo "$RUN" | grep -q 'LOAD:'; then
        log "AB roll=$ROLL p13=$P13 boot=$BID status=LOAD-FAIL :: $(echo "$RUN" | grep LOAD | tr '\n' ' ')"
        break 2
      elif timeout 15 $SSH $BOARD true 2>/dev/null; then
        log "AB roll=$ROLL p13=$P13 boot=$BID status=NO-RESULT-BOARD-ALIVE (harness glitch)"
      else
        log "AB roll=$ROLL p13=$P13 boot=$BID status=HUNG — CONCLUSIVE, waiting for watchdog recovery"
        wait_board 240 || { log "roll $ROLL: board LOST after hang — abort"; exit 2; }
      fi
    else
      RES=$(echo "$RUN" | grep '^RESULT')
      RL=$(echo "$RUN" | grep -o 'reload=[a-z]*' | head -1); RL=${RL:-reload=?}
      OUT=$(echo "$RES" | grep -o 'outputs=[0-9]*' | cut -d= -f2); OUT=${OUT:-0}
      RC=$(echo "$RES" | grep -o 'rc=[0-9]*' | cut -d= -f2); RC=${RC:-?}
      AUTX=$(echo "$RES" | grep -o 'aut=[0-9]*' | cut -d= -f2); AUTX=${AUTX:-0}
      FFAX=$(echo "$RES" | grep -o 'ffarm=[0-9]*' | cut -d= -f2); FFAX=${FFAX:-0}
      DISX=$(echo "$RES" | grep -o 'dis=[0-9]*' | cut -d= -f2); DISX=${DISX:-0}
      log "AB roll=$ROLL p13=$P13 boot=$BID status=SURVIVED $RL $RES"
      # arm-effect self-checks
      if [ "$P13" = "0" ] && [ "$((FFAX + DISX))" -gt 0 ]; then log "  SELF-CHECK FAIL: baseline arm shows ffarm=$FFAX dis=$DISX (param not in effect?)"; fi
      if [ "$((P13 & 1))" = "1" ] && [ "$FFAX" = "0" ]; then log "  NOTE: ff-arm never logged on p13=$P13 — first event arrived before the +100 ms preroll poll (inconclusive arm-effect)"; fi
      if [ "$((P13 & 2))" = "2" ] && [ "$OUT" -gt 0 ] && [ "$DISX" = "0" ]; then log "  SELF-CHECK FAIL: disarm arm has outputs=$OUT but dis=0 (no slice-type event accepted? check nal types in hevc-ev lines)"; fi
      if [ "$AUTX" -gt 0 ]; then log "  *** AUTONOMOUS>0 on p13=$P13 — blob_12 chains decode->search when armed vendor-style (P8a verdict REVERSED) ***"; fi
      if [ "$OUT" -ge 150 ]; then log "SUCCESS 150/150 on p13=$P13 — stopping"; exit 0; fi
      if [ "$RC" = "1" ] && [ "$OUT" -le 2 ]; then
        if [ "$AGED_STREAK" -lt 1 ]; then
          AGED_STREAK=1
          log "roll $ROLL: rc=1 outputs=$OUT — settle 30 s + SAME-BOOT retry (NO reboot: tick-78 rule — warm reboots keep losing .178; kill-poison clears in ~10 s)"
          sleep 30
          ROLL=$((ROLL-1))
          continue
        fi
        log "roll $ROLL: rc=1 outputs=$OUT AGAIN after same-boot retry — REAL DEATH (arm-effect or boot lottery; see $EVID) — continuing sequence"
      fi
      AGED_STREAK=0
    fi
    sleep 15   # kill-poison settle between rolls (tick-71: KILLed run poisons next ~10 s)
  done
done
rm -f "$BOARD_RUN"
log "=== p13-ab done: $ROLL rolls (no per-roll reboots unless HUNG) ==="
