# R23 — dump-guard cell identity adjudication (entry 27, 2026-12-11)

Deepening step closing the live identity collision left by R18/R19/R20: the dump
guard was called "LMEM[0x87] b4" (R18), then "re-reads as 0xc438 HEVC_SHIFT_COMMAND"
(R19), then "bit-4 premise CONFIRMED" (R20) — the three claims are the SAME
instruction read under TWO field conventions, and they disagree on which bit the
guard tests, which is exactly H16's board observable. Inputs: golden (3a18630b),
blob_12 (7add9348), v0.4 fw; vendor + mainline headers; TXHD `secure_apb.h`
recovered this entry; h265ko.dis. Artifact: `scripts/mc_r23_guardcell.py`.
ISA gate re-passed first (file(1)=data, top4==0 ×3 images).

## 1. The collision, precisely

Field conventions in play: `A13 = bits 21:9` (old dis3/R18/R20 extraction) vs
`imm16 = bits 21:6` (R14/R19/R22 extraction). They differ by ×8 plus a 3-bit lane
(bits 8:6 shared with the top of B). The guard family raw word is
`0x8010e88` = op20, A13=0x87, B=4, r=8 → imm16 = **0x43a** (bits 8:6 = 0b010).
Candidate identities:

| model | address rule | guard resolves to | tested bit |
|---|---|---|---|
| M1 (R22 final) | byte = 0xc000 + (imm16 & 0x7fff), lane IN address | 0xc43a = SHIFT_COMMAND byte 2 | **word bit 20** |
| M2 (×8 reading) | word = 0xc000 + (A13<<3), bits 8:6 fold into B | 0xc438 = SHIFT_COMMAND | word bit 4 |

R19 asserted 0xc438 while KEEPING "bit 4" from R18's B — a silent mix of M2
address with M1 naming; nobody had checked that B=4 forces lane=2.

## 2. Model adjudication — M1 wins for the read/test family too

Runtime-named anchors (independent of any static model):

| site | raw | M1 | M2 | runtime story |
|---|---|---|---|---|
| golden 0x770 | op20 [0x300] B=1 | 0xc300 | 0xc300 | DEC_STATUS poll (host st= echo) — tie |
| golden 0x3f0 | op19 [0x418] B=0 | 0xc418 | 0xc418 | STREAM_LEVEL (Dec-9 final-state) — tie |
| **golden 0x3fc** | op19 [0x484] B=8 | **0xc484 PARSER_INT_STATUS** | 0xc480 PARSER_INT_CONTROL | Dec-9 "0x3fc LOAD[PARSER_INT_STATUS 0xc484]" + T7 board obs pis=0x2 stuck |
| **golden/blob_12 0x23** | op19 [0x484] B=8 | **0xc484** | 0xc480 | R14 vector PARSER-IRQ ack "LD 0xc484→RTI" |
| blob_12 0x681 | op19 [0x33c] B=8 | 0xc33c SCRATCH_F | 0xc338 SCRATCH_E | R7/R11 dump preamble reads SCRATCH_F=LMEM_DUMP_ADR (coherent with LMEM_DMA triple at 0x681-0x6a1); M2 would read WAIT_FLAG bit 8 — nonsense there |
| blob_12 0xc301 stores ×35 | op29 [0x8301] | 0xc301 byte-1 | **inexpressible** (0x301 % 8 = 1) | H13 byte-1 step-code channel |

PARSER_INT_STATUS double anchor (0x3fc + vector 0x23, both runtime-named) is
decisive; the H13 byte-lane store family is impossible under M2. One consistent
model across read/test/store classes ⇒ **M1 stands as final** (R22 §1 unchanged).

## 3. Guard identity: HEVC_SHIFT_COMMAND word bit 20 = element_read_data[24]

Guard family census (op20 A13=0x87): golden 133 / blob_12 133 / v0.4 135 sites —
**132/132/134 uniformly at imm16=0x43a B=4** (lane 2 deliberate, not noise) plus
exactly ONE lane-0 site per image (golden 0xfc / blob_12 0xf1 / v0.4 0x130,
identical cascade context: LD SHIFT_COMMAND → test bit 0 → EXTR → echo
DEC_STATUS — a status-report arm).

