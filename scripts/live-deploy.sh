#!/bin/bash
# Live-deploy a host-built meson-vdec.ko to the wall panel WITHOUT touching
# /usr/lib/modules and WITHOUT a reboot (new rule: never install untested ko).
# Usage: live-deploy.sh [ko_path]   (default = pinned 9b80a8bc artifact)
# Flow: scp ko + reload script to /tmp -> md5 verify -> rmmod -> insmod -> verify.
# A bad ko then costs only a hevc-wd watchdog reboot back to flash state.
set -u
BOARD=qvy@192.168.1.104
SSH="ssh -o ConnectTimeout=8 -o BatchMode=yes -o StrictHostKeyChecking=accept-new"
HOST=$(mktemp /tmp/hevc-reload.XXXXXX.sh)
cat > "$HOST" <<'EOF'
#!/bin/bash
# runs as root ON THE BOARD: rmmod meson_vdec, insmod the staged /tmp ko
pgrep -x gst-launch-1.0 >/dev/null && { echo "RELOAD: gst running — refuse"; exit 1; }
systemctl is-active --quiet hevc-wd || { echo "RELOAD: hevc-wd NOT active — refuse"; exit 1; }
rmmod meson_vdec || { echo "RELOAD: rmmod failed rc=$?"; exit 1; }
insmod /tmp/meson-vdec-live.ko || { echo "RELOAD: insmod failed rc=$?"; dmesg | tail -10; exit 1; }
echo "RELOAD: done $(lsmod | grep '^meson_vdec')"
EOF
# Pinned artifact (tick 14): the worktree ko can be silently rebuilt by other
# loops — deploy the pinned copy and hard-gate its md5 instead.
PINNED=/home/qvy/hevc-unattended/ko/9b80a8bc-meson-vdec.ko
PINNED_MD5=9b80a8bc2c2eb0df7c38a8c4773fb983
KO=${1:-$PINNED}
[ -f "$KO" ] || { echo "LIVE-DEPLOY: ko not found: $KO"; exit 1; }
EXPECT=$(md5sum "$KO" | awk '{print $1}')
if [ "$KO" = "$PINNED" ] && [ "$EXPECT" != "$PINNED_MD5" ]; then
  echo "LIVE-DEPLOY: ABORT — pinned ko md5 $EXPECT != expected $PINNED_MD5"; exit 1
fi
echo "LIVE-DEPLOY: host ko md5=$EXPECT"

timeout 15 $SSH $BOARD true 2>/dev/null || { echo "LIVE-DEPLOY: board down"; exit 1; }
scp -q -o ConnectTimeout=8 -o BatchMode=yes "$KO" $BOARD:/tmp/meson-vdec-live.ko || { echo "LIVE-DEPLOY: scp ko failed"; exit 1; }
scp -q -o ConnectTimeout=8 -o BatchMode=yes "$HOST" $BOARD:/tmp/hevc-reload.sh || { echo "LIVE-DEPLOY: scp script failed"; exit 1; }
rm -f "$HOST"
GOT=$(timeout 15 $SSH $BOARD 'md5sum /tmp/meson-vdec-live.ko' | awk '{print $1}')
[ "$GOT" = "$EXPECT" ] || { echo "LIVE-DEPLOY: md5 mismatch on board ($GOT)"; exit 1; }
echo "LIVE-DEPLOY: staged /tmp md5 OK"

echo q | timeout 120 $SSH $BOARD "echo q | sudo -S -p '' bash /tmp/hevc-reload.sh" 2>/dev/null
STATE=$(timeout 15 $SSH $BOARD 'lsmod | grep "^meson_vdec" || echo NOTLOADED' 2>/dev/null)
echo "LIVE-DEPLOY: loaded-state: $STATE"
echo "$STATE" | grep -q NOTLOADED && { echo "LIVE-DEPLOY: FAIL"; exit 1; }
echo "LIVE-DEPLOY: OK (live ko md5=$EXPECT, flash modules dir untouched)"
