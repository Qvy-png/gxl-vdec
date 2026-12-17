# R33 — TXHD HEVC_PARSER field map: pcst substate decoded, MANUAL_CMD = CABAC manual port, MEM shuttle cells named (entry 37, 2026-12-11)

Deepening step (checklist R0–R32 closed). Target: the parser-core register block
`0x3110-0x313f` in `external/vendor-regs/secure_apb-hevc-txhd.h` — recovered in R23
but only three registers had been mined (SHIFT_COMMAND, ELEMENT_RESULT, INT_STATUS).
The block is the FULL field map of the parser IP: word-index parity with GXL
re-confirmed (0x3111→0xc444 … 0x312e→0xc4b8). Scripts: `mc_r33_parserfields.py`
(census + pcst decode), `mc_r33b_ctx.py` (context dumps), `mc_r33c_manual.py`
(corrected-direction disasm of the injection + shuttle sites).

## 1. CMD_STATUS (0xc454 = pcst) substate FINALLY NAMED — closes R15 §6/R16 residue

TXHD: `[31:16] parser_cmd | [9:5] parser_function | [4:0] cmd_status`.
The "substate lo-16 unmodeled" carried since R15 is two named 5-bit fields:

| pcst | ×count | cmd idx | parser_command[5:0]=cmd16[15:10] | function | cmd_status |
|---|---|---|---|---|---|
| 0xa41f03e0 | 302 | 34 (arg LIVE 0x0E→0x1F) | 0x29 | **31 (0x1f = max)** | **0** |
| 0x84100013 | 28 | 26 | 0x21 | 0 | 19 |
| 0xfc000000 | 17 | 35 (END) | 0x3f | 0 | 0 |
| 0x84010036 | 10 | 1 (healthy) | 0x21 | 1 | 22 |

Cross-validation: `parser_command = cmd16[15:10]` reproduces R8's independent
"frozen mid op-0x29" reading from the same bits. Wall signature = function 31
(max of field) + status 0 while cmd = saturated opA-sm1. cmd_status value
semantics (0/19/22) = parser RTL residue, but the FIELDS are now named and the
H15 tracer can decode pcst programmatically instead of pattern-matching 4 hex words.

## 2. MANUAL_CMD (0xc4ac) = CABAC context-bin decode port; injection CONFIRMED = the wall command

TXHD write map: `[24:16] context_addr for dec_Bin | [15:0] parser_cmd`.
TXHD read map: `decodeBin(31) decodeBinEP(30) decodeBinTrm(29) decodeBinBit(28)
parser_command(27:22) cabac_context_ready(21) cmd_status(20:16) manual_data(15:0)`.

Corrected-direction disasm (op18=ST/op19=LD per R28) shows the shape is
byte-parallel ×3 images, TWO arms each, in the dispatch-preamble region:

```
LI   r9, 0xa41f
ST   r9 -> MANUAL_CMD 0xc4ac     ; parser_cmd=0xa41f, context_addr=0
LD   r9 <- MANUAL_CMD 0xc4ac     ; readback (bin/ready/status fields)
BR1  -> {MEM-shuttle service | VLD-refill window}
```

(blob_12 0x299-0x29e→0x409 and 0x2a9-0x2ae→0x6f0; golden 0x2a6/0x2b6; v0.4 0x2de/0x2ee.)

- **R15 §4 "LI 0x1483" was the old A[21:9] field misread: 0xa41f>>3 = 0x1483.
  R28's 0xa41f reading CONFIRMED** — the mcu injects EXACTLY the wall command
  (opA sm1 arg 0x1F) through the parser's manual command port, ctx_addr=0
  (no op1b OR<<16 feeder at any site ⇒ context_addr never nonzero).
- Second arm's branch target = the VLD-refill WAIT window (0x6f0/0x6fe/0x6d0) =
  the wall-hot spin ⇒ the re-injection is ON the live wall path, not a cold
  debug knob. This is the mechanism behind R17's "mcu faithfully re-serves dead
  upstream resources" — it re-serves via MANUAL_CMD, not via DEC_STATUS.
- H15 discriminator REFINED: at a p9-class park, 0xc4ac readback must be decoded
  per the READ map (not compared to 0xa41f naively): expect parser_command[27:22]
  == 0x29 and cmd_status[20:16] fields; `cabac_context_ready(21)` is the
  handshake bit the mcu's LD feeds.

## 3. MEM window (0xc4b0/4b4/4b8) address map — shuttle cells NAMED

TXHD: read port `0-255 stream_fifo(128×64) | 256-319 context_mem(256×7) |
320-448 parser_cmd_mem`; write port same fifo/context + `512-640 parser_cmd_mem`.
The R32 cells 0x100/0x240 = **context_mem[0]** and **cmd_mem_WR bank cell 64**
(verified ×3 images: both ports receive both cells ⇒ the read port accepts the
write-bank alias, header comment is per-port typical range).