Field map recovered from TXHD u-boot `secure_apb.h` (same IP: word 0x310e ==
GXL hevc_regs.h HEVC_SHIFT_COMMAND 0x310e == mainline byte 0xc438), now carved
to `external/vendor-regs/secure_apb-hevc-txhd.h` (722 named HEVC_* regs with
bitfields — first public field-level doc of this block):

```
HEVC_SHIFT_COMMAND: [31:28] shift_byte_count[35:32] | [27:20] element_read_data[31:24]
                    | [10] bytealign | [9] signed_element | [8] start_element_read
                    | [7] shift_busy | [6:0] shift_bits
```

⇒ guard tests **bit 20 = element_read_data[24]** (LSB of the upper result byte).
NOT bit 4 (that is shift_bits[4], a command field — the M2 artifact).
Ownership census: ZERO fw writes to 0xc438-3b in all 3 images (§D); vendor host
writes only low-byte commands — h265ko.dis @0x116ec-0x116fc shows the compiled
SEI shuttle `SHIFTED_DATA>>16 → write 0x90 (= (1<<7)|16)` — bits 7+4 only.
⇒ **bit 20 is purely parser-hardware-driven** (element-read result data), never
written by mcu nor by either host's SEI path.

## 4. Guard block re-read (blob_12 0xf26-0xf2b)

```
0xf26 op2a r8 -> [0xc500]      ST r8 to mcu-private latch (spin body)
0xf27 nop
0xf28 op20 [0xc43a] B4 r8      TEST SHIFT_COMMAND bit 20 -> r8
0xf29 op31 -> 0xf26            unconditional spin (WAIT-resume exits at +1)
0xf2a op11 A=9 B=0 r8          ALU on r8 (predicate UNRESOLVED, see §7)
0xf2b op30 -> 0x5e2            conditional branch — 0x5e2 = R11 dump-handler head
```

First DIRECT proof the guard block arms the dump handler (branch target lands
exactly on the window head R11 mapped at 0x5e2-0x6b0). R18's structural
conclusion survives with corrected identity: the dump is armed by a
parser-hardware data-output bit, not by any host command and not by WAIT_FLAG.

## 5. Corrections

- R18 §"gate = LMEM[0x87] bit4": identity WRONG (old A convention) — it is
  0xc438 bit 20; "no bit-op writer anywhere" still true (zero fw writes) and now
  strengthened: also zero vendor-host writes above bit 7.
- R19 §5 "re-reads as 0xc438 HEVC_SHIFT_COMMAND": register RIGHT, bit WRONG.
- R20 §2 "H16 bit-4 premise CONFIRMED": RETRACTED — B=bit-index holds, but the
  lane is address, so B=4 at byte 0xc43a = word bit 20, not bit 4.
- Dec-10 "uCode never reads DECODE_SIZE 0xc35c (ISA-scanned)": the scan used the
  old A convention; under M1 golden 0x3ee `op19 [0x35c]` IS a DECODE_SIZE read
  (idle-poll head; value → ST 0xcd00 private latch at 0x3ef = snapshot, not a
  watermark gate). T3's DEAD verdict likely stands but the "never reads" claim
  needs a re-audit pass (queued residue §7).

## 6. Consequences (queue)

- **H16 REWRITTEN** (below in RE-ROADMAP): observable moves from "0xc438 bit 4"
  to "0xc438 bit 20 (0x100000)"; read-only, in-session, board-D-wifi — same probe, right bit.
- H3: a v0.4 park at 0x10ac/0x10d6 (dump executed) now has a named trigger —
  read 0xc438 immediately on such a park; bit 20 set = element-read data armed
  the guard = parser flagged real payload in the upper result byte.
- R13 "SHIFT_STATUS-hi" copy family: the lane-0 cascade arm tests bit 0
  (shift_bits[0]) — sibling step-code source naming may deserve a re-check.

## 7. Residues (offline, low priority)

- op11 A=9 B=0 predicate semantics (SUB? CMP?) — decides whether dump arms on
  bit20==1 or on a 4-bit field == 9; needs the ALU flag model (R12 cc work).
- op20 bit-order assumed LSB-indexed within the addressed halfword.
- TXHD→GXL field-map transfer (word-index match is strong but cross-generation).
- DECODE_SIZE read re-audit at golden 0x3ee / blob_12 / v0.4 counterparts.
