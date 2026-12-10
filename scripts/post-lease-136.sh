#!/usr/bin/env bash
# post-lease-136.sh — run the HEVC ladders on .136 the moment the GE2D lease ends.
# Waits for 2026-12-10 08:31, then for ge2d ssh quiet + board liveness, then:
#   p9-ab.sh 3 136  (6 rolls, p9=1 vs p9=0)  -> p11-ab.sh 1 136 (3 rolls, p11=1/32768/0)
# P10 deliberately NOT run here (SW_RESET3 pulse stays on proven .104).
# Logs: ~/hevc-unattended/post-lease-136.log ; journal lines to work-journals/hevc.log
set -u
HJ=/home/qvy/work-journals/hevc.log
LOG=/home/qvy/hevc-unattended/post-lease-136.log
U=/home/qvy/hevc-unattended
B=192.168.1.136
say() { echo "$(date +%H:%M) $*" >> "$HJ"; echo "[$(date +%H:%M)] $*"; }
log() { echo "[$(date '+%F %T')] $*" >> "$LOG"; }

T0=$(date -d '2026-12-10 08:31' +%s)
NOW=$(date +%s)
if [ "$NOW" -lt "$T0" ]; then log "sleeping $((T0-NOW))s to lease end"; sleep $((T0-NOW)); fi

# quiet gate: no live ssh to .136 (ge2d loop work) for 2 consecutive 60s checks, max 15 min
quiet=0; tries=0
while [ "$quiet" -lt 2 ] && [ "$tries" -lt 15 ]; do
  if pgrep -f "ssh.*$B" >/dev/null 2>&1; then quiet=0; else quiet=$((quiet+1)); fi
  tries=$((tries+1)); sleep 60
done
log "quiet gate done (quiet=$quiet tries=$tries)"
if [ "$quiet" -lt 2 ]; then say "HEVC post-lease: ge2d still active on .136 after 15min — aborting, will retry next tick"; exit 2; fi

# liveness gate: hostname must confirm aml-rouge-d
up=0
for i in 1 2 3; do
  hn=$(timeout 8 ssh -o ConnectTimeout=5 -o BatchMode=yes root@$B 'hostname' 2>>"$LOG") || hn=""
  if [ "$hn" = "aml-rouge-d" ]; then up=1; break; fi
  sleep 30
done
if [ "$up" -ne 1 ]; then say "HEVC post-lease: .136 not answering ssh after lease — aborting (check ge2d left it alive)"; exit 3; fi
log "board confirmed: $hn up=$(timeout 8 ssh -o BatchMode=yes root@$B 'uptime -p' 2>/dev/null)"

say "HEVC post-lease: .136 acquired, starting P9 A/B ladder (6 rolls ~30min)"
bash "$U/p9-ab.sh" 3 136 >> "$LOG" 2>&1
rc9=$?
say "HEVC post-lease: P9 ladder rc=$rc9 — results in p9-ab136.log"
grep -E '^AB ' "$U/p9-ab136.log" 2>/dev/null | tail -12 >> "$LOG"

# board may be mid-reboot after last roll; wait for it
sleep 90
up=0
for i in 1 2 3 4; do
  if timeout 8 ssh -o ConnectTimeout=5 -o BatchMode=yes root@$B 'true' 2>>"$LOG"; then up=1; break; fi
  sleep 45
done
if [ "$up" -eq 1 ]; then
  say "HEVC post-lease: starting P11 ladder (3 rolls ~12min)"
  bash "$U/p11-ab.sh" 1 136 >> "$LOG" 2>&1
  rc11=$?
  say "HEVC post-lease: P11 ladder rc=$rc11 — results in p11-ab136.log"
else
  say "HEVC post-lease: .136 lost after P9 ladder — P11 skipped, power-cycle check needed"
fi
log "post-lease-136 DONE"
