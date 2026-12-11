#!/bin/bash
# R0b-3 / H1 — chewitt stateless meson-amvdec probe (pre-coded tick 116, board-ready).
# Hypothesis (RE-ROADMAP H1, TOP PRIORITY): his stateless request-endpoint model
# (park 0x0a / resume 0xff, no MCPU IRQ dance) does NOT hit our parser-core freeze.
# PASS = outputs > 100 on the 150-frame clip (vs our stateful wall at 31-70).
#
# Usage: r0b3-h1.sh [board]   — ONLY 178 sanctioned (crash-lottery doctrine; the ko
# binds the same DT node as meson-vdec, so it must never run alongside it).
#
# Deploy recipe per RE-ROADMAP R0b-2 (NO modules-dir install — of_match alias
# amlogic,gxl-vdec would auto-load-race meson-vdec):
#   stop players -> rmmod meson_vdec -> insmod /tmp/meson-amvdec.ko -> decode ->
#   rmmod meson-amvdec -> modprobe meson_vdec (restore; watcher chain depends on it).
#
# HOST-SIDE FINDINGS THIS TICK BAKED INTO PREFLIGHTS:
#  (1) gst v4l2codecs plugin registers v4l2sl* factories ONLY at plugin-init when a
#      /dev/media* exists (debug: "Found no media devices", 0 features). The media
#      node appears only after insmod => element preflight runs POST-insmod and
#      force-rebuilds the root gst registry if the factory is still absent.
#  (2) board /lib/firmware/meson/vdec/gxl_hevc.bin is VENDOR blob_12 (7add9348,
#      staged for our vendor_mc work); his driver expects the MAINLINE GOLDEN
#      (3a18630b, host: ~/Code/meson-firmware). Served via firmware_class.path
#      override — /lib/firmware is NEVER touched, path reset at teardown.
#  (3) POLICY FLAG (R0b-2): amvdec_hevc.c:420/602 clk_set_rate(vdec_hevc/f, 666 MHz)
#      — clk_summary captured before/after insmod and diffed (surface to user).
#  (4) poison-boot blocklist: bcbff6f8/a688df68 (fake-RPM poison survives AO sleep,
#      tick 96 — a roll there confounds the H1 verdict). Fresh post-cycle boot only.
set -u
BOARD_ID=${1:-178}
DIR=/home/qvy/hevc-unattended
KO=/home/qvy/Code/meson-vdec-hevc/artifacts/meson-amvdec.ko
KO_MD5=a31f64a933f0e44f84218a6a10f5b911
STREAM=/home/qvy/Code/meson-vdec-hevc/testdata/hevc_1080p30.h265
STREAM_MD5=320bacb16d663e0f322eb6467f6996e0
FW_GOLDEN=/home/qvy/Code/meson-firmware/meson/vdec/gxl_hevc.bin
FW_GOLDEN_MD5=3a18630bb2b614dba18084020de3415b
POISON_BOOTS="bcbff6f8 a688df68"

case "$BOARD_ID" in
  178)
    BOARD=qvy@192.168.1.178
    KEYOPT="-i /home/qvy/Code/gxl-venc/deploy_key"
    WD_GATE="systemctl show -p RuntimeWatchdogUSec --value | grep -q min || systemctl is-active --quiet hevc-wd"
    ;;
  *) echo "r0b3-h1: only board 178 sanctioned (stateful ko co-existence hazard)"; exit 1 ;;
esac
SSH="ssh -o ConnectTimeout=8 -o BatchMode=yes -o StrictHostKeyChecking=accept-new $KEYOPT"
SCP="scp -q -o ConnectTimeout=8 -o BatchMode=yes $KEYOPT"
SUDO="echo q | sudo -S -p ''"
LOG=$DIR/r0b3-h1.log
mkdir -p "$DIR"

# ---- host gates ----
[ -f "$KO" ] || { echo "ABORT: ko artifact missing: $KO"; exit 1; }
[ "$(md5sum "$KO" | awk '{print $1}')" = "$KO_MD5" ] || { echo "ABORT: host ko md5 mismatch"; exit 1; }
[ "$(md5sum "$STREAM" | awk '{print $1}')" = "$STREAM_MD5" ] || { echo "ABORT: host stream md5 mismatch"; exit 1; }
[ "$(md5sum "$FW_GOLDEN" | awk '{print $1}')" = "$FW_GOLDEN_MD5" ] || { echo "ABORT: host golden fw md5 mismatch"; exit 1; }

