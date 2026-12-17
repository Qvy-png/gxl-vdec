#!/bin/bash
# derate-board.sh — run AS ROOT on a fleet board: disable cpu-boost in every on-disk DTB
# (SCP-safe 1200 MHz policy) + live-derate via the driver knob if present. Idempotent.
set -u
echo "host=$(hostname)"
KVER=$(uname -r)
FDT=$(grep -hiE '^[[:space:]]*fdt[[:space:]]' /boot/extlinux/extlinux.conf 2>/dev/null | head -1 | awk '{print $2}')
PATCHED=0; SEEN=0; MATCHED=0; DONE=" "
# Entry-58 lesson (board-A patched=0): fleet 6.18 debs install DTBs under
# /usr/lib/linux-image-<flavor>/ and /boot/dtb-<flavor>/ where <flavor>
# (6.18.66-current-meson64) differs from uname -r (6.18.66-P7671-edge-meson64).
# Glob ALL variants; dedupe across sources.
for d in $FDT /boot/dtb*/amlogic/*.dtb /usr/lib/linux-image-*/amlogic/*.dtb; do
  [ -f "$d" ] || continue
  case "$DONE" in *" $d "*) continue;; esac; DONE="$DONE$d "
  SEEN=$((SEEN+1))
  fdtget "$d" /cpu-boost compatible 2>/dev/null | grep -q boost || continue
  MATCHED=$((MATCHED+1))
  if fdtget "$d" /cpu-boost status 2>/dev/null | grep -q disabled; then echo "already-disabled: $d"; continue; fi
  cp -n "$d" "$d.pre-derate.bak"
  fdtput -t s "$d" /cpu-boost status disabled && { echo "DISABLED: $d"; PATCHED=1; }
done
echo "dtb-scan: seen=$SEEN boost-nodes=$MATCHED"
[ "$MATCHED" -gt 0 ] || echo "DERATE-SUSPECT: no cpu-boost node in any DTB"
KNOB=$(find /sys/devices -name boost -path "*cpu-boost*" 2>/dev/null | head -1)
if [ -n "$KNOB" ]; then
  echo 1200000000 > "$KNOB" 2>/dev/null && echo "live-derate: wrote 1200MHz to $KNOB" || echo "live-derate: knob $KNOB not writable"
else
  echo "live-derate: no runtime knob (takes effect next boot)"
fi
dmesg | grep -i "SYS_PLL" | tail -2
echo "PATCH-DONE patched=$PATCHED"
