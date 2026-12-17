#!/usr/bin/env bash
# PX — pixel-correctness validation of the known-best build (p4off-5663e867).
# BOARD: board-D-wifi (board-D) ONLY — board-A is OFF-LIMITS for dumps until the entry-130
# hang is explained (production panel, no serial tap). Hard IP guard below.
#
# Recipe (ROADMAP PX item, entry-130 hardened):
#   - CAP VIA TRUNCATED INPUT: head -c 250000 of the stream (~12 frames).
#     gst filesink/identity have NO num-buffers on this build (entry-130 lesson:
#     verify the cap mechanism EXISTS before the run).
#   - HW decode -> NV12 dump on tmpfs, scp back to workstation.
#   - DEPTH CHECK before PSNR (skill §4): last nonzero luma row must reach 1080
#     on every HW frame — a partial frame fakes a plausible low PSNR.
#   - SW reference = workstation ffmpeg 9.0.1 on the SAME truncated file.
#   - insmod config = the validated ladder baseline (same as h10-ab line 71
#     minus h10/h11 arms): vendor_mc=1 pswd=100 p4=0 p5=1 p8a=100.
#
# Usage: px-check.sh [user@host]   (default root@board-D-wifi)
# Machine-readable tail line:
#   PX boot=<id> hw_frames=N sw_frames=M depth=OK|BAD psnr=XX.X verdict=...
set -u

BOARD=${1:-root@board-D-wifi}
case "$BOARD" in
  *board-D-wifi*) ;;
  *) echo "PX: refuses non-board-D-wifi board ($BOARD) — doctrine entry-130"; exit 1 ;;
esac

KEY="$HOME/Code/gxl-venc/deploy_key"
SSH="ssh -i $KEY -o ConnectTimeout=6 -o StrictHostKeyChecking=accept-new $BOARD"
KO="$HOME/hevc-unattended/ko/p4off-5663e867-meson-vdec.ko"
KO_MD5=5663e8675c54129e5f90781bfb871f67
STREAM="$HOME/Code/meson-vdec-hevc/testdata/hevc_1080p30.h265"
STREAM_MD5=320bacb16d663e0f322eb6467f6996e0
FFBIN="$HOME/.my-assistant/tools/ffmpeg-9.0.1-linux-x64/bin"
OUT="$HOME/hevc-runs/px"
TRUNC=250000
FRAMESIZE=$((1920*1080*3/2))

die() { echo "PX: $*" >&2; exit 1; }

# --- host-side artifact gates -----------------------------------------------
[ -f "$KO" ] || die "pinned ko missing: $KO"
[ "$(md5sum "$KO" | awk '{print $1}')" = "$KO_MD5" ] || die "ko md5 mismatch vs $KO_MD5"
[ -f "$STREAM" ] || die "stream missing: $STREAM"
[ "$(md5sum "$STREAM" | awk '{print $1}')" = "$STREAM_MD5" ] || die "stream md5 mismatch"
mkdir -p "$OUT"

# --- board identity + state gates --------------------------------------------
HN=$(timeout 12 $SSH 'hostname' 2>/dev/null | tr -d '\r') || die "board unreachable"
case "$HN" in
  board-D|board-D|board-D) ;;
  *) die "hostname '$HN' is not board-D family — wrong board, refuse" ;;
esac
BID=$(timeout 12 $SSH 'cut -c1-8 /proc/sys/kernel/random/boot_id' | tr -d '\r')
# watchdog holder gate (h10-ab board-D-wifi profile): PID1 RuntimeWatchdog OR hevc-wd
timeout 12 $SSH 'systemctl show -p RuntimeWatchdogUSec --value | grep -q min || systemctl is-active --quiet hevc-wd' \
  || die "no watchdog holder on board — refuse risky ops"
timeout 12 $SSH 'pgrep -x gst-launch-1.0 >/dev/null && exit 1 || exit 0' \
  || die "stray gst running on board — refuse"
