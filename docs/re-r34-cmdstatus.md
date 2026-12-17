# R34 — MANUAL_CMD consumer audit + cmd_status/parser_function vocabulary (entry 38, 2026-12-11)

Deepening step (checklist R0–R33 closed). Target: R33 §8 residue #1 — the semantics of
`parser_function[9:5]` (observed 0/1/31) and `cmd_status[4:0]` (observed 0/19/22) in
PARSER_CMD_STATUS 0xc454 (pcst). Method: full-corpus (st,mpc,intr,lvl,rd,wr,wf)×pcst join
across testdata/ + ~/hevc-runs + ~/hevc-unattended (688 samples, 4 distinct pcst),
MANUAL_CMD 0xc4ac injection-site consumer disassembly ×3 images, and vendor-host
usage search (vh265.c named+numeric, h265ko.dis/deccom.dis/vpu.dis, chewitt tree).
Script: `scripts/mc_r34_cmdstatus.py`. ISA gate re-passed ×3 (top4 = bits 31:28 == 0 on
RAW words — note: an in-entry harness bug first tested bits 27:24 and mislabeled every
op30 conditional branch as unconditional; corrected before analysis, see §1).

## 1. CORRECTION to R33 §2: the injection arms are CONDITIONAL, gated by CABAC_LEFT_INFO bit0

Corrected-direction disasm, byte-parallel ×3 images (golden 0x2a4-, blob_12 0x297-, v0.4
0x2dc-):

```
TSTW [0xc478] bit 0        ; CABAC_LEFT_INFO bit0 -> flag
STop2f r2 [0xd080] B=1     ; staging (r2 = live-in)
LI   r9, 0xa41f            ; wall cmd (opA sm1 arg 0x1F)
ST   r9 -> [0xc4ac]        ; inject MANUAL_CMD
LD   r9 <- [0xc4ac]        ; readback
BRcc -> {shuttle | VLD-refill}   ; op30 CONDITIONAL on the TSTW flag
```

(blob_12: arm1 BRcc 0x29e→0x409, arm2 BRcc 0x2ae→0x6f0; golden →0x413/0x6fe; v0.4
→0x459/0x6d0.) R33 wrote "BR1 ->" (unconditional) — WRONG, artifact of the annotate
decimal/hex bug; the gate is real: **the mcu branches on CABAC_LEFT_INFO bit0 immediately
after the manual-command inject**. Not-taken arm1 (blob_12 fallthrough 0x2a0-0x2a6) =
CABAC_CONTROL 0xc440 RMW + staging + BR→0x2df = the CMD_FETCH strobe block
(LCU_START 0xc490 staged 0x2e3, LI 0x8000 ST 0xc450 0x2e4-5 — R32 model re-confirmed
in-place) then BRcc→0x6f5 into the VLD window. Taken arm1 = 0x409 = the R33 §3 MEM
shuttle: LI 0x240→MEM_RD_ADDR, LI 0x100→MEM_WR_ADDR, LD/ST MEM_RW_DATA pair =
**cmd_mem_WR[64] → context_mem[0] one-word copy** (not just a drain — the value moves),
then SLICE_INFO 0xc444 LD→ST poke + WAIT.

## 2. The MANUAL_CMD readback VALUE is discarded ⇒ H15 discriminator reworded

At BOTH arms the LD'd r9 is immediately redefined at the target (arm2: LD r9<-[0xd810]
SAO_INT_STATUS; arm1: LI r9,0x240) — the readback is a **side-effecting drain**, not a
tested value. Consequences:
- H15's "0xc4ac readback == 0xa41f at park = injection pending" is operationally wrong:
  the mcu always drains right after injecting. Park-time 0xc4ac shows the parser's
  manual-port STATE per the TXHD read map: parser_command[27:22], cabac_context_ready[21],
  cmd_status[20:16], decodeBin/EP/Trm/Bit[31:28], manual_data[15:0].
- NEW H15 arbiters (see §5): (a) 0xc4ac[20:16] vs pcst[4:0] equality ⇒ same status
  register exposed on both ports; (b) decodeBin bit[31] set + ready bit[21] clear at the
  wall ⇒ "manual bin-decode accepted, CABAC context never ready" = context starvation.

