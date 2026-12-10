#!/bin/bash
# H13 step-code capture session — v2 ordering (tick 80 lesson).
# CRITICAL: hevc-assist register reads are ONLY safe while a decode session
# holds the VDEC block powered. A read while idle/clock-gated SILENTLY
# HARD-HUNG .104 (no pstore). So: start the roll FIRST, insmod the poller
# 3 s in with duration ending BEFORE the gst KILL, rmmod while session alive.
# Usage: h13-session.sh <board-ssh> <ko-dir-on-board>   (run from fatbird)
# Board must be aml-4 (.178, UART-recoverable) — NOT .104 (production).
set -u
SSH_BASE=${1:?"ssh target e.g. qvy@192.168.1.178"}
SSH="ssh -o ConnectTimeout=8 -o BatchMode=yes -i /home/qvy/Code/gxl-venc/deploy_key $SSH_BASE"
POLLER_MD5=83f866be94aae67881ceb30ae5edadb3
ROLL_S=50; POLL_DELAY=3; POLL_DUR_MS=40000

timeout 12 $SSH true || { echo "H13: board unreachable"; exit 1; }
BID=$(timeout 10 $SSH 'cut -c1-8 /proc/sys/kernel/random/boot_id')
echo "H13: boot=$BID"
timeout 20 scp -q -i /home/qvy/Code/gxl-venc/deploy_key ~/hevc-unattended/ko/h13poll-v2.ko "$SSH_BASE:/tmp/h13poll.ko" || { echo "H13: scp poller failed"; exit 1; }
timeout 20 scp -q -i /home/qvy/Code/gxl-venc/deploy_key ~/hevc-unattended/ko/p4off-5663e867-meson-vdec.ko "$SSH_BASE:/tmp/meson-vdec-live.ko" || { echo "H13: scp ko failed"; exit 1; }

timeout 15 $SSH 'cat > /tmp/h13-run.sh' <<'REMOTE'
#!/bin/bash
set -u
md5sum /tmp/h13poll.ko | grep -q 83f866be94aae67881ceb30ae5edadb3 || { echo "H13: poller md5 mismatch"; exit 1; }
md5sum /tmp/meson-vdec-live.ko | grep -q 5663e8675c54129e5f90781bfb871f67 || { echo "H13: p4off md5 mismatch"; exit 1; }
pgrep -x gst-launch-1.0 >/dev/null && { echo "H13: gst already running — refuse"; exit 1; }
rmmod meson_vdec 2>/dev/null
insmod /tmp/meson-vdec-live.ko hevc_vendor_mc=1 hevc_pswd_ms=100 || { echo "H13: insmod p4off failed"; exit 1; }
echo "file vdec_helpers.c +p" > /sys/kernel/debug/dynamic_debug/control 2>/dev/null
dmesg -C
# roll in background; poller INSIDE the live-session window only
timeout -s KILL 50 gst-launch-1.0 -q filesrc location=/root/hevc_1080p30.h265 ! h265parse ! v4l2h265dec ! fakesink sync=false >/tmp/h13.gst.log 2>&1 &
GPID=$!
sleep 3
insmod /tmp/h13poll.ko duration_ms=40000 interval_us=2000 delay_ms=0 || { echo "H13: insmod poller failed (session may be dead already)"; exit 1; }
wait $GPID; RC=$?
rmmod h13poll 2>/dev/null
dmesg > /tmp/h13-evidence.log
echo "H13: RESULT rc=$RC outputs=$(grep -c 'done, ts' /tmp/h13-evidence.log) vdone=$(grep -ci 'vendor done' /tmp/h13-evidence.log) dpb=$(grep -c 'DPB: +poc' /tmp/h13-evidence.log) samples=$(grep -oP 'SUMMARY samples=\K[0-9]+' /tmp/h13-evidence.log) step_samples=$(grep -oP 'step_samples=\K[0-9]+' /tmp/h13-evidence.log) changes=$(grep -oP 'changes=\K[0-9]+' /tmp/h13-evidence.log) histbuckets=$(grep -oP 'HIST buckets=\K[0-9]+' /tmp/h13-evidence.log)"
grep -E "h13: (START|SUMMARY|HIST)" /tmp/h13-evidence.log
grep "h13: STEP" /tmp/h13-evidence.log | head -25
REMOTE
timeout 15 $SSH 'md5sum /tmp/h13-run.sh'
timeout 120 $SSH 'echo q | sudo -S bash /tmp/h13-run.sh 2>&1' | grep -v password
echo "H13: fetch evidence:"; timeout 20 scp -q -i /home/qvy/Code/gxl-venc/deploy_key "$SSH_BASE:/tmp/h13-evidence.log" ~/hevc-unattended/h11-evidence/h13-evidence-boot${BID}-$(date +%H%M%S).log && echo "H13: evidence saved"
