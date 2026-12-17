# R8 — parser fetch-halt: mcu is the victim, parser core is the culprit (entry 11, 2026-12-10)

Deepening step (checklist R0–R4 closed). Target: the skill's designated next RE step —
"disasm instrs referencing imm 0x450 (CMD_FETCH) + 0x454 (CMD_STATUS) and the function
containing the 0x6fe–0x701 halt; find what event/flag the 0x700 halt expects."
Artifacts: `scripts/mc_r8_fetch_halt.py`. Inputs: blob_12 (vendor) + mainline golden
(board fw), vendor vh265.c, mainline codec_hevc.c P10 rung.

## 1. The parse-event generator is the CMD_FETCH poll (proven)

Exactly 2 mcu sites per blob read PARSER_CMD_FETCH (0xc450): blob_12 0x12f/0x2e5,
golden 0x13d/0x2f1. Both follow the same pattern:

```
LI   r8, 0x1000            ; mask/fetch-request bit
LOAD r8, [0x0450] CMD_FETCH
<branch on result>         ; poll
<bit-extract ops>
ST   r?, [0x0300] DEC_STATUS   ; echo the decoded command to SCRATCH_0
```

Site 2 (0x2e5) is the dispatcher hub (R2 seg 0x2ce: "parse-event dispatcher, the
two-phase echo hub"): CMD_FETCH read → extract → DEC_STATUS write. Site 1 (0x12f)
sits in the same cluster (LCU_INFO read at 0x124, DEC_STATUS echo at 0x11d/0x13e).
**The fetched parser command, decoded, IS the st=4/8 parse echo the host consumes.**
Host side: mainline defines HEVC_PARSER_CMD_FETCH but never uses it (zero call
sites) — it is purely mcu↔parser-core.

## 2. CMD_STATUS (0xc454) is dead for the mcu — pcst is a host-only mirror

Zero mcu references to 0x454 in either blob (window scan 0x448–0x45c: only
CMD_FETCH x2, LCU_INFO x4, HEADER_INFO x6, CABAC/CORE_CTRL/CMD_WRITE in DMEM-form).
Our tracer's `pcst` reads HEVC_PARSER_CMD_STATUS (codec_hevc.c:2321 et al.) — a
diagnostic mirror. Any "mcu polls CMD_STATUS" theory is dead.

pcst split model: the END signature `pcst=0xfc000000` (parser done) puts the
executing command in the UPPER half (0xFC00 = END, table idx 35) and 0 in the
lower. The frozen wall value 0xa41f03e0 = executing **op 0x29 cnt 0x1f**, lower
0x03e0 (op 0 cnt 0x3e0). The table's only op-0x29 entry is 0xA40E (idx 34, cnt
0x0e, second-to-last before END) — the count field differs ⇒ counts are LIVE
progress state, not programmed values. **The parser core froze mid-execution of
the last substantive command of the 37-word program.**

## 3. The 0x700 halt is a WAIT instruction — the mcu is properly parked

Golden 0x701 (blob_12 0x6f3) is word 0x0cc00000 = the hardware event handshake
(F1: wait-instr IS the handshake). The park mpc=0x700 (golden) is the nop
immediately before it. Wake sources per INT_CONTROL (proven identical to vendor
in R4): bit0 parser_int, bit24 stream_buffer_empty, bit27 stream_fifo_empty
(vendor names from vh265.c:3540-3548). So the mcu is NOT spinning or wedged —
it awaits the next parser event, which never comes because the parser core is
frozen (§2) despite lvl=2.16 MB in the FIFO.

**Consequence for the board loop: host-side "wake the mcu" probes are dead ends.
The wall is entirely parser-core-side. The only rung in our port that resets the
parser core is P10** (codec_hevc_p10_recover, :2166) — a faithful hevc_recover()
port incl. SW_RESET3 10-bit pulse + PARSER_CORE_CONTROL/CABAC off-on + full
37-command program re-send + stream-pointer reseed + MBOX re-arm + ACTION_DONE
kick. Its A/B ladder was INVALIDATED by the P4 storm (ROADMAP entry-61/70) —
P10 has never had a clean measurement. Queued as H12.

Vendor recovery-ladder details (for detection-condition parity):
`vh265_check_timer_func` runs every 10 ms (PUT_INTERVAL=HZ/100); trigger =
PARSER_INT_STATUS bit6 (stream empty)==0 && RECEIVER_INACTIVE && display_q empty
&& STREAM_LEVEL > 0x200 — exactly our wall signature. Stage 1 after 30 entries
(~300 ms): error_flag=1 → MBOX1 doorbell → ISR: NAL_SEARCH_CTL manual skip-1 +
config_decode_mode + DEC_STATUS=ACTION_DONE + MAIN_REQ → error_flag=2. Stage 2
after 10 more entries: error_flag=3 → hevc_recover() (vh265.c:7072, called at
7400/7664). Our pswd-timeout + ladder detection is functionally equivalent;
P10 maps to stage 2.

## 4. OPEN — out-of-window imm class (~150 sites, incl. the pre-WAIT staging)

The two instrs before the halt WAIT: `LOAD r9,[0x1810]` → `ST r9,[0x3f01]`
(golden 0x6fe/0x6ff). A full census shows a large structured class of imm16
addresses ≥ 0x1000 that the R2 model (validated only for 0x300–0xfff →
0xc000+imm) never named: reads cluster at 0x1000–0x1fff (0x1810 x12, 0x1804 x6,
0x1c04–0x1c2c, 0x1400–0x1428, 0x1048/0x1088/0x10c0…), writes at 0x2000–0x7fff
(0x3e00 x11, 0x3f00/0x3f01, 0x7849 x55+, 0x7049 x12…). Candidate models:
(a) global VPU byte addresses (0x1800 = VDEC_1 block, 0x3800 = VDEC_HEVC block —
the clusters align suspiciously well); (b) DMEM byte/word extension (R6 already
treated store imms 0x702/0xf02 as DMEM cells); (c) bank bits aliasing the HEVC
window — WEAKENED because 0x810 (MPRED_INT_STATUS) is already read in-window x7
sites, so 0x1810 is not simply that register. Discriminator for a future entry:
cyrozap disasm.py addressing-mode notes + vendor amrisc_regs.h; do NOT poke
these addresses from the board side. Not blocking H12.

## 5. Queue consequences

- H12 NEW (top priority after the P4-fixed rebuild): P10 re-run on clean base.
- H11 unchanged (strobe deletion) — orthogonal, same ko build.
- R8-open: imm≥0x1000 address-space model (offline, next deepening candidate).
