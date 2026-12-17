# R31 — TXHD→GXL field-transfer audit + op20 bit-order pinning

Entry 35 (2026-12-11), hevc-re work log. Deepening step (checklist R0–R30 closed).
Closes the carried residues: R19/R23 "TXHD→GXL field transfer" and R23
"op20 bit-order assumption". Scripts: `scripts/mc_r31_fieldmap.py`,
`scripts/mc_r31b_ctx.py`.

## 0. Inputs + ISA gate

Images: golden `~/Code/amrisc-re/gxl_hevc.bin` (md5 3a18630b), blob_12
`~/Code/tvbox-extract/mc_blobs/blob_12_0x5a0a3a00.bin` (7add9348), v0.4
`fw/gxl_hevc_v0.4_2025.bin` (e6d0e1ae). Gate re-passed ×3: file(1)=raw data,
top4==0 for every word in extent (0 bad / 4096, 4096, 0x10d7).

Header corpus: GXL vendor `external/vendor-regs/hevc_regs.h` (675 named words,
word-index ×4 = host byte addr: 0x310e→0xc438), TXHD `secure_apb-hevc-txhd.h`
(722 regs with bitfields), vendor host source `~/Code/amrisc-re/vh265.c`,
symbolized vendor ko `~/Code/tvbox-extract/h265ko.dis`.

## 1. The TXHD "map contradiction" is two adjacent registers — R23 naming STANDS

`secure_apb-hevc-txhd.h` carries TWO field maps that look contradictory only if
mis-anchored: the `[27:20]=element_read_data[31:24], [10] bytealign, [9]
signed_element, [8] start_element_read, [7] shift_busy, [6:0] shift_bits` map
belongs to **HEVC_SHIFT_COMMAND (0x310e)**; the `31:8 element_read_data[23:0],
7:2 element_read_length, 1:0 element_read_state` map belongs to the NEXT word,
**HEVC_ELEMENT_RESULT (0x310f)**. The 32-bit element-read result is split:
high byte in SHIFT_COMMAND[27:20], low 24 bits in ELEMENT_RESULT[31:8].
R23's guard naming (bit 20 = element_read_data[24]) was read off the correct
register. No contradiction to resolve — documentation artifact only.

## 2. TXHD→GXL field transfer: CONFIRMED by the mcu's own element-read transactions

Decisive evidence is behavioral, not header-based. In ALL THREE images, byte-
parallel, the mcu issues element-read commands and immediately consumes the
result register:

| image | command ST → SHIFT_COMMAND | result LD ← ELEMENT_RESULT |
|---|---|---|
| golden | 0x278 (0x180), 0x27f (0x380), 0xae2 (0x180) | 0x279, 0x280, 0xae3 |
| blob_12 | 0x26b (0x180), 0x272 (0x380), 0xaac (0x180) | 0x26c, 0x273, 0xabd |
| v0.4   | 0x2ab (0x180), 0x2b2 (0x380), 0xb17 (0x180) | 0x2ac, 0x2b3, 0xb18 |

Values decode exactly against the TXHD SHIFT_COMMAND map: 0x180 =
start_element_read+strobe, 0x380 = +signed_element, 0x480 = +bytealign (the
fourth ST class, seen at golden 0xfa/blob_12 0xef/v0.4 0x12e). ELEMENT_RESULT
(0xc43c) is READ ×3/image, NEVER written — parser-hardware-driven result, and
host-readable. The element-read block exists on GXL and the fw uses it.

Cross-check with the vendor host: vh265.c `process_nal_sei` (payload_type 137,
MASTERING_DISPLAY_COLOUR_VOLUME) reads `SHIFTED_DATA >> 16` then writes
`(1<<7)|16` = 0x90 and `(1<<7)|8` = 0x88 to SHIFT_COMMAND — bit-identical to
the mcu's own 0x90/0x88 ST values (R28/R29 census). Bit 7 = shift strobe,
[6:0] = shift_bits on GXL, same as TXHD. h265ko.dis @0x116ec is the same
shuttle compiled. Transfer CONFIRMED for 0x310e/0x310f and consistent for the
neighborhood (0x310b SHIFT_STATUS, 0x3121 PARSER_INT_STATUS — see §3).

## 3. Bit-order model: PINNED = byte-lane LSB-first, B bit3 = invert modifier

