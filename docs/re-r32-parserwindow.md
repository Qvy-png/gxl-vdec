# R32 — parser-core window (0xc400-0xc4ff) full census: H15 per-register semantics

Deepening step (checklist R0-R31 closed). Target: the parser-core window is
exactly the resource set H15 wants to sample at the wall, but until now its
registers had only fragmentary semantics (R8/R15/R28 partial). This entry
censuses EVERY mcu access to the window across the 3 fw images under the
corrected M1 masked-byte model + R28/R30 opcode classes, names each register
via vendor hevc_regs.h + TXHD secure_apb field map, classifies direction and
role (gate / shuttle / staging / strobe), and converts H15 from "read the
window and see" into a per-register expectation table.

Scripts: `scripts/mc_r32_parserwindow.py` (census + H15 detail + GATE scan +
STw value decode), `scripts/mc_r32b_fetch.py` (CMD_FETCH transaction shape +
LI 0x1000 consumer trace). ISA gate re-passed first (file(1)=data, top4==0
×3, md5 pins 3a18630b/7add9348/e6d0e1ae ✓). Runtime cross-check: 1271-sample
mpc corpus / 24 distinct pcs (R16 dirs).

## 1. Census table (words touched: 41; LD=word read, TEST=bit-test, STxx=write class)

| word | name | golden | blob_12 | v0.4 | role verdict |
|---|---|---|---|---|---|
| 0x3100 | PARSER_VERSION | ST28/29/2a ×26 | ×27 | ×28 | mcu byte-lane kicks (H6 alias) |
| 0x3104 | STREAM_WR_PTR | — | LDr1 | LDr1 | parser-side feed watermark read (blob_12+ only) |
| 0x3105 | STREAM_RD_PTR | LDw1,ST29,ST2c | same | same | rd mirror, replayed |
| 0x3106 | STREAM_LEVEL | LDw3,ST2d2 | same | same | buffer-level gate (0x714 HOT) + cmd port (0x4e0) |
| 0x310b | SHIFT_STATUS | LDw5,STw1 | same | LDw6,STw2 | startcode-search status; v0.4 preamble RMW |
| 0x310c | SHIFTED_DATA | LDw120 | same | LDw122 | VLD refill pop (hot window) |
| 0x310d | SHIFT_BYTE_COUNT | LDw3 | same | LDw5 | consumed-bit position; +1 v0.4 live read @0x781 branch-near |
| 0x310e | SHIFT_COMMAND | STw20,TEST133 | same | TEST135 | R23/R28/R29 confirmed exactly |
| 0x310f | ELEMENT_RESULT | LDw3 | same | same | element-read result, staged → DMEM 0xff03 |
| 0x3110 | CABAC_CONTROL | LDw11,STw6 | same | STw7 | CABAC re-init port (v0.4 preamble +ST 0x1) |
| 0x3111 | SLICE_INFO | LDw3,STw4 | same | same | read-modify-write latch (self-copy @0x27a/27d) |
| 0x3113 | PARSER_CORE_CONTROL | ST2d2 | +ST26/27 | +ST26/27 | **mcu DISABLES parser core** (§4) |
| 0x3114 | CMD_FETCH | STw2(0x8000),ST2a1 | same | same | **write-only strobe** (§2) |
| 0x3115 | CMD_STATUS | — | — | — | ZERO mcu accesses (R8 re-confirmed; earlier "other30" hits were branch displacements) |
| 0x3116 | LCU_INFO | LDw2,STw2 | same | LDw3 | LCU coords (uiLin/uiCol/EOP per TXHD); staged → 0x13849/0x13864; v0.4 +CPU_TRACE export @0x30e→0xc209 |
| 0x3117 | HEADER_INFO | LDw4,STw4 | same | same | self-copy + latch replay; v0.4 gains HOT site 0xf2e (done path) |
| 0x3118/9 | RESULT_0/1 | ST2d2 / STl16 | +ST29 | STl16 | **mcu→parser cmd-byte ports, never read** (§3) |
| 0x311e | CABAC_LEFT_INFO | LDw1,TEST2 | same | same | pure parser output; LD→ST 0xcc80 (CSP export, R27 anchor); v0.4 redirects → 0xd180 engine |
| 0x3121 | PARSER_INT_STATUS | LDw3,TEST2 | same | TEST3 | bit0 startcode(INV)/bit1 cmd_done/bit2 dec_done/bit6-7 stream_empty (TXHD); staged → 0xef40 (0x3f1 HOT) + 0xfd01 |
| 0x3124 | PARSER_LCU_START | STw2,ST2d1 | same | +ST2a1 | **LCU commanded before every fetch strobe** (§2) |
| 0x3126 | QUANT_READ | — | ST2d2 | ST2d2 | golden NEVER touches; cmd-byte port (0x63) §3 |
| 0x312b | MANUAL_CMD | LDw2,STw2 | same | same | injection 0xa41f ×2 + poll LD→branch (§2) |
| 0x312c-e | MEM_RD/WR_ADDR, MEM_RW_DATA | STw2/STw3/LDw2+STw2+TEST1 | same | same | parser-internal-memory shuttle, cells 0x100↔0x240, INSIDE live STREAM_RD-ack service (§2) |

