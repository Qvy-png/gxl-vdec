#!/bin/bash
# ab-sequence.sh — unattended return chain (entry 61 rewrite).
# The P9/P11/P12/P10 ladders are INVALID on 5dd42fea-era kos until the
# live-vs-flash regression (outputs=0 vdone=195 dpb=0 on every roll; flash
# 9b80a8bc healthy 31/150) is bisected. This chain now runs the bisect:
#   1. pre-roll1 reboot (clean boot; lands derate)
#   2. if ko/p45-bisect-meson-vdec.ko exists -> p45-ab.sh 1 104
#      (4 arms: ctrl / p4only / p5only / p8aonly — same-ko param bisect)
#   3. else fallback: clkE control roll on 5dd42fea (pswd=0 p8a=0 = all
#      parked machinery + P8a off). Healthy -> regression confirmed in
#      {P4,P5,P8a}; 0 -> build-era difference, ko bisect needed instead.
# Chained by post-cycle-check.sh on board return.
# Usage: ab-sequence.sh [ignored] [ignored] [board]
set -u
D=~/hevc-unattended
BOARD=${3:-104}
LOG=$D/ab-sequence.log
say() { echo "$(date '+%m-%d %H:%M') $*" >> "$LOG"; }

SSH="ssh -o ConnectTimeout=6 -o StrictHostKeyChecking=no root@${BOARD_IP:?set BOARD_IP}"
SUDO="echo q | sudo -S -p ''"
case "$BOARD" in 104|178) : ;; *) say "ABORT: only board-A/board-D-wifi sanctioned for HEVC bisect (board-B VDEC-fault)"; exit 1 ;; esac

say "=== sequence start (p45 bisect chain) on .$BOARD ==="
REB="echo q | sudo -S -p '' sh -c 'sync; reboot -f'"
timeout 30 $SSH "$REB" 2>/dev/null
say "pre-roll1 reboot issued (clean boot + derate takes effect)"
sleep 50

if [ -f "$D/ko/p45-bisect-meson-vdec.ko" ] && [ -f "$D/ko/p45-bisect-meson-vdec.ko.md5" ]; then
  say "bisect ko present — running p45-ab.sh 1 $BOARD"
  bash "$D/p45-ab.sh" 1 "$BOARD" >> "$LOG" 2>&1
  P45_RC=$?
  say "p45-ab exit=$P45_RC"
  if [ $P45_RC -le 1 ] && [ -f "$D/ko/h7-7bb9177f-meson-vdec.ko" ] && [ -f "$D/ko/h7-7bb9177f-meson-vdec.ko.md5" ]; then
    say "board alive + h7 ko present — running h7-ab.sh 1 $BOARD"
    bash "$D/h7-ab.sh" 1 "$BOARD" >> "$LOG" 2>&1
    H7_RC=$?
    say "h7-ab exit=$H7_RC"
    if [ $H7_RC -le 1 ] && [ -f "$D/ko/h8-f1c33d24-meson-vdec.ko" ] && [ -f "$D/ko/h8-f1c33d24-meson-vdec.ko.md5" ]; then
      say "board alive + h8 ko present — running h8-trace.sh 2 $BOARD"
      bash "$D/h8-trace.sh" 2 "$BOARD" >> "$LOG" 2>&1
      say "h8-trace exit=$?"
    else
      say "h8-trace skipped (h7 rc=$H7_RC board-lost, or h8 ko missing)"
    fi
  else
    say "h7-ab skipped (p45 rc=$P45_RC board-lost, or h7 ko missing)"
  fi
  say "=== sequence done (bisect verdict in p45-ab.log, H7 verdict in h7-ab.log, H8 histogram in h8-trace.log) ==="
  exit 0
fi

# ---- fallback: clkE control roll on the existing P9-era ko ----
say "bisect ko NOT built — running clkE control roll (5dd42fea, pswd=0 p8a=0)"
KO=$D/ko/5dd42fea-meson-vdec.ko
KO_MD5=5dd42fea7c0e19d6380e13bc052cb94b
t=0; while [ $t -lt 300 ]; do timeout 15 $SSH true 2>/dev/null && break; sleep 10; t=$((t+10)); done
if [ $t -ge 300 ]; then say "board not answering — ABORT"; exit 2; fi
md5host=$(md5sum "$KO" | awk '{print $1}')
[ "$md5host" = "$KO_MD5" ] || { say "ABORT: 5dd42fea md5 mismatch $md5host"; exit 1; }
# BUGFIX entry 62: bare "$BOARD:" resolved as IP 0.0.0.104 (glibc numeric host
# handling) — scp must target the full address.
scp -q -o ConnectTimeout=8 "$KO" root@${BOARD_IP:?set BOARD_IP}:/tmp/meson-vdec-live.ko
scp -q -o ConnectTimeout=8 "$D/clkE-roll.sh" root@${BOARD_IP:?set BOARD_IP}:/tmp/clkE.sh
timeout 20 $SSH "$SUDO md5sum /tmp/meson-vdec-live.ko" 2>/dev/null | grep -q "$KO_MD5" \
  || { say "ABORT: ko md5 mismatch on board"; exit 1; }
RES=$(timeout 220 $SSH "$SUDO bash /tmp/clkE.sh" 2>/dev/null | grep '^RESULT' | tr -d '\r')
say "clkE: ${RES:-NO RESULT (board lost or run failed)}"
say "=== sequence done (clkE control verdict above; build p45 ko for full bisect) ==="
