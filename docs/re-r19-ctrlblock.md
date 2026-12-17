# R19 — full AMRISC control-block census + cluster semantics (RE entry 23, 2026-12-11)

Bounded DEEPENING step (checklist R0–R18 closed). Designated by R14 §6: the
"v0.4-ONLY cluster" of MPSR/MPC_*/CPC_*/CINT_VEC_BASE reads at 0xb50–0x10b4,
flagged as "H3 first-suspect delta surface". Script: `scripts/mc_r19_ctrlblock.py`.
workstation-only; no board state touched.

## 0. ISA gate (critical rule)

`top4==0` re-verified BEFORE any decode: golden 4096/4096, blob_12 4096/4096,
v0.4 9216/9216 words. PASS ×3. (`file(1)` = raw data; AMRISC model per R1.)

## 1. CORRECTION: the inspection cluster is NOT v0.4-only

Full-image census of AMRISC control-block accesses (names from
`external/vendor-regs/amrisc_regs.h`, direction by opcode class per R14 §2):
**golden 62 / blob_12 60 / v0.4 70 sites** — MPSR ×7-8 RD, MPC_D/E ×5,
CPC_P/D/E/W ×6-7, CINT_VEC_BASE ×5 WR + ×3 RD, CPU_TRACE ×12-15 WR, DMA-arm
regs, MAC/ACC — in ALL THREE images, byte-parallel with the known relocation
deltas (+0x40 preamble shift, +0x6b..+0xb6 service-region drift; alignment
table in script output). R14 §6's "v0.4-only" was a WINDOW ARTIFACT: it
compared v0.4's 0xb50–0x10b4 address range against blob_12 at the SAME
addresses, but blob_12's parallel sites live at 0xa62–0xf47. **H3's delta
surface shrinks accordingly** — the parser-core/mcu PC inspection path is
vendor-lineage-normal, not new in v0.4.

## 2. Dual-window addressing resolved (naming collision closed)

The census sites only make sense with TWO views of the same core block:
- **mcu DM view**: AMRISC control block at 0xc000–0xc214 (imm = 4×(word−0x300):
  MPSR=4, MINT_VEC_BASE=8, MPC_E=0x20, CPU_TRACE=0x200, ACC0REG1=0x184…).
- **host DOS mirror**: same registers at 0xcc00–0xce14 (byte = 0xc000+4×word:
  HEVC_MPSR 0xcc04, MINT_VEC_BASE 0xcc08, MPC_P 0xcc18, CPU_TRACE 0xce00 —
  mainline `hevc_regs.h` + our driver's proven `amvdec_read_dos(core, 0xcc18)`
  mpc read anchor this view).
DEC_STATUS/SCRATCH_* (0xc300+) are at the SAME bytes in both views (A=0x60 →
0xc300 via imm=A×8; R12/R13 anchors hold). R14 §1 prose (host view) and R14
§6 census (mcu view) were both right about different windows.

## 3. TRUE v0.4-only control-block deltas (the real H3 delta surface)

Sites with NO blob_12 partner (op/imm/r/B):
1. **MAC/ACC unit usage: ACC0REG1 reads ×7 + MAC_CTRL1 read ×1** (golden and
   blob_12 read NEITHER; both read MAC_CTRL2 ×1 only). Contexts:
   - boot continuation 0x00ab/ac (right after the vector-table region);
   - three BRANCH GATES: 0x02c8 test → b→0x2a6 (idle/dispatch head), 0x031d
     test → bif→0x878, 0x0878 test → bif→0x941 — ACC result conditions control
     flow into the service handlers;
   - exports to HOST-VISIBLE slots: 0x02cb ST SCRATCH_1 (0xc304), 0x0879 ST
     CPU_TRACE (0xc380 mcu-view imm 0x200);
   - 0x094a ST → DRAM staging cell (imm 0x7869 class).
   All ACC reads sit adjacent to `op1e` extract ops ⇒ working hypothesis:
   op1e (the "computed step-code" ALU of R13) is a MAC-assisted op and v0.4
   reads the accumulator product explicitly where blob_12 routes it internally
   — UNPROVEN, but it is now the sharpest H3 misbehavior suspect alongside the
   preamble cc=2 branch (R12), and it gives H13/H15 a new host-visible
   consequence: SCRATCH_1 may carry ACC-derived values on a v0.4 roll.
2. **MPC_W read @0x0bc3** (writeback-stage PC) — context-save completeness.
3. **Preamble CPC_D/CPC_E bit-tests @0x9b/0x9c** (blob_12 tests CPC_P only).
4. **+3 LMEM_DMA_COUNT writes** (op2c r=12 @0x541/0x55f/0x5c5) — v0.4 arms
   LMEM DMA more often.
5. v0.4's boot continuation block (0x6f–0x7f) is a PARSER-INIT block: reads
   SHIFT_STARTCODE (0xc424), 0xc428, PARSER_INT_CONTROL (0xc480), MPRED-window
   (imm 0x940-class) — contains R12's cc=2 branch @0x73. blob_12's preamble
   has no parser-register reads.