# ---- board-side runner (staged to /tmp, run as root) ----
BOARD_RUN=$(mktemp /tmp/hevc-run-r0b3.XXXXXX.sh)
cat > "$BOARD_RUN" <<'EOF'
#!/bin/bash
KOMD5=$1; SMD5=$2; FWD5=$3
bash -c "$4" || { echo "LOAD: no watchdog holder — refuse"; exit 1; }
BOOT=$(cut -c1-8 /proc/sys/kernel/random/boot_id)
for p in $POISON; do [ "$BOOT" = "$p" ] && { echo "LOAD: poison boot $BOOT — refuse (power cycle owed)"; exit 1; }; done
md5sum /tmp/meson-amvdec.ko | grep -q "$KOMD5" || { echo "LOAD: amvdec ko md5 mismatch"; exit 1; }
md5sum /tmp/hevc_1080p30.h265 | grep -q "$SMD5" || { echo "LOAD: stream md5 mismatch"; exit 1; }
md5sum /tmp/gxl_hevc_golden.bin | grep -q "$FWD5" || { echo "LOAD: golden fw md5 mismatch"; exit 1; }
pgrep -x gst-launch-1.0 >/dev/null && { echo "LOAD: gst running — refuse"; exit 1; }
lsmod | grep -q '^meson_vdec ' || { echo "LOAD: meson_vdec not loaded — unexpected state, refuse"; exit 1; }
mountpoint -q /sys/kernel/debug || mount -t debugfs none /sys/kernel/debug 2>/dev/null
rmmod meson_vdec || { echo "LOAD: rmmod meson_vdec failed (zombie ref?) — retry later"; exit 1; }
grep -E 'vdec|hevc|vpu' /sys/kernel/debug/clk/clk_summary > /tmp/h1-clk-before.txt 2>/dev/null
insmod /tmp/meson-amvdec.ko || { echo "LOAD: insmod meson-amvdec failed rc=$?"; modprobe meson_vdec; dmesg | tail -5; exit 1; }
sleep 1
grep -E 'vdec|hevc|vpu' /sys/kernel/debug/clk/clk_summary > /tmp/h1-clk-after.txt 2>/dev/null
echo "CLKDIFF: $(diff /tmp/h1-clk-before.txt /tmp/h1-clk-after.txt | grep -E '^[<>]' | tr '\n' ';' || echo none)"
# firmware override: serve mainline golden WITHOUT touching /lib/firmware
mkdir -p /tmp/h1fw/meson/vdec && cp /tmp/gxl_hevc_golden.bin /tmp/h1fw/meson/vdec/gxl_hevc.bin
echo /tmp/h1fw > /sys/module/firmware_class/parameters/path || { echo "LOAD: fw path override failed"; }
echo "file amvdec_helpers.c +p" > /sys/kernel/debug/dynamic_debug/control 2>/dev/null
echo "LOAD: dyndbg $(grep -m1 'done, ts' /sys/kernel/debug/dynamic_debug/control 2>/dev/null | grep -oE '=[[:alnum:]_]*p' || echo MISSING)"
# gst element preflight POST-insmod (media node now exists); rebuild registry if stale
if ! gst-inspect-1.0 v4l2slh265dec >/dev/null 2>&1; then
  rm -f /root/.cache/gstreamer-1.0/registry.bin 2>/dev/null
  gst-inspect-1.0 >/dev/null 2>&1
fi
gst-inspect-1.0 v4l2slh265dec >/dev/null 2>&1 || { echo "RESULT rc=99 outputs=0 verdict=SKIP-ELEMENT"; rmmod meson-amvdec; modprobe meson_vdec; echo "" > /sys/module/firmware_class/parameters/path; exit 0; }
echo "LOAD: OK boot=$BOOT media=$(ls /dev/media* 2>/dev/null | tr '\n' ' ')"
dmesg -C
timeout -s KILL 60 gst-launch-1.0 -q filesrc location=/tmp/hevc_1080p30.h265 ! h265parse ! v4l2slh265dec ! fakesink sync=false > /tmp/h1-gst.log 2>&1
RC=$?
OUT=$(dmesg | grep -c 'done, ts'); OUT=${OUT:-0}
if [ "$OUT" -gt 100 ]; then V=PASS; elif [ "$OUT" -gt 0 ]; then V=PARTIAL; else V=ZERO; fi
echo "RESULT rc=$RC outputs=$OUT verdict=$V"
tail -8 /tmp/h1-gst.log
dmesg | grep -iE 'amvdec|hevc|error|timeout' | tail -20
# teardown: restore stateful driver + clean fw override
pkill -x gst-launch-1.0 2>/dev/null; sleep 2
rmmod meson-amvdec || echo "TEARDOWN: rmmod meson-amvdec failed (manual check!)"
echo "" > /sys/module/firmware_class/parameters/path
modprobe meson_vdec
lsmod | grep -q '^meson_vdec ' && echo "TEARDOWN: meson_vdec restored" || echo "TEARDOWN: meson_vdec MISSING — reload before watcher chain!"
EOF
trap 'rm -f "$BOARD_RUN"' EXIT

log() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }

BID=$(timeout 15 $SSH $BOARD 'cut -c1-8 /proc/sys/kernel/random/boot_id' 2>/dev/null | tr -d '\r')
[ -n "$BID" ] || { log "ABORT: .178 unreachable"; exit 2; }
for p in $POISON_BOOTS; do
  [ "$BID" = "$p" ] && { log "ABORT: .178 on poison boot $BID — power cycle owed (ask #16)"; exit 1; }
done
log "=== r0b3-h1 start board=.178 boot=$BID ko=$KO_MD5 stream=$STREAM_MD5 fw=golden:$FW_GOLDEN_MD5 ==="

$SCP "$KO" $BOARD:/tmp/meson-amvdec.ko \
  && $SCP "$STREAM" $BOARD:/tmp/hevc_1080p30.h265 \
  && $SCP "$FW_GOLDEN" $BOARD:/tmp/gxl_hevc_golden.bin \
  && $SCP "$BOARD_RUN" $BOARD:/tmp/h1-run.sh || { log "ABORT: staging failed"; exit 2; }
timeout 20 $SSH $BOARD "$SUDO chmod 0755 /tmp/h1-run.sh" 2>/dev/null
RUN=$(timeout 200 $SSH $BOARD "$SUDO env POISON=\"$POISON_BOOTS\" bash /tmp/h1-run.sh $KO_MD5 $STREAM_MD5 $FW_GOLDEN_MD5 '$WD_GATE'" 2>/dev/null | tr -d '\r')
echo "$RUN" >> "$LOG"
if echo "$RUN" | grep -q '^RESULT'; then
  log "H1 $(echo "$RUN" | grep '^RESULT')"
else
  log "H1 roll inconclusive (no RESULT line) — board event? rc tail: $(echo "$RUN" | tail -2)"
  exit 2
fi
log "=== r0b3-h1 done (full output: $LOG) ==="
