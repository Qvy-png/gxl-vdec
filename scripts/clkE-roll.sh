#!/bin/bash
# roll D: live ko 5dd42fea with p8a_swait=0 (P8a disabled), pswd=100, p9=0
cd /root 2>/dev/null
if lsmod | grep -q '^meson_vdec'; then
  rmmod meson_vdec || { echo "RMMOD-FAIL (poisoned boot — roll invalid)"; exit 1; }
  sleep 1
fi
insmod /tmp/meson-vdec-live.ko hevc_vendor_mc=1 hevc_pswd_ms=0 hevc_p8a_swait_ms=0 || { echo "INSMOD-FAIL"; exit 1; }
echo "MOD: $(lsmod | grep -c '^meson_vdec') swait=$(cat /sys/module/meson_vdec/parameters/hevc_p8a_swait_ms 2>/dev/null) p9=$(cat /sys/module/meson_vdec/parameters/hevc_p9_rd 2>/dev/null) vendor=$(cat /sys/module/meson_vdec/parameters/hevc_vendor_mc 2>/dev/null) pswd=$(cat /sys/module/meson_vdec/parameters/hevc_pswd_ms 2>/dev/null)"
echo 0 > /sys/module/meson_vdec/parameters/hevc_feed_cap 2>/dev/null
dmesg -C
timeout -s KILL 120 gst-launch-1.0 -q filesrc location=/root/hevc_1080p30.h265 ! h265parse ! v4l2h265dec ! fakesink sync=false >/dev/null 2>&1
RC=$?
dmesg > /home/qvy/hevc-runs/clkE1.log
L=/home/qvy/hevc-runs/clkE1.log
echo "RESULT rid=clkE1 boot=$(cut -c1-8 /proc/sys/kernel/random/boot_id) rc=$RC outputs=$(grep -c 'done, ts' $L) vdone=$(grep -ci 'vendor done' $L) dpb=$(grep -c 'DPB: +poc' $L) aborts=$(grep -c Aborting $L)"
