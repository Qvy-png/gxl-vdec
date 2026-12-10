#!/bin/bash
# tick 72: dual-board return watcher for the P4-off validation.
# Polls .104 (validated-soak lab) and .178 (crash-lottery bench) every 30 s;
# the FIRST board to answer ssh gets `p4off-validate.sh 3 <board>` run on it
# (the ladder is self-contained: md5-gated ko staging, dyndbg-armed loader,
# watchdog gate, forced reboot-per-roll). Single-shot: exits after the ladder
# finishes (or aborts) so the next tick re-arms for the other board.
# Replaces the stale ab-sequence chain (bisect verdict already shipped).
SSH_BASE="ssh -o ConnectTimeout=6 -o BatchMode=yes -o StrictHostKeyChecking=accept-new"
LOG=/home/qvy/hevc-runs/return-watch-p4off-$(date +%Y%m%d-%H%M).log
MARK=/home/qvy/hevc-unattended/.watch-fired
MAX_S=${1:-36000}   # 10 h ceiling
BOARDS=${2:-"104 178"}
t=0
echo "$(date '+%F %T') p4off watcher start (max ${MAX_S}s; boards $BOARDS)" >> "$LOG"
while [ "$t" -lt "$MAX_S" ]; do
  for B in $BOARDS; do
    # never start a second ladder while one is in flight (shared log)
    pgrep -f 'p4off-validate\.sh' >/dev/null 2>&1 && { sleep 30; t=$((t+30)); continue 2; }
    if [ "$B" = 178 ]; then
      CMD="$SSH_BASE -i /home/qvy/Code/gxl-venc/deploy_key qvy@192.168.1.$B true"
    else
      CMD="$SSH_BASE qvy@192.168.1.$B true"
    fi
    if timeout 12 $CMD 2>/dev/null; then
      echo "$(date '+%F %T') BOARD .$B ALIVE after ${t}s — running p4off-validate.sh 3 $B" >> "$LOG"
      /home/qvy/hevc-unattended/p4off-validate.sh 3 "$B" >> "$LOG" 2>&1
      echo "$(date '+%F %T') p4off-validate rc=$? on .$B" >> "$LOG"
      touch "$MARK"
      exit 0
    fi
  done
  sleep 30; t=$((t+30))
done
echo "$(date '+%F %T') watcher expired without a board" >> "$LOG"
exit 1
