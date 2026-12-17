#!/bin/bash
# entry 73: board-D-wifi-only return watcher — on board return runs the H12 ladder
# (P10 recovery on the clean p4off base, idr30 stream). board-A validation is DONE
# (3/3 HEALTHY), so this watcher watches ONLY board-D-wifi (crash-lottery board; H12's
# SW_RESET3 pulse must not run on the soak lab). Single-shot, pgrep guard.
SSH="ssh -o ConnectTimeout=6 -o BatchMode=yes -o StrictHostKeyChecking=accept-new -i ~/Code/gxl-venc/deploy_key root@board-D-wifi"
LOG=~/hevc-runs/return-watch-h12-$(date +%Y%m%d-%H%M).log
MARK=~/hevc-unattended/.watch-fired
MAX_S=${1:-36000}
t=0
echo "$(date '+%F %T') h12 watcher start (max ${MAX_S}s; board 178)" >> "$LOG"
while [ "$t" -lt "$MAX_S" ]; do
  pgrep -f 'h12-ab\.sh' >/dev/null 2>&1 && { sleep 30; t=$((t+30)); continue; }
  if timeout 12 $SSH true 2>/dev/null; then
    echo "$(date '+%F %T') board-D-wifi ALIVE after ${t}s — running h12-ab.sh 2 178" >> "$LOG"
    ~/hevc-unattended/h12-ab.sh 2 178 >> "$LOG" 2>&1
    echo "$(date '+%F %T') h12-ab rc=$? on board-D-wifi" >> "$LOG"
    touch "$MARK"
    exit 0
  fi
  sleep 30; t=$((t+30))
done
echo "$(date '+%F %T') watcher expired without board-D-wifi" >> "$LOG"
exit 1
