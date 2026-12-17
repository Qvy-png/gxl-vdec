# R14 — AMRISC interrupt vector table + MINT_VEC_BASE model (RE entry 18)

Checklist R0–R13 closed → bounded DEEPENING step (R5 queue hygiene), designated by
R13 §4 ("dispatch is vector-driven, host controls vector base via NAL_SEARCH_CTL =
unexplored hazard"). Script: `scripts/mc_r14_vectors.py`. workstation-only; no board
state touched. Vendor register headers recovered from the 24 h-eroding scratch dir
and persisted at `external/vendor-regs/` (khadas 1bd6972c batch, R2 fetch).

## 0. ISA gate (critical rule)

`top4==0` re-verified BEFORE any decode: golden 4096/4096, blob_12 4096/4096,
v0.4 9216/9216 words. PASS ×3.

## 1. The mcu control block is now FULLY NAMED (corrects R2-F5 residue)

Vendor `amrisc_regs.h` (drivers/amlogic/amports/arch/regs/) defines the block as
WORD indices into the 0xc000 DOS window (byte = 0xc000 + 4×word):
MSP 0x300, MPSR 0x301, **MINT_VEC_BASE 0x302 → byte 0xcc08**, MCPU_INTR_GRP 0x303,
MCPU_INTR_MSK 0x304 → 0xcc10, MCPU_INTR_REQ 0x305 → 0xcc14, MPC_P/D/E/W 0x306-9,
CPSR 0x321 → 0xcc84 (matches the Dec-10 amhevc finding), CINT_VEC_BASE 0x322,
CPC_P/D/E/W 0x326-9, IMEM_DMA_CTRL/ADR/COUNT/WRRSP 0x340-3, LMEM_DMA_* 0x350-3,
MAC/ACC 0x360-2/0x370-2, CPU_TRACE 0x380 → 0xce00.
Mainline `hevc_regs.h` already names HEVC_MSP/MPSR/INTR_MSK/INTR_REQ but NOT
0xcc08 — MINT_VEC_BASE is newly named. R2-F5's "undefined in every vendor header"
was true only of hevc_regs.h; the same fetch carried amrisc_regs.h.

## 2. ADDRESSING MODEL CORRECTION — direction is OPCODE CLASS, not bit15

Measured across all 3 images: 263/264/284 write-class (ops 0x24–0x2f) stores have
bit15 CLEAR; only 1–4 read-class (0x18/19/1f/20) ops have bit15 set (all workspace
reads, e.g. blob_12 0x29 LD [0xfc90]). The R2 "bit15 = write flag" heuristic was
a correlation (MMIO stores often carry A ≥ 0x1000, and imm16 ≈ A×8 + byte-lane:
0x68 ST byte-1: A=0x1060 → imm 0x8301 = 0x1060×8+1; 0xf49 ST MINT_VEC_BASE:
A=0x1181 → imm 0x8c08 = A×8 exactly). TRUE RULE: **ops 0x18/0x19/0x1f/0x20 = read,
ops 0x24–0x2f = write; imm16 & 0x7fff = byte offset into the 0xc000 window.**
Consequences: (a) R13's byte-1 census is UNAFFECTED (29/35/38 identical under both
rules — verified) — the decode table stands; (b) R13's SCRATCH-window census MISSED
bit15-clear stores — found now: SCRATCH_I writes blob_12 0x9ed/0xa01, SCRATCH_J
write 0x9a7 (v0.4 parallels 0xa58/0xa6c/0xa12); (c) R2's 212-store headline count
should be re-audited under the class rule (deferred — R9 already halved it via the
LMEM-staging split; no live conclusion depends on it).

## 3. Vector table — identical 5-entry skeleton in all 3 images

Boot skeleton (golden/blob_12 @0x00, v0.4 @0x40): LI r1 0x80 / LI r0 / op34 r1
(stack) / op1d / bif→0x28|0x6f / LI / **LD MCPU_INTR_MSK** / RTI, then the table
(entry0 = the bif guarded by `op20 test SCRATCH_0 byte3 bit7` — the mcu's own
cmd-echo snapshot):

| offset | entry | target (blob_12 / v0.4) | meaning |
|---|---|---|---|
| +0x00 | bif→S | 0x738 / 0x72a | parse-service dispatch: op1e extract → ST DEC_STATUS → b→service (0x811/0x82a) |
| +0x0a | b→entry0 | — | re-test loop |
| +0x15 | b→V2 | 0x3e1 / 0x431 | DECODE_SIZE telemetry: LD SCRATCH_N 0x35c → ST CPU_TRACE 0xce00 |
| +0x17 | b→V3 | 0x282 / 0x2c2 | LD STREAM_RD_PTR 0xc414 → LD MCPU_INTR_MSK → RTI (ack) |
| +0x18/19 | LD pis + b→V4 | 0x5f / 0xd8 | PARSER IRQ: LD PARSER_INT_STATUS 0xc484 → LD INTR_MSK → RTI |
| +0x1b | b→idle-head | — / 0x6a | **v0.4 ONLY** extra vector → op2-zero idle marker |
| then | WAIT + RTI | 0x26/27 / 0x68/69 | park pair |