Live shuttle sequence (blob_12 0x3f5-0x414, inside the STREAM_RD-ack service,
corrected directions): ST DEC_STATUS-value → context_mem[0]; WAIT; RD←ctx0,
WR←cmd64, LD×2 (values discarded into r9 ⇒ drain/side-effect reads); WAIT;
RD←cmd64, WR←ctx0, LD×2; LD SLICE_INFO → DMEM 0x1189 snapshot.
⇒ the mcu pokes the current DEC_STATUS command INTO the parser's CABAC context
array and drains cmd_mem cell 64 — a handshake-token path through the CABAC
context memory, not a data copy. Purpose of the ctx0 token = RTL residue.

## 4. SKIP_CFG named — the program is an HEVC slice-header parser with conditional resume

TXHD: SKIP_0 = `SaoOffData(b15:8)=9, SaoMerge(b7:0)=11`; SKIP_1 =
`slice_type I→15, P→20, B→20, RET→27`; SKIP_2 = `pred_mode INTRA→16,
INTER→25, RET→27`. All targets land on real program indices (R15 §3 index
reading CONFIRMED by field names). Notable: the INTER skip target idx 25 is
`0xA800 opA-sm2` — the opA family sits at the grammar join points, consistent
with R15's "opA = loop/counter" reading; the wall idx 34 opA-sm1 is the one the
slice_type/pred_mode paths converge toward before END.

## 5. PARSER_INT_CONTROL 0x69400091 decoded (R4 value) — the mcu wake contract

`[31:29] stream_buffer_empty_int_ctl=3, [28:26] stream_fifo_empty_int_ctl=2,
bit24 stream_buffer_empty_int_amrisc_en, bit22 stream_fifo_empty_int_amrisc_en,
bit7 dec_done_int_amrisc_en, bit4 startcode_found_int_amrisc_en`.
⇒ the parser's stream-empty watermarks IRQ the AMRISC directly — the interrupt
contract behind the STREAM_RD-ack service (§3) and R17's wall-spin naming.
PARSER_INT_STATUS bit6 = `stream_empty_int_amrisc` — R8's vendor-watchdog
"empty_flag" is now the named field (bit0 startcode_found ✓ R31 invert model).

## 6. Direction census adjudication (mcu LD/ST per parser-window reg, ×3 images)

- CMD_FETCH: LD=0 ST=2 ⇒ R32 write-only-strobe model RE-CONFIRMED under the
  new field map ([15] start_cmd_fetch/fetch_busy, [14] parser_cmd_ready,
  [13] pre_parser_cmd_ready, [12] do_not_wait_if_busy, [11:8] status RO, [7:0] addr).
- CORE_CTRL: ST-only ⇒ R32 "mcu can kill but not start the parser core" stands.
- LCU_INFO: LD×2 + snapshot→DMEM 0x7849 (flight recorder); v0.4 LD×3.
  TXHD fields [31] end_of_picture, [30] uiLeft, [29] uiTop, [28] uiTopRight,
  [23:12] uiLin, [11:0] uiCol ⇒ **H15 += LCU_INFO read = wall POSITION witness**
  (uiLin tells where in the picture idx-34 died — first way to localize the wall
  spatially; compare vs LCU_START 0xc490 last-commanded).
- CABAC_CONTROL 0xc440: LD×11 ST×6 (cabac_enable b0 — host prot_init writes 1 ✓).
- CABAC_LEFT_INFO 0xc478: LD×1 = R27's CSP export source ✓.
- QUANT_READ/RESULT lanes: ST-only, ZERO LDs ⇒ R32 command-port classification
  holds directionally, BUT TXHD marks QUANT_READ Read-Only with marker bits
  [7]/[15]/[23]=1'b1 (quant_Y[5:0]/U[13:8]/V[21:16]) ⇒ GXL-transfer caveat
  (R23 residue class): H15 read of 0xc498 settles — marker bits set ⇒ RO output
  and the mcu's lane writes are no-ops; clear ⇒ GXL drifted, command-port wins.
- HEADER_INFO (parsed amp/merge/ref_idx fields) LD×4 ST×4 — mcu both seeds and
  reads parsed SPS/slice fields; SLICE_INFO LD×3 ST×4.

## 7. Consequences for the queue

- H15 amended in place: pcst field decode (fn/status), MANUAL_CMD read-map
  interpretation, LCU_INFO position read, QUANT_READ marker-bit arbiter.
- H12/P10 note: the mcu's own re-serve channel is MANUAL_CMD (§2), so P10's
  host-side 37-cmd program re-send via CMD_WRITE is COMPLEMENTARY, not
  duplicative — P10 also re-arms the program memory the §3 cmd_mem drain
  touches.
- No new board hypothesis (R5 hygiene); no board state touched.

## 8. Residues (offline-open, low priority)
- cmd_status code semantics (0/19/22) and parser_function vocabulary (0/1/31).
- Why DEC_STATUS value is tokened into context_mem[0]; cmd_mem cell 64 identity
  (program is only 37 words); double-read (drain vs poll) semantics.
- RESULT_2/3 + RESERVED_27 zero mcu sites ×3 (consistent with R32).