Full (lane, B) census of op20/op1f bit-test sites (golden/blob_12/v0.4):
per lane L the B values are exactly **{2L, 2L+1, 2L+8, 2L+9}** — e.g. blob_12
lane3: {6:35, 7:19, 14:30, 15:1}. Consequences:

- **MSB-first (bit = 8*lane + (7−B)) is DEAD**: PARSER_INT_STATUS sites carry
  B=8 at lane 0 → bit −1. Impossible.
- **Naive LSB-first (bit = 8*lane + B) is DEAD**: lane-3 B=14/15 sites (31 in
  blob_12) → bits 38/39 of a 32-bit register. Impossible.
- **M-D: bit = 8*lane + (B & 7), B bit3 = polarity/invert modifier** scores
  **135/135, 135/135, 138/138** defined-field coverage on every TXHD-mapped
  register tested — the ONLY surviving model at 100%. The two sites that kill
  the alternatives (M-W word-addr `bit=B+2*lane` and mod-32 wrap, both
  133/135) are exactly the PARSER_INT_STATUS B=8 tests: M-D maps them to
  **bit 0 = startcode_found_int, inverted** — and the context fits perfectly:
  the adjacent vector entry (blob_12 0x283-0x287) masks IRQ 0
  (`LI 0xfffe → ST.w [0xcc10] MCPU_INTR_MSK → RTI`), and the service branches
  `b.cond → 0x3fe` (the R10-anchored idle WAIT) = "if startcode NOT found →
  go wait". Polarity semantics corroborated.

Structural support: 0/226 distinct (byte, bit) pairs are tested under BOTH
polarities in any image (pos-only ≈118, inv-only ≈107) — each check has one
purpose; INTR_MSK tests are uniformly inverted ("is IRQ unmasked"), the guard
family uniformly positive.

**Guard adjudication: [0xc43a] B=4 → SHIFT_COMMAND word bit 20 =
element_read_data[24] — R23/H16 observable UNCHANGED (0xc438 & 0x100000).**
All 132/132/134 guard sites carry bit3 clear = positive test. The
"op20 bit-order assumption" residue is CLOSED.

## 4. New mechanism naming + consequences

1. **The dump guard tests the mcu's OWN element-read result bit.** Guard block
   (blob_12 0xf28 TEST → 0xf29 self-spin → RTI-resume 0xf2a sample-store →
   0xf2b b.cond→0x5e2 dump head) sits in the done-service; the element-read
   cluster 0x26a is entered by cond-branches from the 0xaa4-0xac0 region where
   TEST [0xc43a] B=4 sites flank the command writes (0xaaa before, 0xab3/0xabb
   after). So bit 20 = data bit 24 of the last element read — the dump fires
   on a PARSED-VALUE condition, not an "anomaly latch". H16's park-time read
   of 0xc438 full word remains the right observable and additionally
   discriminates the (minority) M-W reading: bit 20 vs bit 8
   (start_element_read) — full-word log covers both.
2. **H15 poll set += ELEMENT_RESULT 0xc43c** (read-only, in-session): the
   element-read result register is live per §2 and may name what the wall
   command waits on; also += PARSER_INT_STATUS 0xc484 full word — runtime
   arbiter for §3 residual (bit 0 vs bit 8 toggling with parser feed state).
3. Historical re-map note: any prior entry reading a B≥8 test site as bit
   8*lane+B (M-A) is superseded — re-map to 8*lane+(B−8) inverted. Sites
   checked: PARSER tests (§3), INTR_MSK sweeps, AMR1/AMR2_INT sweeps
   (e.g. blob_12 0x107-0x10a = INT8 bits {0,10,20,30} inverted). No prior
   verdict depended on a B≥8 naming except via the guard (B=4, unaffected).
4. Curiosity (no action): the "1 lane-0 status arm/image" is TEST [0xc438] B=0
   = shift_bits[0] — odd but harmless.

## 5. Residues

- B-bit3 = invert is corroborated but not airtight offline (mod-32 wrap survives
  at 133/135); H15 full-word 0xc484 read at park is the runtime discriminator
  (see §4.2).
- INTR_MSK tested at bit 30 (M-D) while op1c/op1d ids max at 0x18=24 — mask
  register may be wider than used IRQ ids; benign.
- What element the parse-service reads (which CABAC/slice field lands in
  element_read_data) = parser RTL; only the tracer can name it via 0xc43c.
