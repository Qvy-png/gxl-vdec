# R26 — op10-0x16 lane-op family: full map, M/C debug-block naming, 0xc1cc/0xc3c8 sinks (entry 30, 2026-12-11)

Deepening step (checklist R0-R25 closed) closing the R25 §6 residue bundle: op15/16
variant semantics, op12/13 class, 0xc1cc unnamed cell, v0.4 (B,r)=(10,14) outlier,
bit15@0x72 mode-vs-address. Inputs: golden (3a18630b), blob_12 (7add9348), v0.4
(e6d0e1ae); vendor `amrisc_regs.h` + `hevc_regs.h`; R22/R23 M1 address model.
Artifact: `scripts/mc_r26_laneops.py`. ISA gate re-passed first (file(1)=data,
top4==0 ×3).

## 1. Family map (verdict)

All of ops 0x10-0x16 share the M1 byte-address encoding (byte = 0xc000 + 8·A13 +
B>>1); they differ by USAGE IDIOM, not by address or width:

| op | class | n (g/b12/v04) | idiom |
|---|---|---|---|
| 0x10 | **LD** (R25 C1) | 148/139/151 | latch readback (top cells MMIN+2 ×24, MMIN+0 ×18, MINDEX0 ×8-20) |
| 0x11 | **ST** (R25 C2/C3) | 48/49/52 | register spill/replay — obeys lane↔r(8+lane) convention (B0r8…B14r15, strict) |
| 0x12 | ST variant (rare) | 5/5/6 | snapshot to 0xc3c8 (same sink as op16), DMEM 0xffcc, 0xc3d1 |
| 0x13 | ST variant (rare) | 2/2/2 | SAME pc ×3 (ancient code): CMIN+1 (fed by engine LD 0xd400) + priv 0xc5df |
| 0x14 | unused | 0 | — |
| 0x15 | **ST, conditional core-status sample** | 58/54/55 | see §3 |
| 0x16 | **ST, post-LD snapshot copy** | 49/47/51 | see §4 |

Direction dataflow (D): op15 r arrives defined far upstream (via a debug LD, §3),
consumed by the op itself (use-after 4/54 vs op10's 39/139); op16 def-before 25-27/47-51
+ use-after 17-19 = double-store idiom. Both store-class. op12/13 samples too small to
pin variant semantics further.

**Unused-op holes identical ×3: 0x14/0x17/0x21/0x22/0x23 = 0 sites** ⇒ coherent ISA
usage map: lane MMIO 0x10-0x16 | read class 0x18-0x1f (word LD 18/19 + variants
1a/1c/1d/1e/1f, all behave as LD) | bit-test 0x20 | write class 0x24-0x2f.
**B bit0**: don't-care for addressing (lane = B>>1 holds at odd-B sites; odd B appears
on BOTH LD and ST ops: op10 8/4/5, op16 8/6/6) — whether it carries a strobe mode =
RTL residue.

## 2. M/C debug block FULLY NAMED (corrects R25 §1 + R20 §3b)

`hevc_regs.h` words 0x3300-0x3353 name the whole AMRISC mirror band (host byte =
word×4, mcu byte = host−0xc00): MINDEX0-7 (mcu 0xc028-0xc044), **MMIN 0xc048,
MMAX 0xc04c, MBREAK0-3 0xc050-0xc05c, MBREAK_TYPE/CTRL/STATUS 0xc060-0xc068,
MDB_ADDR/DATA/CTRL 0xc06c-0xc074, MSFTINT0/1 0xc078/0xc07c** + a complete C-core
mirror (CSP/CPSR/CINT_VEC_BASE/CCPU_INTR_*/CPC_*/CINDEX0-7/CMIN/CMAX/CBREAK*/CDB*/
CSFTINT*, mcu 0xc080-0xc0fc), IMEM_DMA 0xc100-0xc10c, LMEM_DMA 0xc140-0xc14c,
MAC/ACC 0xc180-0xc1c8.

- R25's "unnamed AMRISC core-block scratch window" (the 0xc048-0xc053 latch bank) =
  the core's **min/max/breakpoint debug registers**, host-readable at 0xcc48-0xcc53.
- R20's "MAC block is mcu-private (not in the mirror band)" **CORRECTED**: named in
  the host header as HEVC_MAC_CTRL1..ACC1REG2 (0x3360-0x3372 = host 0xcd80-0xcdc8);
  the vendor HOST never touches it (vh265.c grep: zero MAC/ACC refs) but the host CAN.
- The AMRISC exposes a full hardware-debug module (breakpoints, debug bus MDB,
  software interrupts MSFTINT) for TWO cores (M + C) — the mcu fw uses it on itself.

## 3. 0xc1cc dossier — conditional core-status sample sink

