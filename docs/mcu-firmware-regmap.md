# GXL HEVC MCU firmware — DOS-register access map + parse-handshake sites

Generated 2026-12-10 (tick 46, host-side, both boards blocked) from the
**16 KB GXL slice** of `~/.hermes/cache/scratch/hevc-re/gxl_hevc.bin` with
`scripts/mcu_scan.py` (ISA model per skill Dec-7-2 notes: 28-bit instrs,
op=(w>>22)&0x3f, imm16=(w>>6)&0xffff, bit15=write flag, memory operands are
BYTE offsets from 0xc000; read ops 0x18/0x19/0x20, write ops 0x24-0x2f;
only word-aligned imm treated as a register access).

## Headline findings

1. **PARSER_CMD_STATUS (0xc454) is NEVER accessed by the MCU.** Zero reads,
   zero writes in the whole 16 KB image. It is a pure host-side diagnostic
   of the parser command FIFO (the earlier `addrs.py` "mcu[0x115] x1" hit was
   a false positive of the superseded word-index model — op 0x1f with small
   odd imm is an ALU instr, not a load).
   => pcst values (a41f03e0 / 84100013 / fc000000) describe the PARSER CORE,
   not MCU state; decoding them further cannot reveal what the MCU waits on.
2. **The MCU's parse-command handshake = read PARSER_CMD_FETCH (0xc450),
   exactly twice: instrs 0x13d and 0x2f1.** Both sites sit in near-identical
   blocks (two instances of one routine — likely parse-start and decode-start
   dialects):
   - read PARSER_LCU_INFO (0xc458) at 0x132 / 0x2e8
   - read PARSER_LCU_START (0x490) at 0x138 / 0x2ec
   - LI r?,0x8000 then read CMD_FETCH (0x13c-d / 0x2f0-1)
   - after the fetch the paths CONVERGE at 0x2f2: store to SCRATCH_0
     (DEC_STATUS echo, 0x2f3) then branch to 0x703.
   Both sites also share a branch target 0x8f7 (SCRATCH_14/SCRATCH_H region
   housekeeping, then 0x882/0x915 tails).
   => CMD_FETCH is the ONLY parser-command register the MCU consults; the
   parked-side STARVE recipe re-commanding decode is consistent with pulling
   the MCU back through this handshake.
3. **The STARVE mpc gate window [0x6e8,0x701] is now explained**: 0x6d5-0x6e7
   is the VLD shift-refill loop (read SHIFTED_DATA 0xc430, write shift-count
   halfword 0xc43a, exits via 0x6ea), 0x6f5-0x6fc reads SHIFTED_DATA +
   SHIFT_COMMAND (0xc438). mpc hot in 0x6f1-0x6f3 = **MCU blocked in the
   bit-extraction loop waiting for the parser shift engine to deliver** —
   exactly the "parser PFIFO stops feeding mid-command" open bug. The gate
   was empirically right; now it is mechanistically right.
4. Full access map (aligned mem ops, 0xc300-0xc500 window):

| reg | R | W | notes |
|---|--:|--:|---|
| SCRATCH_0 (DEC_STATUS) | 21 | 44 | echo traffic, matches Dec-7 note |
| SCRATCH_1 (RPM/DECODE_INFO) | 11 | 3 | |
| SCRATCH_E (WAIT_FLAG) | 2 | 0 | host-only control, MCU never writes |
| SCRATCH_J (CUR_NAL) | 7 | 0 | |
| PARSER_VERSION (0xc400) | 0 | 19 | MCU writes kick-value reg |
| STREAM_STATUS (0xc408) | 0 | 16 | MCU latches stream flags, never reads |
| DECODE_SIZE (0xc41c) | 0 | 0 | NOT touched by mc — pure host reg |
| SHIFT_STATUS | 6 | 0 | |
| SHIFTED_DATA | 120 | 0 | VLD hot loop |
| SHIFT_BYTE_COUNT | 3 | 0 | 0x49, 0x754, 0x7e0 |
| SHIFT_COMMAND | 21 | 0 | + writes via 0x43a halfword |
| CABAC_CONTROL | 17 | 0 | |
| PARSER_CMD_FETCH | 2 | 0 | 0x13d, 0x2f1 — see (2) |
| PARSER_CMD_STATUS | 0 | 0 | never — see (1) |
| PARSER_LCU_INFO | 4 | 0 | |
| PARSER_LCU_START | 3 | 0 | |
| PARSER_INT_STATUS | 5 | 0 | MCU polls parser IRQ state |
| PARSER_PICTURE_SIZE | 4 | 0 | |

## Consequences for the port / next board experiments

- pcst is a parser-FIFO mirror: `fc000000` = END cmd reached (parser program
  complete, awaiting re-arm) — consistent with class-B wall (MCU alive,
  DEC_STATUS stale). `a41f03e0` = frozen mid-command (lower u16 op 0x0f
  cnt 0x38 executing, upper queued). No further bit-decoding value.
- **NEW bounded board candidate (P11)**: at the parked a41f03e0 freeze, pulse
  PARSER_CMD_FETCH (0xc450) — the skill's earlier negative result was
  measured under cap4/wrong park signature; the firmware map shows CMD_FETCH
  is the MCU's only parser-command poll, so a host fetch-pulse at the parked
  side is a DIFFERENT probe than the done-path pulse. Gate behind pswd
  exhaustion like P10, one-shot, A/B param. Board-blocked until .104 returns.
- DECODE_SIZE never read by mc => P7's dsz inflation observation is fully
  host-side bookkeeping; mc watermark logic keys off SHIFT_BYTE_COUNT/
  STREAM registers instead.