# board stream: stage from host to /tmp, md5-gated (entry-140: /root is 0700 on board-D-wifi —
# qvy CANNOT read /root/hevc_1080p30.h265; the entry-132 'qvy-readable' claim was wrong,
# audit caught it live: md5sum Permission denied as qvy, 320bacb1 via sudo).
BMD=$(timeout 12 $SSH 'md5sum /tmp/px_stream.h265 2>/dev/null | awk "{print \$1}"' | tr -d '\r')
if [ "$BMD" != "$STREAM_MD5" ]; then
  timeout 30 scp -i "$KEY" -o StrictHostKeyChecking=accept-new -q "$STREAM" "$BOARD:/tmp/px_stream.h265" \
    || die "stream scp failed"
  BMD=$(timeout 12 $SSH 'md5sum /tmp/px_stream.h265 | awk "{print \$1}"' | tr -d '\r')
  [ "$BMD" = "$STREAM_MD5" ] || die "board stream md5 $BMD != $STREAM_MD5 after scp"
  echo "PX: stream staged to /tmp/px_stream.h265"
fi
echo "PX: board $HN boot=$BID gates OK"

# --- stage + live-deploy known-best ko (md5-gated, /tmp only) ----------------
BLK=$(timeout 12 $SSH 'md5sum /tmp/meson-vdec-live.ko 2>/dev/null | awk "{print \$1}"' | tr -d '\r')
if [ "$BLK" != "$KO_MD5" ]; then
  timeout 30 scp -i "$KEY" -o StrictHostKeyChecking=accept-new -q "$KO" "$BOARD:/tmp/meson-vdec-live.ko" \
    || die "ko scp failed"
  BLK2=$(timeout 12 $SSH 'md5sum /tmp/meson-vdec-live.ko | awk "{print \$1}"' | tr -d '\r')
  [ "$BLK2" = "$KO_MD5" ] || die "ko md5 mismatch after scp ($BLK2)"
  echo "PX: ko staged (was $BLK)"
fi

cat > /tmp/px-load.sh <<'LOAD'
#!/bin/bash
md5sum /tmp/meson-vdec-live.ko | grep -q 5663e8675c54129e5f90781bfb871f67 || { echo "LOAD: md5 gate"; exit 1; }
pgrep -x gst-launch-1.0 >/dev/null && { echo "LOAD: gst running"; exit 1; }
if lsmod | grep -q '^meson_vdec'; then
  REFCNT=$(lsmod | awk '/^meson_vdec/{print $3}')
  [ "$REFCNT" = 0 ] || { echo "LOAD: refcnt=$REFCNT — refuse"; exit 1; }
  rmmod meson_vdec || { echo "LOAD: rmmod failed"; exit 1; }
  RELOAD=1
else
  RELOAD=0
fi
insmod /tmp/meson-vdec-live.ko hevc_vendor_mc=1 hevc_pswd_ms=100 hevc_p4_starve=0 hevc_p5_nib6=1 hevc_p8a_swait_ms=100 \
  || { echo "LOAD: insmod failed rc=$?"; dmesg | tail -5; exit 1; }
echo "LOAD: OK reload=$RELOAD p4=$(cat /sys/module/meson_vdec/parameters/hevc_p4_starve) vendor=$(cat /sys/module/meson_vdec/parameters/hevc_vendor_mc)"
LOAD
timeout 30 scp -i "$KEY" -q /tmp/px-load.sh "$BOARD:/tmp/px-load.sh" || die "load script scp failed"
LOADOUT=$(timeout 30 $SSH "echo q | sudo -S bash /tmp/px-load.sh 2>/dev/null" | tr -d '\r')
echo "PX: $LOADOUT"
echo "$LOADOUT" | grep -q '^LOAD: OK' || die "ko load failed"

# --- HW decode: truncated input cap, NV12 dump to tmpfs ---------------------
timeout 30 $SSH "head -c $TRUNC /tmp/px_stream.h265 > /tmp/px_first.h265 && ls -la /tmp/px_first.h265" | tr -d '\r' \
  || die "truncate failed"
