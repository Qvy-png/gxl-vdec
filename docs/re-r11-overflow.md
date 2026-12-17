# R11 — v0.4 overflow region 0x1000–0x10d6: exact disassembly + provenance (RE entry 15)

H3-addendum-designated deepening step ("the 0x1000-0x10d6 overflow region can now be
exactly disassembled offline BEFORE the roll — predict which handlers it feeds, sharpen
the park-signature expectations"). Script: `scripts/mc_r11_overflow.py`.

## Method + ISA gate (critical rule)

- `file(1)` on all three blobs = raw `data` (no MIPS/any ELF header — flat AMRISC images).
- ISA re-verified BEFORE disassembly: top4==0 invariant holds 4096/4096 (golden),
  4096/4096 (blob_12), 9216/9216 (v0.4) words. PASS on all three.
- Models consumed: R10 branch (disp = bits 18:6, s13, words, target = pc+disp),
  R9 address (imm16 = byte offset from 0xc000, global word = 0x3000+imm/4,
  store bit15 = MMIO-write flag), vendor-header wordmap for naming.

## 1. Anatomy of the overflow region

| v0.4 range | content | provenance |
|---|---|---|
| 0x1000–0x1002 | **dispatch-loop tail**: `bif→0x878; LOAD DEC_STATUS(0xc300); b→0x2a6` (dispatch head) | new/grown (no blob_12 match) |
| 0x1003 | nop gap | — |
| 0x1004–0x109f | **handler body** (0x1010–0x109f byte-exact == blob_12 0x5ee–0x67d, delta +0xa22) | relocated blob_12 code |
| 0x10a0–0x10ab | **dump preamble**: SCRATCH_F read (0x10a6), LMEM_DMA ADR/COUNT confirm reads (0x10a7/0x10a9), `LI r8,0x1000` (full-LMEM size) | grown twin of blob_12 0x680–0x686 / golden 0x68d–0x693 |
| 0x10ac | **WAIT #1** | ≡ blob_12 0x687 ≡ golden 0x694 (same shape all fw) |
| 0x10ae–0x10d5 | **deferred dispatch chain**: reads AMR2_INTB + LMEM cells, 8 conditional exits to in-window service handlers (0x5c1/0x55b/0x941/0xa90/0x53d/0x956/0x5ea/0xa78), r7 markers 0xe4/0xe6 | new |
| 0x10d6 | **WAIT #2 = terminal** (last word of image; resume falls off-image into zero padding) | new |

## 2. Entry / exit map

- Branch entries: exactly 2 — `0xfd1 (cond) → 0x1004` (handler head) and
  `0xe33 (cond) → 0x10ae` (post-WAIT resume).
- Entry-site provenance: v0.4 0xfbd–0xfd1 is **byte-parallel to blob_12 0xf20–0xf2b**
  (same shift/VLD service block ending `op11 r8; bif → handler`), i.e. the handler
  blob_12 reaches from 0xf2b→0x5e2, v0.4 reaches from 0xfd1→0x1004. Same handler, relocated.
- The block 0xff8–0x1002 has ZERO static branch in-degree (pure fall-through chain from
  0xffe) → entered via the **indirect DEC_STATUS dispatch** (R10's unmodeled CFG edge).
- Exits: 16 conditional branches back in-window (listed above + 0x1000→0x878, 0x1002→0x2a6);
  no branch targets beyond 0x10d6.

## 3. Handler identity: done-path context/LMEM dump

Body (0x1004–0x109f): reads the HEVC-assist register file byte-wise (0xc114–0xc17a =
MBX_SSEL + AMR1/AMR2 INT block) and LMEM cells → stages to DRAM cell 0x2108 and LMEM
0x240–0x24a, interleaved with DEC_STATUS byte-1 step-code strobes (0x1074–0x1092).
Preamble (0x10a2–0x10ab): reads SCRATCH_F (= LMEM_DUMP_ADR, host-written per R7),
read-only confirms LMEM_DMA ADR/COUNT (H5-consistent: mcu never writes the triple),
`LI 0x1000` = 4096 = full LMEM word count, then WAIT — the mcu awaits the LMEM DMA dump.
The bif targets (0x10a4/0x10aa → 0x971) are the DMA-completion poll: `LOAD LMEM_DMA_CTRL ×2`
+ mask + `LOAD WRRSP_LMEM (0xd4c)` + writes into the 0x3e00/0x3e01 window (R9 residue class —
now explained as mcu progress staging; still do NOT poke) + WAIT 0x979.
Post-WAIT resume (0x10ae+): deferred re-dispatch of pending service events, then terminal
park at 0x10d6. v0.4 splits the family: dump preamble+WAIT in overflow, the 127-iteration
SCRATCH_F copy loop stays in-window (0x669–0x686, entered from 0x31b/0xdd/0xee5).

## 4. Board-log cross-check — the handler NEVER fires on blob_12 today

All 1252 logged mpc park samples: **zero** in the blob_12 dump-handler window
0x5e2–0x6b0 (dominant parks 0x6f2 ×941, 0x6f0/0x6f1/0x6f3, 0x1dd, 0x718, 0xf30).
The dump path exists in blob_12 (and golden) but our host protocol never triggers its
entry condition. It is a vendor diagnostic/recovery dump the vendor host arms via
discipline we don't replicate.

## 5. H3 corrections (sharpened expectations BEFORE burning board-D-wifi boots)

1. **Truncated load is provably insufficient**: the dispatch-loop tail 0x1000–0x1002
   (DEC_STATUS read + branch to dispatch head) lies in the overflow. If that indirect
   dispatch arm is taken with IMEM_DMA_COUNT=0x1000, the mcu executes unloaded (zero)
   IMEM. Do NOT roll v0.4 at 0x1000 "to see" — go straight to count=0x1100 (image =
   0x10d7 words, R1').
2. **Park-signature meaning REVERSED vs R1' prediction**: mpc=0x10ac/0x10d6 is NOT
   "just the relocated normal park" — the blob_12 equivalents (0x687/terminal) have
   NEVER been observed in 1252 samples. So a v0.4 roll parking at 0x10ac/0x10d6 means
   the done-path dump handler NEWLY FIRED = a genuine behavior delta (v0.4 entry
   condition at 0xfd1 differs) — chase it, don't file it as normal.
3. **New failure signature to discriminate**: events=0 + mpc garbage > 0x1000 =
   count-too-small artifact (verify IMEM_DMA_COUNT readback before blaming fw);
   mpc 0x10ac/0x10d6 = dump handler fired; anything else = compare vs blob_12 baseline.
4. Overflow code is READ-ONLY w.r.t. the LMEM_DMA triple (no new write-hang risk from
   the region itself; H5 auto-arm theory untouched).

## 6. New observable channel → H13 (premise audited against our host code)

DEC_STATUS byte-1 (0xc301, bits 15:8 of the SCRATCH_0 word) is written at 35 sites in
blob_12 / 38 in v0.4 — a mcu→host side channel carrying small step codes during service
paths (10 of the blob_12 sites are inside the dump handler body 0x652–0x670; the rest —
0x68, 0x200, 0x28b, 0x39d–0x3e9, 0x762–0x7eb, 0x926/0x935, 0xe36–0xeaa — sit in
idle/dispatch/service regions). AUDIT: our host logs print the full word (`st=%02x` is
min-width, not a mask) and every observed `st=` is ≤0xff — because the host's own
DEC_STATUS command writes are full-word `writel`s that WIPE bits 15:8, and we only read
the reg at event/park times. So the step codes are real but TRANSIENT between host
writes — invisible to park-snapshot methodology (same blind spot class as R4's
park-snapshot caveat). A high-frequency (≤5 ms) read-only DEC_STATUS poll logging
nonzero bits 15:8 = free fine-grained mcu progress telemetry (queued as H13).

## 7. Residue / open

- bif (op30) condition polarity + B[8:6] selector still unresolved (R10 open) — entry
  "which side is taken" not statically decidable; facts above hold for reachability.
- Whether the 0xff8–0x1002 indirect-dispatch arm is hot in normal decode cannot be
  proven offline (needs the DEC_STATUS→handler table model = next CFG step).
- r7 markers 0xe4/0xe6 semantics open (return-address-in-reg? DEC_STATUS codes?).