## 3. Wall story SHARPENED: last mcu act before the park = manual CABAC cmd + SAO stage + WAIT

Corpus join (688 samples, 4 distinct pcst — no new values beyond R33's 4):

| pcst | × | cmd16/idx | fn/st | co-fields (blob_12) |
|---|---|---|---|---|
| a41f03e0 | 601 | 0xa41f live-arg idx34 | 31/0 | intr=504 only, mpc 0x6f0–0x6f3, wf=1, rd/lvl/wr frozen per stall (4–5 distinct across stalls) |
| 84100013 | 45 | idx26 0x8410 | 0/19 | mpc 0x3ef–0x3f1 (STREAM_RD-ack re-serve, R17) + 0x716–0x718, intr 100/500/504/505, st 04/05/fe |
| fc000000 | 31 | idx35 END | 0/0 | mpc 0x1dc–0x1df (CMD_FETCH parse-service, R17), intr=506, wf=1 |
| 84010036 | 11 | idx1 0x8401 | 1/22 | mpc 0x716–0x719, intr=100, st=05 (healthy RESULT lines) |

The wall class is now: mcu injects the manual CABAC bin-decode cmd (0xa41f, ctx_addr 0),
drains it, stages SAO_INT_STATUS 0xd810 → DMEM 0xff01 (0x6f0/0x6f1 — R9's "pre-WAIT SAO
staging" now placed INSIDE this block), and parks at the WAIT (0x6f3). The completion
event for the manual command never arrives ⇒ pcst frozen at fn=31/st=0 with arg
saturated 0x1F. "Parser-core freeze" refines to: **freeze of a manual CABAC
context-bin decode the parser core accepted but never finished**.

## 4. cmd_status / parser_function vocabulary: NO consumer anywhere ⇒ pure RTL debug window

- mcu: never reads CMD_STATUS 0xc454 (R32 census) and discards the MANUAL_CMD readback (§2).
- vendor host: ZERO reads of PARSER_CMD_STATUS — named (vh265.c, h265ko.dis, deccom.dis,
  vpu.dis) and numeric (0x3115/50260) forms.
- chewitt amvdec: zero hits too.
⇒ the fields exist for hardware debug; semantics are parser-RTL-internal. Best offline
bound = the correlation table (§3) + one structural coincidence: MANUAL_CMD read-map
function bits decodeBin(31)/EP(30)/Trm(29)/Bit(28) — the wall fn=31 == decodeBin's
number, and the wall cmd arg = 0x1F = 31. SUGGESTIVE that parser_function enumerates the
same function space (31 = CABAC decodeBin) — NOT proven (idx1 fn=1/arg=1 also matches
arg==fn; idx26 fn=0/arg=16 breaks it). Runtime arbiter folded into H15 (§5b).

## 5. Queue amendments (in place, no new hypothesis — R5 hygiene)

**H15 (park-time MANUAL_CMD read, board-D-wifi in-session):**
  (a) decode 0xc4ac per read map; expect parser_command[27:22]==0x29 at the wall;
  (b) ARBITER-1: cmd_status[20:16] == pcst[4:0] (both expected 0 at wall) ⇒ same status
      register on both ports; mismatch ⇒ independent encodings, pcst decode stays empirical;
  (c) ARBITER-2: decodeBin[31] set + cabac_context_ready[21] clear at park ⇒ CABAC-context
      starvation CONFIRMED (and fn=31=decodeBin reading §4); ready set + still parked ⇒
      completion lost upstream (SAO/decode-event IRQ path, H9 class);
  (d) += READ CABAC_LEFT_INFO 0xc478 full word — §1 proves bit0 gates the mcu's
      inject/shuttle branch; its park value = the exact gate input the mcu saw.

## 6. Residues (offline-open, low priority)
- parser_function enumeration beyond {0,1,31}: needs richer pcst corpus — h13poll v8
  (board loop entry 139) now decodes fields per-sample; future board logs may add values.
- arm1 taken/not-taken polarity (op30 cc flag sense) — entry-path dependent at arm2,
  not statically decidable (R18 polarity residue).
- SLICE_INFO 0xc444 LD→ST self-poke at 0x412-0x415 (side-effect? read-to-clear?).
- r30 live-in at 0x2df ST r30->[0xc458] (LCU_INFO write before fetch strobe — provenance).
