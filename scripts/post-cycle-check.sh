#!/bin/bash
# One-shot check after a PHYSICAL power cycle of the wall panel (.104).
# Verifies boot landed + P3(b) ko is live, runs hygiene+prep+one run,
# greps PARKED-ACK. Usage: post-cycle-check.sh [wait_secs]
set -u
BOARD=qvy@192.168.1.104
STAGE=/home/qvy/hevc-stage   # board-side
SSH="ssh -o ConnectTimeout=8 -o BatchMode=yes -o StrictHostKeyChecking=accept-new"
bsudo() { local s=$1; shift; echo q | timeout 200 $SSH $BOARD "echo q | sudo -S -p '' bash $s $*" 2>/dev/null; }

LIM=${1:-120}; t=0
while [ $t -lt $LIM ]; do
  timeout 15 $SSH $BOARD true 2>/dev/null && break
  sleep 10; t=$((t+10))
done
if [ $t -ge $LIM ]; then echo "RESULT status=STILL-DOWN waited=${LIM}s"; exit 1; fi

echo "BOOT: $(timeout 15 $SSH $BOARD 'hostname; uptime -p; cut -c1-8 /proc/sys/kernel/random/boot_id' 2>/dev/null | tr "\n" " ")"
# Classify the disappearance: if boot -1 ends with a clean reboot/shutdown sequence,
# the hang was at BOOT (PHY stall / early boot); if it ends mid-shutdown with a long
# gap, it was a ZOMBIE SHUTDOWN (watchdog disarmed by hevc-wd SIGTERM).
echo "PREVBOOT: $(timeout 20 $SSH $BOARD "echo q | sudo -S -p '' journalctl -b -1 -n 6 --no-pager 2>/dev/null | tr '\n' '|'" 2>/dev/null)"
KO_MD5=$(timeout 15 $SSH $BOARD 'md5sum /lib/modules/$(uname -r)/staging/meson-vdec.ko 2>/dev/null || md5sum /lib/modules/$(uname -r)/kernel/drivers/staging/media/meson/vdec/meson-vdec.ko 2>/dev/null' | awk '{print $1}')
echo "FLASH_KO_MD5=${KO_MD5:-MISSING} (informational — live-deploy overrides, flash untouched)"
# Fleet clock policy 2026-12-10: ALL S905W boards SCP-safe 1200MHz. .104's derate was
# pending (board half-hung when the fleet derate ran). Apply now — idempotent; the DTB
# patch takes effect from the NEXT boot, and every ladder reboots per roll, so all A/B
# rolls run derated. The pcc health run may still be at 1632 — acceptable.
scp -o BatchMode=yes -o StrictHostKeyChecking=accept-new -q \
  /home/qvy/.hermes/skills/amlogic-tvbox-bringup/scripts/derate-board.sh \
  /home/qvy/hevc-unattended/wrap-derate.sh qvy@192.168.1.104:/tmp/ 2>/dev/null
DER=$(bsudo /tmp/wrap-derate.sh)
echo "DERATE: $(echo "$DER" | tr '\n' ' ')"
# Tick-58 gate: never chain warm-reboot ladders while the board may boot at 1632
# (rouge-c proved 1632 warm reboots can hard-hang). Derate must CONFIRM a boost-node
# DTB patched or already-disabled before any ladder spends rolls.
DERATE_OK=0
echo "$DER" | grep -qE 'DISABLED:|already-disabled:' && DERATE_OK=1
# Tick-59: .104-class boards have NO cpu-boost node in any DTB (base opp table runs
# 1536!). Policy satisfaction = runtime cap: scaling_max_freq<=1200000 (enforced
# persistently by /etc/systemd/system/cpu-cap-1200.service on that board).
if [ "$DERATE_OK" = 0 ] && echo "$DER" | grep -q 'DERATE-SUSPECT'; then
  SMF=$(timeout 15 $SSH $BOARD 'cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq' 2>/dev/null)
  if [ -n "$SMF" ] && [ "$SMF" -le 1200000 ] 2>/dev/null; then
    DERATE_OK=1; echo "DERATE-CAP: no boost node but scaling_max_freq=$SMF — policy satisfied"
  fi
