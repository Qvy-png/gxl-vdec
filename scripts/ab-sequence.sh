#!/bin/bash
# ab-sequence.sh — unattended ladder sequencer (tick 41).
# Runs the P9 A/B ladder, then (only if the board survived) the P10 A/B ladder.
# Chained by post-cycle-check.sh the moment .104 returns after a power cycle,
# so one physical cycle yields BOTH verdicts with zero ticks needed.
# Usage: ab-sequence.sh [p9_rolls] [p10_rolls] [board]
set -u
D=/home/qvy/hevc-unattended
P9ROLLS=${1:-3}
P10ROLLS=${2:-2}
BOARD=${3:-104}
LOG=$D/ab-sequence.log
say() { echo "$(date '+%m-%d %H:%M') $*" >> "$LOG"; }

SSH="ssh -o ConnectTimeout=6 -o StrictHostKeyChecking=no qvy@192.168.1.$BOARD"
if [ "$BOARD" = 136 ]; then SSH="ssh -o ConnectTimeout=6 root@192.168.1.136"; fi

say "=== sequence start: p9-ab($P9ROLLS) -> p11-ab(1) -> p12-ab(1) -> p10-ab($P10ROLLS) on .$BOARD ==="
# Tick-58: pre-reboot so roll 1 starts on a CLEAN boot. Chained right after
# post-cycle-check's pcc1 run, whose live-deployed module + KILL-teardown zombie
# made roll-1 rmmod fail (EBUSY) -> insmod "File exists" -> LOAD-FAIL (boot 2631d6d7).
# Also lands the derate DTB patch (takes effect from first reboot after patching).
REB="echo q | sudo -S -p '' reboot"
[ "$BOARD" = 136 ] && REB="reboot"
timeout 30 $SSH "$REB" 2>/dev/null
say "pre-roll1 reboot issued (clean boot + derate takes effect)"
sleep 50
bash "$D/p9-ab.sh" "$P9ROLLS" "$BOARD" >> "$LOG" 2>&1
say "p9-ab exit=$?"

# gate: board must still answer ssh before spending rolls on the next ladder.
# ladders end right after the last roll's reboot, so poll up to 4 min.
ALIVE=0; t=0
while [ $t -lt 240 ]; do
  if timeout 15 $SSH true 2>/dev/null; then ALIVE=1; break; fi
  sleep 15; t=$((t+15))
done
if [ $ALIVE = 1 ]; then
  say "board .$BOARD alive — chaining p11-ab.sh 1 $BOARD"
  bash "$D/p11-ab.sh" 1 "$BOARD" >> "$LOG" 2>&1
  say "p11-ab exit=$?"
else
  say "board .$BOARD NOT answering after p9 ladder — P11+P10 SKIPPED (needs board)"
  say "=== sequence done ==="
  exit 1
fi

# re-gate before P12 (PFIFO reset+refetch; lighter than P10) — ladder ends mid-reboot
ALIVE=0; t=0
while [ $t -lt 240 ]; do
  if timeout 15 $SSH true 2>/dev/null; then ALIVE=1; break; fi
  sleep 15; t=$((t+15))
done
if [ $ALIVE = 1 ]; then
  say "board .$BOARD alive — chaining p12-ab.sh 1 $BOARD"
  bash "$D/p12-ab.sh" 1 "$BOARD" >> "$LOG" 2>&1
  say "p12-ab exit=$?"
else
  say "board .$BOARD NOT answering after p11 ladder — P12+P10 SKIPPED (needs board)"
  say "=== sequence done ==="
  exit 1
fi

# re-gate before P10 (most invasive: SW_RESET3 pulse) — ladder ends mid-reboot
ALIVE=0; t=0
while [ $t -lt 240 ]; do
  if timeout 15 $SSH true 2>/dev/null; then ALIVE=1; break; fi
  sleep 15; t=$((t+15))
done
if [ $ALIVE = 1 ]; then
  say "board .$BOARD alive — chaining p10-ab.sh $P10ROLLS $BOARD"
  bash "$D/p10-ab.sh" "$P10ROLLS" "$BOARD" >> "$LOG" 2>&1
  say "p10-ab exit=$?"
else
  say "board .$BOARD NOT answering after p11 ladder — P10 SKIPPED (needs board)"
fi
say "=== sequence done ==="