TABLE BASE: golden/blob_12 = 0x0b (block 0); **v0.4 = 0x4b — its whole boot
preamble is shifted +0x40 words (0x00–0x3f = nop padding, boot code at 0x40)**.
0x40 = 4 × 0x10, and 4 is the host NAL_SEARCH_CTL auto value our port writes —
suggestive of MINT_VEC_BASE being a 16-word BLOCK index re-armed to 4 on v0.4,
but NOT proven (see §5 counter-evidence). R13's "+64 early cluster" is now
explained: it is this preamble shift, not a redistribution.

## 4. MINT_VEC_BASE re-arm — one write per image, in the decode-done handler

Exactly ONE store to 0xcc08 per image, identical instruction shape
(op28 A=0x1181 B=0 r=8): golden 0xf84, blob_12 0xf49, v0.4 0x0fef — each preceded
by `LD r8 [SCRATCH_I 0xc348]` and each inside the frame-write/SAO done handler
(R3-F3's polled decode-done segment), immediately before the b→idle-head return.
So on vendor fw the re-arm fires per decoded picture, not once.

SCRATCH_I SOURCE IS THE MCU, NOT (only) THE HOST: the vendor-lineage mcu
OVERWRITES SCRATCH_I itself at blob_12 0x9ed/0xa01 (v0.4 0xa58/0xa6c) inside the
VLD service handler — value computed from LMEM cell 0x288 + a counter (op09/op11
staging, exact ALU semantics unresolved). Mainline golden NEVER writes SCRATCH_I.
Host writes (vh265.c:7180-7198: 0x1 manual, 0x2 post-IDR, 0xc auto+nocheck,
|0x10000 debug, SEI<<17; our port: 0x1/0x4) are therefore overwritten by the mcu
after the first VLD service — **R13's "host indirectly controls the vector base"
hazard is BOUNDED to pre-first-service timing on vendor fw**, and on a v0.4 roll
the vector base is mcu-computed.

## 5. What stays OPEN (not resolvable offline)

(a) Hardware vector formula: base as word address vs ×0x10 block index, and the
value the mcu stores at 0x9ed→0xf49. COUNTER-EVIDENCE to the block theory:
mainline golden runs in production with host SCRATCH_I=4 and its table at 0x0b —
either golden's done handler never reaches 0xf84, or base=4 is harmless, or the
formula differs. RESOLUTION = board measurement → **H14 queued** (read-only
in-session tracer on 0xcc08/0xc348).
(b) op09/op11 exact ALU semantics (vector-base value computation).

## 6. Other control-block findings (all 3 images unless noted)

- MCPU_INTR_REQ read exactly ONCE per image (golden 0x838 / blob_12 0x815 /
  v0.4 0x82e, bit-test B=8) — mcu tests its own IRQ word in the service path.
- MSP written 2–3× per image — stack-pointer juggling = subroutine emulation.
- IMEM_DMA_CTRL written by the mcu at 4–5 sites, IMEM_DMA_COUNT at 1 (blob_12
  0x73e, from r3) — the fw can re-DMA its own IMEM: a loadmc-style self-reload
  path EXISTS in firmware (H3-relevant).
- **v0.4-ONLY cluster**: reads of MPSR (×6), MPC_D/E/W, CPC_P/D/E/W,
  CINT_VEC_BASE at 0xb50–0x10b4 — v0.4 gained a parser-core/mcu PC inspection
  path (CPC_* = parser-core control block) that golden/blob_12 never touch.
  H3 note: if a v0.4 roll misbehaves, this cluster (and the cc=2 branch @0x73
  from R12) is the behavioral delta surface.

## 7. Queue effect (R5 hygiene)

- NEW H14 (board-D-wifi, read-only, in-session): vector-base telemetry settles §5(a) and
  gates the H3 v0.4 roll.
- H3: preamble-shift + CPC-cluster notes added.
- H13: poll set UPGRADED again — add MINT_VEC_BASE 0xcc08, MCPU_INTR_MSK 0xcc10,
  MCPU_INTR_REQ 0xcc14 (host-readable per vendor header; same power-window rule).
- R13 checklist entry: vector-base hazard corrected (bounded by §4).