fi
[ "$DERATE_OK" = 1 ] || echo "DERATE-UNCONFIRMED: ladder chain SKIPPED (1632 warm-reboot hazard)"
# New rule: test the ko LIVE from /tmp regardless of what the flash modules dir holds
# (tick-5 install may have been truncated by the reboot race).
# HEVC_KO env selects the artifact (tick 34: P9 = 5dd42fea); default = pinned 9b80a8bc.
echo "LIVE: $(/home/qvy/hevc-unattended/live-deploy.sh ${HEVC_KO:-} | tail -1)"
echo "WD: $(timeout 15 $SSH $BOARD 'systemctl is-active hevc-wd' 2>/dev/null)"
echo "PREP: $(bsudo $STAGE/prep.sh | grep PREP_OK)"
# P9 A/B switch: hevc_p9_rd is a 0644 runtime param — set AFTER prep (prep insmods).
if [ -n "${HEVC_P9:-}" ]; then
  echo q | timeout 20 $SSH $BOARD "echo q | sudo -S -p '' sh -c 'echo $HEVC_P9 > /sys/module/meson_vdec/parameters/hevc_p9_rd'" 2>/dev/null
  echo "P9: hevc_p9_rd=$(timeout 15 $SSH $BOARD 'cat /sys/module/meson_vdec/parameters/hevc_p9_rd' 2>/dev/null)"
fi
RES=$(bsudo $STAGE/run-one.sh pcc1 | grep '^RESULT')
echo "$RES"
PARKED=$(echo q | timeout 20 $SSH $BOARD "echo q | sudo -S -p '' dmesg | grep -c PARKED-ACK")
RESCUE=$(echo q | timeout 20 $SSH $BOARD "echo q | sudo -S -p '' dmesg | grep -c 'RESCUE'")
echo "PARKED-ACK count: ${PARKED:-?}  RESCUE count: ${RESCUE:-?}"
echo q | timeout 20 $SSH $BOARD "echo q | sudo -S -p '' dmesg | grep -E 'PARKED-ACK|pswd|RESCUE' | tail -25"

# --- measurement ladder verdict (pre-staged tick 13) ---
# Reference points: 43/150 = fresh-boot record (vendor mc, tick 1);
# 31 outputs = pre-P3(b) hard wall (pic-30 parse-next silence, tick 3).
OUT=$(echo "$RES" | grep -o 'outputs=[0-9]*' | cut -d= -f2); OUT=${OUT:-0}
PARKED=${PARKED:-0}; RESCUE=${RESCUE:-0}
if   [ "$OUT" -gt 43 ];                                  then V="NEW-RECORD (parked-ack broke the 43 wall)"
elif [ "$OUT" -gt 31 ] && [ "$PARKED" -gt 0 ];          then V="P3B-WORKING (past pic-30 wall via PARKED-ACK; below 43 = boot lottery)"
elif [ "$PARKED" -gt 0 ];                               then V="P3B-FIRED-NO-GAIN (ack consumed, outputs=$OUT <= 31: downstream stall)"
else                                                         V="P3B-GATE-NEVER-FIRED (outputs=$OUT; check freeze signature — intr nibble != 4 or st > 0x27)"
fi
echo "VERDICT outputs=$OUT parked=$PARKED rescue=$RESCUE -> $V"

# --- tick 35: chain the full A/B ladder suite after a healthy first run ---
# tick 41: now chains ab-sequence.sh = p9-ab (6 rolls) THEN p10-ab (4 rolls,
# gated on the board still answering) so one power cycle yields both verdicts.
# Ladders re-stage their kos every boot, stop on 150 or board-lost. Only chain
# if the first run produced a RESULT (board proven alive) and no ladder runs.
# tick 72: chain updated — bisect/H7/H8 verdicts are DONE (P4-off fix shipped,
# 70/150 record); the pending validation is p4off-validate.sh (3 fresh-boot rolls).
if echo "$RES" | grep -q '^RESULT' && [ "$DERATE_OK" = 1 ] && ! pgrep -f 'p9-ab\.sh|p10-ab\.sh|p11-ab\.sh|p12-ab\.sh|p45-ab\.sh|h7-ab\.sh|h8-trace\.sh|ab-sequence\.sh|p4off-validate\.sh' >/dev/null 2>&1; then
  nohup setsid /home/qvy/hevc-unattended/p4off-validate.sh 3 104 >/dev/null 2>&1 &
  echo "ABSEQ: chained p4off-validate.sh 3 104 (log: ~/hevc-unattended/p4off-validate.log)"
fi
