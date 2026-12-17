# R16 — full static CFG + runtime cross-check: the SPIN-EXIT entry model (entry 20, 2026-12-11)

Deepening step (checklist R0–R15 closed; R10-designated CFG gap). Script:
`scripts/mc_r16_cfg.py`. workstation-only; no board state touched.

## 0. ISA gate (critical rule)

`file` = raw data; `top4==0` re-verified BEFORE any decode: golden 4096/4096,
blob_12 4096/4096, v0.4 9216/9216 words. PASS ×3.

## 1. The boot-only CFG is massively wrong about entry — REFUTATION

R10's "static reach from 0x0 = 391/3992" reproduced exactly (golden 391/4096)
with edges {op30→{t,pc+1}, op31→{t}, WAIT→pc+1, RTI→pc+1}. But cross-checked
against the FULL runtime corpus (2249 mpc samples, 40 distinct values, 21 log
files across ~/hevc-runs, ~/hevc-unattended, testdata, scratch, journals):
**only 4/40 observed mpc values are boot-reachable.** Every hot region —
VLD-refill window (×2083 samples), decode-done poll (×18), handler-D re-poll
(×22), service 0x76x (×69), cmd-poll 0x1db (×31), idle-poll 0x3ef (×12) — sits
in a statically-dead run. The R12/R13/R14 entry picture (boot falls through into
the vector table, dispatch via compare-chain arms) does not explain runtime.

## 2. THE FINDING: spin-exit edges (interrupt breaks spin loops)

Reverse-reachability from each observed dead cluster: every cone root is the
fall-through word AFTER an unconditional branch (0x74b after self-park 0x74a,
0xf2a after loop-back 0xf29→0xf26, 0x170 after 0x16f→0x16d, 0x6a5 after
0x6a4→0x695, …). Signature: **the mcu parks not only at WAIT but in tight
backward/self op31 spin loops; the engine interrupt vectors to a handler and
RTI resumes at pc+1 of the interrupted spin branch — the loop has no
conditional exit, the interrupt IS the exit.**

Model amendment (one rule): op31 with disp ≤ 0 gets an additional edge pc→pc+1.
Result: blob_12 reach 375→**2601**/4096, golden 391→**2636**, v0.4 533→**2805**;
observed coverage **33/40**. blob_12 has 73 spin-exit sites; consistency checks:
wall-park WAIT 0x6f3 reachable ✓, MINT_VEC_BASE re-arm 0xf49 reachable ✓
(R14 "fires per picture" now statically consistent), all 6 RTI sites reachable ✓,
57/64 WAIT reachable ✓.

## 3. Residue: 7/40 need call/return (forward-jump fall-throughs)

Unexplained observed values: 0x1db-0x1df (cmd-poll), 0x3ef/0x3f0 (idle-poll).
Their cone roots (0x170, 0x1ac, 0x3e7, 0x780) are fall-throughs after FORWARD
op31 jumps (0x16f→0x16d is backward but itself unreachable; 0x3e6→0x3f1,
0x1ab→0x1c8, 0x77f→0x78a forward) — the classic call/return signature:
forward op31 = call with implicit link, callee ends in a return to pc+1.
Only 6 RTI words exist, so the return mechanism is NOT RTI-only — matches
R14 §6 "MSP written 2–3× per image = subroutine emulation" and the op34
"stack-ish" cluster (0x3fa/0x405/0x410/0x480 sit exactly in/after the
0x3e7-root region). UNRESOLVED offline (needs the MSP/op34 semantics);
H14's vector-base telemetry + any future mpc log in 0x1db/0x3ef discriminates.
Do NOT over-model: treating ALL op31 as linking trivially reaches 4096/4096
and explains nothing — the spin rule is the minimal model that fits.

## 4. Consequences for prior entries

- **R12/R13 CASCADE DEMOTED**: phase-2 arms 0x67–0xf6 are 0/242 reachable under
  the spin model AND have ZERO observed mpc in 2249 samples. The live dispatch
  path is vector entry0 0x0b→0x738 service + the st=4/8 echo arms 0xb31-b4e→
  0x26a/0xb40 (all reachable ✓, matches R15 §2 correction). The cascade is
  either entered only by hardware vectoring (invisible to event-time mpc
  sampling because it never parks there) or is legacy code superseded by the
  0x738 path.
- **H13 EXPECTED-VALUES CORRECTION** (R13 decode table): three of its four
  "expected on a healthy run" step-code sites sit in statically-dead code —
  cmd-echo @0x68 (cascade), SLICE_SEGMENT_DONE stamp @0x7eb, DEC_IDLE @0x926.
  Revised H13 expectation: capture of byte-1 == host-cmd echo would PROVE the
  cascade is vector-live (useful positive); its absence is now the MODEL
  DEFAULT, not evidence of tracer failure. Starve 0x20 @0x6af is reachable but
  inside the never-firing dump window — expect it only if the dump path fires.
- **R11 dump-handler framing refined**: window 0x5e2–0x6b0 is now 207/207
  statically reachable ⇒ "zero hits in 1252 samples" = entry-CONDITION-gated
  (0xfd1 test), not reachability-gated. H3 prediction (b) unchanged (park there
  on v0.4 = dump newly fired) but "physically cannot reach" wording is dead.
- **R10 "entered by WAIT-resume fall-through"** was directionally right but
  incomplete: the resume lands pc+1 of the INTERRUPTED instruction, which is
  often a spin branch, not a WAIT.

## 5. v0.4 delta under the spin model (H3-relevant)

Reach 2805/4311; set-diff vs blob_12 = +847 words. Biggest new runs: the whole
overflow dispatch-tail+dump chain **0x1000–0x10d6 (215 words) fully reachable**
(re-confirms R11: truncated 0x1000 load = provably broken, roll at 0x1100),
0x91–0xdf (v0.4 parser-init block incl. the cc=2 branch @0x73), 0xdf9–0xe31,
0x2a7–0x2de, 0x91c–0x943. No new WAIT/park semantics beyond R1' census.

## 6. pcst substate observations (R15 §6 residue, corpus-wide)

Full-corpus pcst histogram (2136 samples, only 5 distinct values):
idx1→substate 0x036 (×41), idx25→0x11d (×8), idx26→0x013 (×91),
idx34→0x3e0 (×1633, arg-live 0x1F), idx35→0x000 (×363).
KEY: the wall substate is CONSTANT (0x3e0 across all 1633 samples) — combined
with R15's arg saturation 0x0E→0x1F this reads as "loop cmd parked in wait-
state 0x3e0 with counter pinned at max", not a rotating internal counter.
Too thin to model further offline; H15's parser-window reads are the next
discriminator (RESULT/QUANT static ⇒ CABAC-data stall vs live ⇒ bit-supply).

## 7. Queue effect (R5 hygiene)

- H13: expected-values table corrected in place (§4) — cmd-echo capture becomes
  a POSITIVE test of cascade vector-entry, absence is model-default.
- H14: strengthened — re-arm site 0xf49 now provably on a reachable path; if
  MINT_VEC_BASE moves at runtime, the cascade mystery resolves as vector-entry.
- No new board hypothesis (residue §3 is offline-resolvable: op34/MSP semantics
  = next deepening candidate).
