# R29 — SHIFT_COMMAND LD-fed audit closed: fw never reads 0xc438 ⇒ H16 fully proven; replay cluster = cold NAL_DECODE_DONE tail

RE entry 33 (2026-12-11), offline deepening (checklist R0–R28 closed; R28 §7 designated
residue "op18 LD-fed ×5 SHIFT_COMMAND stores: bit-20 check incomplete"). Scripts:
`scripts/mc_r29_shiftcmd.py` (per-site provenance trace + DECODE_SIZE exhaustive scan),
`scripts/mc_r29b_shiftctx.py` (cluster context, op26 direction test, corpus hits,
vendor-header naming). ISA gate re-passed ×3 first (file(1)=data, top4==0; golden
3a18630b / blob_12 7add9348 / v0.4 e6d0e1ae).

## 1. The 20 ST sites per image, fully classified (byte-parallel ×3 images)

Per image, op18 ST sites on 0xc438-0xc43b = 20 (R28 count confirmed), provenance:

| class | n | values | bit 20 |
|---|---|--------|--------|
| LI-composable | 10-11 | 0x90 ×3, 0x88 ×2-3, 0x84, 0x4, 0x10, 0x180 ×2, 0x380, 0x480 | clear (all ≤ 0x480) |
| LD-fed latch replay | 5 | see §2 | see §3 |
| live-in past WAIT/branch | 4-5 | 0x0229-class (r13 from done-service), 0x0781/0x0e27-class (actually LI 0x88/0x84 two words earlier — scan boundary artifact), 0x0f1d-class (r12 staged via op26[0xc307]) | clear (byte-lane values, ≤ 0xff class; no LD of 0xc438 upstream — §3) |

## 2. LD-fed replay cluster — identity + sources named

Sites blob_12 0x0dbe/0x0dca/0x0de0/0x0df0/0x0e2e (golden 0x0e0b-0x0e72, v0.4
0x0e5b-0x0ecb — byte-parallel ×3). Shape at every site:
`op1e/op10 LD byte-lane [latch] → r; op26 ST [0xc247 SCRATCH_H] ← r (flight-recorder
copy); op18 ST [0xc438] ← r`. Source cells named via vendor `hevc_regs.h` mirror band
(mcu imm → host +0xcc00):

| mcu cell | host | vendor name | fw writers |
|---|---|---|---|
| 0xc054 | 0xcc54 | HEVC_MBREAK1_REG | NONE (reset-static) |
| 0xc067 | 0xcc67 | HEVC_MBREAK_CTRL byte3 | NONE (reset-static) |
| 0xc109 | 0xcd09 | HEVC_IMEM_DMA_COUNT byte1 | op16/op25 from MINDEX0/CMIN/LMEM_DMA_CTRL snapshots |
| 0xc048 | 0xcc48 | HEVC_MMIN_REG (R25 "latch 0xc048") | op11 ×19 from CINDEX5/MINDEX4 snapshots + done-path r8 |

Runtime: **ZERO mpc hits** in cluster window 0x0dbe-0x0e2e and done-guard block
0x0f17-0x0f2b (1271-sample corpus) — cold code under our host protocol, same class as
the dump handler it guards (the cluster sits in the NAL_DECODE_DONE handler tail,
R3 seg-0xc92 region, reached only via the dead cascade arms per R16).

## 3. THE DECISIVE CHECK — H16 fully proven

**The firmware never READs SHIFT_COMMAND as a value**: read-class census on 0xc438-3b
across all 3 images = 133/133/135 sites, ALL op20/op1f bit-tests (branch-flag only,
value never lands in a register); op19/op1e/op10 LD sites = **0 ×3**. Consequence
chain: bit 20 (element_read_data[24], parser-HW-driven) cannot enter any mcu register
⇒ cannot be staged into any latch ⇒ no ST site to 0xc438 can ever carry it — LI values
≤ 0x480 (§1), latch sources are debug/DMA cells that never received a 0xc438 read (§2).
R28's "bit 20 never set" was proven only for LI-composable values; **it now holds for
all 20 sites ×3 images. H16 observable unchanged and strengthened** (host read of
0xc438 bit 20 at park is the ONLY path that can ever set it = pure parser HW).

## 4. CORRECTION — R25/H16 "0xcc48 = bit-20 sample" claim DEAD

R25 said the guard's op11@0xf2a stores "the bit-20 sample" to latch 0xc048 (host
0xcc48) and queued it as H16 secondary witness + H13 poll addition. Wrong on two
counts: (a) the stored value is r8 live-in from the done-service spin (0xf26-0xf29),
NOT a read of 0xc438 — impossible per §3; (b) the cell is HEVC_MMIN_REG, a debug-unit
register the vendor repurposes as general scratch (explains R26's "latch bank" — the
whole MMIN/MMAX/MBREAK/MINDEX debug band is the mcu's scratch file). 0xcc48 stays
worth polling as done-service r8 telemetry (harmless, already in H13 set), but it is
NOT a bit-20 echo — H16 relies solely on the direct 0xc438 read.

## 5. op26/27 direction CONFIRMED = ST (R22 family claim now tested)

Direction test (R28-style): r defined before within 6 words 28/51, 9/51 (op26),
9/15, 7/15 (op27) vs r redefined after ≤10/51 — r is live-in operand = store.
Co-store pattern (§2: op26[SCRATCH_H] + op18[SHIFT_COMMAND] same r) confirms R22's
"flight recorder + functional write" staging idiom extends to op26/27.

## 6. DECODE_SIZE exhaustive scan (R28 §7 census-only residue CLOSED)

op18 ST sites on 0xc35c: **ZERO ×3 images** (exhaustive per-site scan under the flip
model, not census-level). R24's "writes ZERO ×3" now fully re-proven post-R28.

## 7. Residues (offline-open, low priority)

- op1e/op10 B-field lane semantics (B=0/2/8/14 at replay sites): if B = bit-position
  of the loaded byte in r, B=14 could place source bits 21:14 — moot for bit 20 since
  the source cells provably never hold it (§3), but the encoding itself stays unmodeled
  (carried from R22 "op2c-e lane encoding").
- r13/r12 live-in values at the 0x0229/0x0f1d sites: provenance = done-service entry
  registers (cascade-dead region), not statically resolvable without full register
  liveness — byte-lane scale, no bit-20 risk.
- op32 singleton, op1c-vs-op1d polarity, op1f@MSP boot (carried from R28 §7).

## 8. Queue hygiene

No new board hypothesis (R5): H16 re-confirmed with stronger grounds (§3) + one
in-place correction (§4); H13 note amended (0xcc48 = r8 telemetry, not bit-20 echo).
No board state touched; workstation-only analysis.