Word 0x373 (host 0xcdcc), unnamed in ALL THREE headers (amrisc, GXL hevc, TXHD
secure_apb stop at 0x3372); sits as the 4th slot of MAC block 2. Census:
- touched ONLY by op15 (17/17/12 sites, all B=8); zero word-class touches
  (0xc1cc-0xc1cf), zero fw reads, zero mpc corpus hits at/near sites (1271-sample
  re-mine; fast paths, consistent with R19 telemetry-not-parks).
- **EVERY site is immediately preceded by an op30 conditional branch (17/17/12)** and
  its r was loaded just before that branch by op1e/op1f from: **MPSR+1 (0xc005) ×7,
  MPC_D (0xc020) ×5, MBREAK_TYPE+3 (0xc063) ×5** (blob_12 split).
- Reading: the mcu logs its own processor-status / PC-debug / breakpoint-type sample
  into 0xc1cc on the fall-through side of service-band conditionals — an
  exception/breakpoint FLIGHT RECORDER inside the MAC block. Consumer of the cell
  (MAC unit? debug bus? nothing) = offline residue.
- v0.4 has 3 of its 12 sites in the OVERFLOW region (0x10b2/0x10c5/0x10d5) — the H3
  dump-handler area samples the same sink.
- **Host mirror 0xcdcc = free in-session witness ⇒ H13 poll set += 0xcdcc.**

## 4. op16@0xc3c8 + C-block cross-core traffic

- 0xc3c8 (word 0x30f2, unnamed in GXL+TXHD): write-only snapshot sink — op16 ×8 +
  op12 ×3 + word-class op25 ×2/op2b ×1, ZERO reads.
- **7/8 op16 sites are fed by `op19 LD [0xcd40]` = LMEM_DMA_CTRL via the HOST-VIEW
  byte** (mcu view is 0xc140) + 1 by op1c [0xc008 MINT_VEC_BASE]. DUAL-VIEW CONFIRMED
  at instruction level: the mcu DM window spans BOTH its core block (0xc000-0xc214)
  and the host mirror band (0xcc00-0xce14); R19's model holds, and the fw prefers the
  mirror view for the DMA block.
- C-block: fw READS CINT_VEC_BASE+2 (op10 ×3-4) and CMIN (op10 ×2); WRITES
  CINT_VEC_BASE bytes 0-3 (op11 ×9 + op15 ×7 + op16 ×5), CMIN/CMAX bytes (op13/15/16),
  CCPU_INTR_GRP+1 (op16). Identity of the C core (companion AMRISC vs second bank)
  UNRESOLVED offline. Hazard note: our host never touches 0xcc80-0xccfc today ⇒
  **H13 poll set += 0xcc88** (cross-core write witness).

## 5. bit15@0x72 — masked-address reading CONFIRMED (R25 §4 stands)

Three independent grounds: (a) unmasked target 0x14008 lies OUTSIDE every known band
(R22 map ends at DMEM 0x13fff); (b) v0.4 0x00-0x3f = **64/64 op0 nops** (golden/
blob_12 boot immediately at 0x0a) ⇒ if the real MINT_VEC_BASE were NOT armed at boot,
every vector would land in nops = a dead shipping fw (2025-08 build); (c) the arm
sequence 0x6f (LD SCRATCH_I) → 0x70 (priv snapshot) → 0x71 → 0x72 (ST 0xc008) runs
BEFORE the cc=2 gate at 0x73 ⇒ unconditional at boot. H3 PREFLIGHT GATE #2
(SCRATCH_I=4 before mcu release) now rests on proven grounds.

## 6. v0.4 (B,r)=(10,14) outlier — explained, not an anomaly

Site 0x518: `op11 ST r14 → 0xc04d (MMAX+1)`; r14 defined by ALU op09 at 0x514 — a
COMPUTED-VALUE store, not a register spill. The lane↔r(8+lane) convention is an idiom
of the spill discipline (op11 sites obeying it: B0r8…B14r15 strict), not an ISA rule.

## 7. Corrections & queue updates

- R25 §1/§6: latch bank named (MMIN/MMAX/MBREAK0); op15/16 class CLOSED (store
  variants, idioms §3/§4); op12/13 = rare ST variants (partial); (10,14) outlier and
  bit15@0x72 CLOSED as above.
- R20 §3(b): MAC block host-visible correction (§2).
- R22 band map: += 0xc3c8 unnamed write-only snapshot sink; dual-view note (§4).
- H13: poll set += **0xcdcc** (core-status samples), **0xcc88** (CINT_VEC_BASE
  cross-core witness); in-session-only rule unchanged.
- H3: preflight #2 strengthened (§5); v0.4 overflow region gains 3 sample sites (§3).

## 8. Residues (low priority, offline-open)

- Microarchitectural difference between the 5 ST variants (strobe/port/timing) = RTL.
- Consumer of 0xc1cc / 0xc3c8 (MAC unit? MDB? nothing?).
- C-core identity; op1a/1c/1d/1e read-variant semantics; op12@v0.4-0x71 r21 direction.

No new board hypothesis (queue hygiene R5 — H13/H3 notes updated in place);
no board state touched.