## 2. The wall-adjacent transactions, decoded

- **CMD_FETCH = pure strobe**: shape `LDB r8,[0xc03b] → ST26 r8,[0xc21e/f] →
  ST r8,[0xc490] (LCU_START) → LI r7,0x35/0x36 (step code) → LI r8,0x8000 →
  ST r8,[0xc450]` (golden 0x13d/0x2f1, blob_12 0x12f/0x2e5, v0.4 0x16e/0x335).
  TXHD 0x3114: bit15 = start_cmd_fetch/**fetch_busy** (W/R alias), bit14
  parser_cmd_ready, [11:8] cmd_fetch_status RO, [7:0] cmd_fetch_addr.
  **R8's "CMD_FETCH polled at 2 sites (LI 0x1000 mask → LOAD)" is CORRECTED**:
  zero LDs exist; the LI 0x1000 is an unrelated LMEM staging constant in the
  VLD block (consumer trace: feeds op2b, not a fetch decode). The parse-event
  echo is the constant dispatch-arm write (R15 §2 second half stands).
  ⇒ H15 upgrade: reading 0xc450 at park is a DIRECT fetch-engine probe
  (busy/ready/status/addr in one word) — and 0xc490 = last commanded LCU idx.
- **MANUAL_CMD injection** (R28) confirmed exactly ×2 sites/image:
  `LI r9,0xa41f → ST [0xc4ac] → LD [0xc4ac] → branch` (blob_12 0x29a/0x2aa).
  Park discriminator unchanged: 0xc4ac == 0xa41f ⇒ injection pending.
- **MEM shuttle is LIVE at the wall**: inside the STREAM_RD-ack service
  (blob_12 0x3f6-0x411, adjacent to HOT 0x3f1): ST WR_ADDR=0x100 → TEST
  RW_DATA bit0 → ST RD_ADDR=0x100 → ST WR_ADDR=0x240 → LD/ST RW_DATA pair →
  ST RD_ADDR=0x240 → ST WR_ADDR=0x100 → LD/ST RW_DATA → SLICE_INFO
  read-modify-write. Parser internal-memory cells 0x100/0x240 swapped.
  ⇒ H15: at park expect 0xc4b0/0xc4b4 ∈ {0x100, 0x240} (shuttle phase) and
  0xc4b8 = last shuttled word.
- **CABAC_LEFT_INFO → CSP export** runtime-confirms R27's status-export model
  at blob_12 0x2b5 (LD 0xc478 → ST 0xcc80); v0.4 redirects the same LD to
  engine write 0xd180 = real H3 delta in a live region.

## 3. RESULT_0/1 + QUANT_READ + STREAM_LEVEL byte ports = mcu→parser COMMAND service

Cold-region block (blob_12 0x4c0-0x50f) shows the per-command shape:
`LI r9,<cmd byte> → op1c r11,IRQ9 (mask) → op1d r11,IRQa (unmask) → ST2d
r9,[<port byte>] → LD r9,[0xc049] → b -4 (spin)` — spin exits via the
cmd_done IRQ branch-squash (R16/R17 model), then `LD [0x13c90] → op08 →
ST LMEM_DMA_ADR 0xcd44; LI count → 0xcd48; LI 0xc300 → 0xcd40 CTRL; readback;
ST2f 0xfe01`. Command bytes: 0x19→RESULT_0 b2 (×2), 0x05→STREAM_LEVEL b0,
0x63→QUANT_READ b1 (blob_12/v0.4; golden has no QUANT_READ commands).
⇒ These registers are INPUTS (commanded opcodes), NOT parser outputs — H15
readback of them = "which command the mcu last issued", and the spin sites
0x4c7/0x4e2/0x4f9 are park candidates that NEVER appear in the corpus
(cmd_done always fired historically — a capture there would be new wall info).

## 4. mcu owns a parser-core DISABLE path

PARSER_CORE_CONTROL 0xc44c byte-0 STs write **0** (parser_core_enable=0 per
TXHD bit0) at blob_12 0x9e5/0x9f9 (r11=0), each in an error arm (step codes
r9=0x1/0x2/0x3, jump to echo arm 0x26a). The mcu can kill the parser core but
never enables it (enable = host init). H12/P10 note: vendor-side recovery
must re-enable from the host; the mcu's own "give-up" path already left the
core disabled if step codes 1-3 were ever staged.

## 5. v0.4 preamble REPROGRAMS the parser front-end — R21 §4 CORRECTED

R21 called the preamble 0x6f-0x8f block "observation-only, zero host-visible
writes". FALSE under the corrected model: v0.4 writes SHIFT_STARTCODE=0x100
(@0x76), SHIFT_EMULATECODE=0x300 (@0x78), PARSER_INT_CONTROL |= 0x69400091
(RMW @0x7b-0x80 — the exact R4 host INT_CONTROL value), SHIFT_STATUS RMW
(@0x81-0x84), SHIFT_CONTROL=0xe5 (@0x86), CABAC_CONTROL=1 (@0x88),
PARSER_IF_CONTROL=0x25 (@0x8a — matches our prot_init replica). golden/
blob_12 have NONE of these word writes (census: 0x3109/0x310a STw only v0.4).
⇒ H3 gains a **boot-completion witness**: after a v0.4 load, host reads of
0xc420/0xc424/0xc428/0xc440/0xc488 should show those constants (values
persist; same class as R30's 0xcc10=0xfff9 witness). Risk re-upgrade: v0.4
self-initializes parser state the host believes it owns — idempotent for
INT_CONTROL/IF_CONTROL (same values), NEW for STARTCODE/EMULATECODE/
SHIFT_CONTROL/CABAC_CONTROL (host never writes them on our path).

## 6. R22 §6 residue CLOSED: 0x13c90 producer found

blob_12 @0x29 and v0.4 @0x92 (both boot preamble): `LD [0xc30c SCRATCH_3] →
ST [0x13c90]` — the host-written SCRATCH_3 is staged into the DMEM cell that
§3's service later feeds into LMEM_DMA_ADR. golden has NO writer (reads
0x13cbc only @0x763). 0x13cbc: ZERO fw writers ×3 images, read by all three
⇒ hardware-filled DMEM cell — proves a parser→mcu-DMEM write path exists
(RPM-via-DMEM class), consumer = same LMEM_DMA_ADR feed block.

## 7. Staging-vs-register adjudication for op24/25 window hits

bit15 pairing per masked byte: STREAM_START_ADDR lane0 = ALL bit15-set
(14-16 sites = R22 SKIP_CFG replay class); 0xc409/0xc424 = PAIRED clear+set
with snapshot values (SBC/SCRATCH copies) = flight recorder, not register
programming; 0xc426/0xc428 all-set. Runtime arbiter added to H15: read
0xc424 at park — value ≈ SHIFT_BYTE_COUNT ⇒ staging writes DO land in the
register window (re-open R30 §6); value startcode-like ⇒ DMEM-only, M1 band
claim for op24/25 small imms needs a lane carve-out.

## 8. Queue actions

- **H15 AMENDED** (in place): poll set += 0xc450 full word, 0xc490, 0xc410,
  0xc4b0/0xc4b4/0xc4b8, 0xc44c; per-register expectations per §1-§3; RESULT_0/1
  + QUANT_READ reclassified as command inputs.
- **H3 AMENDED** (in place): v0.4 boot witness (§5) + parser self-reinit risk
  note + CABAC_LEFT_INFO→0xd180 redirect delta (§2).
- No new board hypothesis (R5 hygiene); no board state touched.
