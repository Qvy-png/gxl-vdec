# R20 — residue sweep: B-field semantics, op1e↔MAC, 0xc214 stash, golden MPSR writes (RE entry 24, 2026-12-11)

Bounded DEEPENING step (checklist R0–R19 closed). Closes the four offline-open
residues queued by R19 §7 / R18. Script: `scripts/mc_r20_residues.py`.
workstation-only; no board state touched.

## 0. ISA gate (critical rule)

`file(1)` = "data" ×3; `top4==0` re-verified BEFORE any decode: golden
4096/4096, blob_12 4096/4096, v0.4 9216/9216 words. PASS ×3.

## 1. Method finding: naming bug in the R19 census (fixed here)

Two address-decoding hazards surfaced while building the name map:

1. **Byte-lane misses**: R19's census matched `BY_IMM` EXACTLY, so mcu stores
   at imm 0x1c9/0x1ca/0x1cb (byte lanes 1–3 of ACC1REG2 word 0x1c8) were
   invisible. With lane masking (`imm & ~3`), **all three images write
   ACC1REG1/ACC1REG2 byte lanes** (golden 14 / blob_12 13 / v0.4 21 MMIO
   sites after excluding the 2-per-image ST25 sites, which are DMEM staging
   under R9's 0x24/0x25 rule). R19's "golden and blob_12 read NEITHER" holds
   for READS, but MAC-block usage is vendor-lineage-normal, not v0.4-only.
2. **Dual-view collision**: a flattened byte→name map lets hevc_regs.h host
   names (0x3001/0x3004/0x3061 → bytes 0xc004/0xc010/0xc184) clobber the
   amrisc mcu-view names (MPSR/MCPU_INTR_MSK/ACC0REG1). Correct priority per
   R19 §2: **mcu imm 0x000–0x214 AND mirror band 0xc00–0xe14 → amrisc names;
   everything else → hevc DOS names**. (Anchor: done-service reads imm 0x10
   then stashes it — MCPU_INTR_MSK makes sense, host-view SW_RESET does not.)

## 2. (a) op20/op1f B-field = BIT INDEX, not byte lane — VERDICT

- B values span **0–15** across op1f (287–305 sites/img), op20 (193–215) and
  the WR class (896–962) — a byte lane can only be 0–3. B is a bit/subfield
  selector (ISA.md line CONFIRMED).
- Guard family: op20 with A=0x87 (SHIFT_COMMAND word 0xc438): 133/133/135
  sites ×3 images, **B=4 at 132/132/134** (+1 B=0 site each). R18's guard
  reading "bit 4 of SHIFT_COMMAND" CONFIRMED; consistent with the vendor SEI
  shuttle `(1<<7)|16` (bit4 = 16-bit shift amount) → **H16 expected
  observable (0xc438 bit4) stands sharpened**.
- Odd-A op20 concentrates at B=4 (guard family); even-A op20 shows a B=7
  cluster (19–23 sites) — a different bit test, not lanes.
- Observation only (NOT claimed): at ACC-lane stores B == 2×(imm&3) in 5/5
  checked sites — B may double as a store-width modifier on some ops;
  per-op B semantics remain open.

## 3. (b) op1e↔MAC — hypothesis REFUTED as stated; v0.4 ACC-read delta survives

- op1e counts: golden 419 / blob_12 418 / v0.4 435. blob_12 runs **418 op1e
  sites with ZERO ACC0REG1/MAC_CTRL1 reads** ⇒ op1e cannot be MAC-gated.
  The v0.4 delta (+17 op1e) ≠ its +8 ACC/MAC reads. Adjacency: only 3 of 9
  v0.4 MAC/ACC read sites have an op1e within [-3,+5] (gates 0x2c8/0x2ca/
  0x31d; NOT 0x878/0x94a/0x953/0xab/0xac). R19's "all ACC reads sit adjacent
  to op1e" was over-stated.
- TRUE v0.4 MAC delta = **8 new READS: ACC0REG1 ×7 + MAC_CTRL1 ×1**, three of
  which feed BRANCH GATES (`LD20 r0 [ACC0REG1] → bif/b` @0x2c8/0x31d/0x878)
  with NO blob_12 successor-signature counterpart (probe: no match). New
  conditional-flow inputs derived from the accumulator product.
- MAC_CTRL2 read ×1 is parallel ×3 (golden 0x884 / blob_12 0x861 / v0.4
  0x87b — all immediately after a WAIT, skeleton byte-parallel).
- H3 consequence: suspect status STANDS but mechanism corrected — on a v0.4
  roll, branch decisions depend on ACC state that blob_12 never consults.
  The MAC block is mcu-private (NOT in the 0xcc00 mirror band → tracer cannot
  read ACC0REG1), but R19 §3.1's export `ST SCRATCH_1 @0x2cb` (host 0xc304)
  is the host-visible witness: **on a v0.4 roll, SCRATCH_1 carrying
  ACC-derived values = the gates are live**.

## 4. (c) 0xc214 "stash" = CPU_TRACE block slot — VERDICT

- 0xc214 = mcu-view word 0x385 = CPU_TRACE (0x380) + 5 → part of the trace
  block 0xc200–0xc21c (host mirror 0xce00–0xce1c).
- Census ×3: exactly 2 sites at imm 0x214, both WR, zero RD. Whole
  0x200–0x21c band: **37/40/43 writes, 0 reads** — the fw never reads back
  its own trace block. Pure one-way telemetry port.
- Semantics (blob_12 addrs; golden +0x38, v0.4 +0x19/+0xa6 parallel):
  - service @0x804: `ST r6 [0xc214]` immediately followed by
    `ST r6 [MCPU_INTR_MSK via mirror 0xcc10 lane3]` — mask update with a
    trace breadcrumb of the same value;
  - done-service @0xf44: `LD r8 [MCPU_INTR_MSK] → ST r8 [0xc214] → ST r8
    [0xc216] → LD r8 [0xc010] → LD20 r0 [0xc010]` — snapshot the interrupt
    mask into two trace slots, then re-read + test it.
- Purpose: **write-only per-picture MCPU_INTR_MSK breadcrumb** (consistent
  with R19 §4 CPU_TRACE telemetry semantics). Host-readable at 0xce14/0xce16
  with zero fw read-back ⇒ no read race. **H13 poll set += 0xce14, 0xce16.**

## 5. (d) golden-only MPSR writes @0xd4e/0xd58 — dead vestigial self-park — VERDICT

- Pattern (both sites): `EXTR r11 (op1e A=0xf B=4/6) → ST2b r11 [MPSR] →
  LI r10,0 → ST2d r10 [ACC1REG2 lane3] → bif→0x277 (idle/dispatch head)`,
  wrapped in a backward spin (`b→0xd50/0xd5a`). Shape = "set processor
  status, clear, go idle". Value is an op1e extract, not a constant.
- Liveness: under the R17 minimal model (heads {0,0x11f}; squash sites not
  re-derived for golden — caveat) both sites are **unreachable** (reach
  2862/4096); mpc corpus (2230 samples) has ZERO hits in 0xd30–0xd80.
- blob_12 and v0.4: **zero MPSR write sites** (confirmed NONE ×2).
- Verdict: golden-only dead code (vestigial self-halt path); no behavioral
  consequence for our port or for H3 (the shipped fw lineage never had it).
  Residue CLOSED.

## 6. Queue effect (R5 hygiene)

- H13: += CPU_TRACE slots 0xce14/0xce16 (host view) to the in-session poll set.
- H16: bit-4 premise CONFIRMED by guard census (§2) — unchanged, sharpened.
- H3: op1e↔MAC REFUTED; delta re-pointed to 8 new ACC/MAC reads, 3 feeding
  branch gates; host witness = SCRATCH_1 (0xc304) ACC-derived values (§3).
- No new board hypothesis; no board state touched.