echo "PX: HW decode run (45 s KILL budget, capped input)..."
RUNOUT=$(timeout 90 $SSH 'timeout -s KILL 45 gst-launch-1.0 -q filesrc location=/tmp/px_first.h265 ! h265parse ! v4l2h265dec ! "video/x-raw,format=NV12" ! filesink location=/tmp/px_hw.nv12 > /tmp/px_run.log 2>&1; echo RC=$?; tail -4 /tmp/px_run.log' | tr -d '\r')
echo "$RUNOUT"
HWSZ=$(timeout 12 $SSH 'stat -c %s /tmp/px_hw.nv12 2>/dev/null || echo 0' | tr -d '\r')
HW=$((HWSZ / FRAMESIZE))
echo "PX: hw dump $HWSZ B = $HW frames"

# --- fetch + SW reference + depth check + PSNR (workstation side) ----------------
timeout 60 scp -i "$KEY" -q "$BOARD:/tmp/px_hw.nv12" "$OUT/hw.nv12" 2>/dev/null
timeout 12 $SSH 'rm -f /tmp/px_hw.nv12 /tmp/px_first.h265' 2>/dev/null   # free board tmpfs
[ -s "$OUT/hw.nv12" ] || { echo "PX boot=$BID hw_frames=0 depth=- psnr=- verdict=DEAD-DUMP (retry on next healthy boot)"; exit 2; }

head -c "$TRUNC" "$STREAM" > "$OUT/first.h265"
"$FFBIN/ffmpeg" -v error -y -i "$OUT/first.h265" -pix_fmt nv12 -f rawvideo "$OUT/sw.nv12" || die "SW ref decode failed"
SWSZ=$(stat -c %s "$OUT/sw.nv12")
SW=$((SWSZ / FRAMESIZE))

# depth check: last nonzero luma row per HW frame must reach 1080
DEPTH=$(python3 - "$OUT/hw.nv12" "$HW" <<'PY'
import sys
f, n = open(sys.argv[1], "rb"), int(sys.argv[2])
FS = 1920*1080
worst = 1080
for i in range(n):
    buf = f.read(FS)
    if len(buf) < FS:
        worst = -1; break
    # scan rows bottom-up for first row containing a nonzero luma byte
    last = 0
    for r in range(1079, -1, -1):
        row = buf[r*1920:(r+1)*1920]
        if any(row):
            last = r + 1
            break
    worst = min(worst, last)
print("OK" if worst >= 1080 else f"BAD({worst})")
PY
)
echo "PX: depth=$DEPTH (hw=$HW sw=$SW)"

# pair on min frame count, PSNR
N=$((HW < SW ? HW : SW))
if [ "$N" -ge 1 ]; then
  head -c $((N*FRAMESIZE*3/2)) "$OUT/hw.nv12" > "$OUT/hw$N.nv12"
  head -c $((N*FRAMESIZE*3/2)) "$OUT/sw.nv12" > "$OUT/sw$N.nv12"
  # NO -v error here: the psnr summary line is logged at INFO level — with -v error
  # it never appears and PSNR parses empty => false QUALITY-BUG on a perfect decode
  # (caught by entry-136 host-side dry-run).
  PSNR=$("$FFBIN/ffmpeg" -f rawvideo -s 1920x1080 -pix_fmt nv12 -i "$OUT/hw$N.nv12" \
    -f rawvideo -s 1920x1080 -pix_fmt nv12 -i "$OUT/sw$N.nv12" \
    -lavfi psnr -f null - 2>&1 | grep -o 'average:[0-9.inf]*' | cut -d: -f2)
else
  PSNR="-"
fi
[ "$PSNR" = "inf" ] && PSNR=999.0

case "$DEPTH" in
  BAD*) VERDICT="TRUNCATED-OUTPUT (depth fail — new work item)" ;;
  OK)   VERDICT=$(awk -v p="${PSNR:-0}" 'BEGIN{print (p+0>=35) ? "PIXEL-REAL" : "QUALITY-BUG (low PSNR, depth OK)"}') ;;
  *)    VERDICT="DEPTH-PARTIAL" ;;
esac
rm -f "$OUT/hw$N.nv12" "$OUT/sw$N.nv12" 2>/dev/null
echo "PX boot=$BID hw_frames=$HW sw_frames=$SW depth=$DEPTH psnr=$PSNR verdict=$VERDICT"