## 4. Cluster semantics map (all 3 images, relocated skeletons)

| region (blob_12) | content | liveness |
|---|---|---|
| 0x07 + 0x28–0x3f | boot self-snapshot: SCRATCH reads, DEC_STATUS bytes, CPC_P/D tests, MPSR/MPC_E, stream ptrs 0xc410/0xc418 | boot-only |
| 0x17d–0x187, 0x5ba–0x630 | dump-handler DMA arm (LMEM_DMA_CTRL/ADR/COUNT/WRRSP reads, CINT_VEC_BASE) | dump-gated, never fires (R11/R18) |
| 0x41a–0x456 | parser vector arm + CPU_TRACE + CINT_VEC_BASE read-back | service |
| 0xa62–0xb1e | context-save preamble: MPSR/MINT_VEC_BASE/MPC_D/MPC_E reads + IMEM_DMA_CTRL/LMEM_DMA_COUNT writes | service |
| 0xc9d–0xf47 | **per-picture done-service**: LMEM_DMA_COUNT arm @0xc9d, MPSR/MPC_E/CPC_P/CPC_D/CINT_VEC_BASE reads → op1e extract → CPU_TRACE writes ×4, MCPU_INTR_MSK→0xc214 stash @0xf44, MINT_VEC_BASE re-arm @0xf49 | done path (R3-F3/R14 §4) |

So the "inspection cluster" = vendor-lineage **context-save + CPU_TRACE
telemetry**, executed in the done-service and the dump handler — NOT a v0.4
watchdog. CPU_TRACE (host view 0xce00) is written 12–15×/image by the mcu and
NEVER read by the vendor host (no CPU_TRACE refs in vh265.c) — a free,
already-populated telemetry channel we ignore.

## 5. Guard-cell identity collision → SEI shuttle delta (new)

R18's dump guard "op20 test LMEM[0x87] b4" — under the §2 resolution, A=0x87
sites are the SHARED-window byte 0xc438 = **HEVC_SHIFT_COMMAND** (parser/VLD
shift engine), not LMEM. Census: ~180 A=0x87 sites per image, ALL READS —
**zero mcu writes** in any image (R18's "no writer" evidence STANDS, but the
cell is a hardware register, so the writer is HW/host, not mcu code).
Vendor host DOES write it: `process_nal_sei` (vh265.c:7003-7070) pops SEI
payload words via `WRITE_HREG(HEVC_SHIFT_COMMAND, (1<<7)|16)` / `|8` — bit 4
= the 16-bit-shift amount. Our port: defines HEVC_SEI_DAT(0xc)/SEI_DAT_DONE(0xd)
(codec_hevc.c:369-370) but NEVER issues them, and has ZERO SHIFT_COMMAND
writes anywhere. The wall clip hevc_1080p30.h265 carries **1 SEI prefix NAL
(type 39) at stream head** (NAL census: 39×1, 32/33/34×1, 20×1, 0×74, 1×75).
⇒ R18's "no host command reaches the guard" CORRECTED: a vendor host DISCIPLINE
reaches it (SEI shuttle), which our port does not implement. Whether that
discipline matters for the wall is open (decode proceeds 30-52 frames past the
SEI, so the mcu consumes SEI somehow) → **H16 queued** (cheap: add 0xc438 read
to the H15 parser-window tracer + log RPM nal==39 events).

## 6. Reachability + runtime cross-check

R17 minimal model: blob_12 reach 2850/4096 — 34/60 census sites reachable;
v0.4 reach 3035/4311 — 52/70 reachable (dead = dump-gated arms + secondary
clusters per R18). mpc corpus (2249 samples): ZERO hits at ANY census site in
any image — consistent: telemetry sites execute fast between parks; observed
mpc values are WAIT/spin sites. No falsification; H14's re-arm witness moves
to CPU_TRACE (§4).

## 7. Queue effect (R5 hygiene)

- H13 tracer: ADD CPU_TRACE 0xce00 (host view) to the in-session poll set —
  transitions = positive per-frame done-service evidence (upstream witness of
  the MINT_VEC_BASE re-arm block; helps H14).
- H14: expected-value note — CPU_TRACE movement is the re-arm-region witness;
  base-value question unchanged.
- H3: delta surface CORRECTED (§1) — v0.4 misbehavior suspects = ACC0REG1/op1e
  routing (§3.1) + preamble parser-init block/cc=2 branch (§3.5), NOT the
  (shared) inspection cluster.
- H15: CINT_VEC_BASE mcu writes ×5/image identical skeleton — no v0.4 delta;
  add 0xc438 SHIFT_COMMAND to the read set (merges with H16).
- H16 NEW (board-D-wifi, read-only, in-session): SEI/SHIFT_COMMAND delta probe.
- Residue (offline-open): op20 B-field = bit index vs byte lane for shared-window
  tests (guard "bit 4" vs "byte 2"); op1e↔MAC relation unproven; golden-only
  MPSR writes @0x0d4e/0x0d58 (idle-halt self-stop?); 0xc214 stash purpose.
