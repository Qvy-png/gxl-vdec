# HEVC vendor-MCU reverse engineering — offline work roadmap

Loop: `hevc-re work log` (workstation-only, NO board access). Each entry: read this + skill
`v4l2-vpu-benchmarking` (references/gxl-hevc-mcu-bringup.md, gxl-hevc-dec8-state.md),
do ONE bounded RE step, update checklist + worklog, commit. Append one line per
meaningful action to ~/journals/hevc-re.log.

Sources of truth (offline, on workstation):
- Vendor modules: ~/Code/tvbox-extract/{amvdec_h265.ko, decoder_common.ko, vpu.ko}
- Vendor mcu firmware blobs: the blob_12 family (deployed fw; originals in tvbox-extract)
- Our port: ~/Code/meson-vdec-hevc (mainline meson-vdec hevc path, best 43/150)
- Current wall (2026-12-10, UPDATED entry 13 from board-loop ROADMAP entries 70-73): the
  outputs=0/vdone=195 storm class is ROOT-CAUSED = P4 parked-side STARVE recipe regression
  (pswd grace 100ms < ~130ms/frame; STARVE mpc window [0x6e8,0x701] is healthy VLD
  shift-refill transit) — fixed by default hevc_p4_starve=0 (p4off ko 5663e867 = known-best,
  70-band sustains on board-D-wifi, 3/3 validated on board-A). H7 (nibble-4 arbiter) and H8 (0xa/0xe
  routing) both DEAD for this class per board loop. Remaining wall = parser-core freeze class
  (pcst=a41f03e0, rd frozen); H12 (P10 on clean p4off base) is the armed board rung —
  ENTRY 74 UPDATE: zero-touch fired on returning board-D-wifi but INCONCLUSIVE (P10 never fired;
  early fc000000 stall ~59 frames; h12 outputs-counter harness bug fixed — was grepping
  gst-log for dev_dbg, always 0, now dmesg per run); board-D-wifi lost on per-roll reboot again
  (power cycle needed).

## Checklist
- [x] **R0 — EVALUATE CHEWITT PATH (DONE 2026-12-10 entry 2 → docs/re-chewitt-eval.md)**: verdict MERGE —
      his gxl_hevc.bin == mainline golden (no new open fw) BUT his video_ucode.bin carries a NEW vendor
      gxl_hevc v0.4 (2025-08, fw/gxl_hevc_v0.4_2025.bin); GXLX HEVC claimed; stateless request-endpoint
      model (DECODE_SIZE per-request end, park 0x0a, resume 0xff-no-IRQ) bypasses our parse-event wall;
      his stall watchdog also aborts (same wall class). Adopt wholesale as 2nd driver → R0b below.
- [ ] **R0b — INTEGRATE chewitt amvdec as second driver (top priority now)**:
      R0b-1 DONE (entry 6): meson-amvdec.ko builds clean in board 7.2 worktree — snapshot
      completed to all 39 upstream files; COMPAT(7.2) edits: dropped codec_vc1.o (7.3-only
      VC1 stateless uAPI, 212 errors) + codec_h264.o (board kernel has no CONFIG_V4L2_H264
      lib; esparser call sites unreachable, WARN stubs in codec_h264_stub.c); new
      amvdec_compat.h defines AM21C/AM21B/VC1_SLICE fourccs. Artifact: artifacts/meson-amvdec.ko
      md5 a31f64a933f0e44f84218a6a10f5b911, BTF-stripped, vermagic 7.2.15-edge-meson64,
      gxlx table = HEVC(gxl_hevc.bin)+MPEG2. ~~ko is INERT on current board DT~~ CORRECTED by
      R0b-2 below: it MATCHES the live DT ("amlogic,gxl-vdec" alias) — never install to the
      modules dir, /tmp staging only.
      R0b-2 RESOLVED (entry 7, NO DTB WORK NEEDED): entry-6 claim "our tree lacks the &vdec
      clocks" was WRONG — our board 7.2 meson-gxl.dtsi:971 already carries the byte-identical
      override (compatible "amlogic,gxl-vdec","amlogic,gx-vdec" + clocks dos_parser/dos/
      vdec_1/vdec_hevc from &clkc + resets RESET_PARSER/esparser — mainline meson-vdec needs
      the same esparser reset). Verified in the SHIPPED deb DTB
      (linux-image-edge-meson64 7.2.15 P180f: clocks=<54,17,153,156> per gxbb-clkc.h,
      resets=<&reset 40>) — the live board DT already satisfies every requirement of his
      probe (reg-names dos/esparser ✓, irq "vdec" ✓, "mbox0" optional-absent ✓,
      esparser reset exclusive ✓). CONSEQUENCE: the ko is NOT inert — modinfo shows alias
      of:N*T*Camlogic,gxl-vdec, so installing it in the modules dir would AUTO-LOAD-RACE
      meson-vdec for the device (first driver registered wins) and silently break
      hevc work log. DEPLOY RECIPE for board-D-wifi: stage artifacts/meson-amvdec.ko to /tmp only
      (doctrine), stop all players, rmmod meson-vdec, insmod /tmp/meson-amvdec.ko, test,
      rmmod meson-amvdec, modprobe meson-vdec to restore. CAVEAT: "amlogic,gxl-vdec" selects
      his amvdec_formats_gxl which ADVERTISES VP9 — S905W (GXLX2) has no VP9; ignore VP9
      negotiation on this board (HEVC+MPEG2 tables are correct). POLICY FLAG unchanged:
      amvdec_hevc.c:420 clk_set_rate(vdec_hevc_clk, 666666666) — decoder-clock vote; board
      loop must diff clk_summary before/after insmod and surface to user.
      R0b-3 (READY NOW, no DTB step): deploy ko to /tmp on board-D-wifi per R0b-2 recipe, test
      `h265parse ! v4l2slh265dec` hevc_1080p30.h265, PASS = outputs>0 (H1).
- [x] **R0 (original scope)**: superseded by the two entries above + docs/re-chewitt-eval.md (full
      original task text preserved in git history at commit 5bace8f).
- [x] **R1 — mcu blob inventory** (DONE 2026-12-10 entry 3 → docs/re-mcu-blobs.md): ISA
      PROVEN AMRISC not MIPS (capstone garbage-rate 99.7-100% for MIPS/ARM/AArch64/RV32 vs
      0 bad words + top4==0 invariant under AMRISC model; scripts/isa_check.py). All 20
      mc_blobs identified via header decode (name string at code_offset−0x300 in
      emmc_full_backup.img; carve offsets verified delta=0). HEVC family: blob_12=gxl_hevc,
      blob_11=g12a_hevc, + mmu variants mapped; vendor container is 48KiB (seg0 GXL,
      seg1 sc2_mmu, seg2 tl1_mmu — carved to fw/). v0.4 = new build (4025/4096 words differ
      vs golden) sharing the skeleton (2× CMD_FETCH poll sites preserved) BUT its code
      overflows 16KiB by 0x35c bytes → needs IMEM_DMA_COUNT raise (hw max 8192 words) — H3.
- [x] **R2 — register-write trace extraction** (DONE 2026-12-10 entry 4 → docs/re-mcu-regwrites.md):
      212 MMIO stores + 300 loads inventoried under the corrected imm16 address model
      (LI value = A field; ISA.md's A=0x1060→DRAM reading was a superseded artifact).
      Per-state write graph over 64 wait-segments; DEC_STATUS echo=4 statically pinned at
      0xb40. Headlines: mcu NEVER writes MBOX/INTR_REQ (wait-instr IS the handshake, F1);
      mcu repositions STREAM_START_ADDR itself ×8 (F2); decode/SAO done are POLLED
      segments 0x16e/0xf3a (F3); **GXL DOES have LMEM_DMA regs** (vendor header + 9 mcu
      poll sites — skill claim corrected, F4); 0xc500-0xc7fc/0xca00 windows are
      mcu-private, undefined in every vendor header — stop register-poking them (F5);
      CPU_TRACE hooks live in shipping fw (F7). R3 unblocked.
- [x] **R3 — vdone-without-output hypothesis** (DONE 2026-12-10 entry 5 → docs/re-r3-vdone-gates.md):
      ANSWER: no mcu state does — vdone is our HOST arbiter accepting the INTR_REQ 0x5xy
      LEVEL. Storm logs = `intr=504 st=05` ×292 (stale parse-ack, 5-kick never consumed)
      vs healthy `intr=500 st=05` ×159 (1:1 with DPB+outputs on record boot). Second gate:
      fw seg 0xc92 PROVES mcu stages DEC_STATUS echo 0xe (NAL_DECODE_DONE, +0xc/0xd/0xf)
      which vendor vh265.c:7441-7510 routes to pic_done but our ISR coerces to parse path.
      H4 mechanism REFUTED (vendor never programs MPRED_INT_EN either — CTRL1 bit24 is in
      the dead clk-forced-on knob). Gates published as H7/H8/H9. R4 pre-answered at §6.
- [x] **R4 — feed-path diff** (DONE 2026-12-10 entry 8 → docs/re-r4-feedpath.md +
      scripts/mc_r4_waitflag.py): INT_CONTROL + esparser feed provably IDENTICAL
      (0x69400091; feed has zero handshake content on both sides; board-B lvl=12B was
      board fault). REAL DIFF FOUND: WAIT_FLAG(SCRATCH_E) bit1 lifecycle — vendor sets
      it at slice-header and NEVER clears on normal parse-next/5-kick (steady state 0x3;
      clear+ACTION_DONE = skip-AU signal), while our parse_next_kick (:2541) and ff-ladder
      4-kick rung (:3345) clear bit1 every parse-next → our mcu samples wf=1 in the parse
      phase where vendor samples wf=3. MCU reads SCRATCH_E at exactly 2 fw sites
      (0x531/0x568), both immediately before the LMEM_DMA triple → host→mcu signal at
      the LMEM/frame-write gate, invisible to P6's park-snapshot methodology. Queued as
      H10. ~~signal at the LMEM/frame-write gate~~ CORRECTED by R6: 0x531/0x568 read
      SCRATCH_D=SCALELUT (word-indexed header 0x30cd→byte 0xc334), NOT WAIT_FLAG;
      true SCRATCH_E/WAIT_FLAG (0xc338) reads = fw 0x7c6/0xf2d (snapshot-to-cell in
      decode-service). The bit1 lifecycle delta itself STANDS (H10 rewritten).
- [x] **R8 — parser fetch-halt (DONE 2026-12-10 entry 11 → docs/re-r8-parser-halt.md)**:
      deepening. CMD_FETCH (0xc450) polled at exactly 2 mcu sites/blob (mask LI 0x1000,
      fetched cmd decoded → DEC_STATUS echo = the st=4/8 parse-event generator);
      CMD_STATUS (0xc454) has ZERO mcu refs — pcst is a host-only mirror, poll-theories
      dead. The mpc=0x700 park is a WAIT instr (golden 0x701) ⇒ mcu is the VICTIM,
      parser core the culprit: pcst=0xa41f03e0 = frozen mid op-0x29 (table idx 34,
      second-to-last cmd before END; count field is live progress) despite lvl=2.16MB
      ⇒ host "wake the mcu" probes are dead ends; P10 (hevc_recover port: SW_RESET3
      pulse + parser-core off/on + 37-cmd program re-send) is the mechanistically
      correct rung and has NEVER had a clean measurement (P4 storm poisoned its ladder)
      → H12. Vendor watchdog condition parity confirmed (10 ms timer, PARSER_INT_STATUS
      bit6==0 + LEVEL>0x200 + receiver-inactive = our wall signature). ~~OPEN: imm≥0x1000
      out-of-window class~~ RESOLVED by R9 below.
- [x] **R9 — imm≥0x1000 out-of-window class (DONE 2026-12-10 entry 12 → docs/re-r9-immwindow.md)**:
      deepening, closes R8 §4. LOADS: byte model proven out-of-window — 110 sites/46 distinct,
      108 name against vendor headers, ALL in VDEC_HEVC engine block (IPP TOP/DBLK/MPP-weight/
      SAO/IQIT-SCALELUT; global word = 0x3000+imm/4). Pre-WAIT staging = LOAD SAO_INT_STATUS
      (0x1810→0x3604) → stash → WAIT ⇒ mcu awaits frame-write/SAO-stage event ⇒ H9 updated
      (tracer must sample 0xd810 + 0xc810 + IPP_TOP_STATUS 0xd004 at park). STORES split into
      TWO families: ops 0x24/0x25 = LMEM/DMEM staging (VLD coefficient cells, 0x800/0x2000
      blocks — NOT MMIO; R2's 212-store count inflated ~2x by these) and ops 0x28-0x2f =
      real MMIO writes: DEC_STATUS echo 0x8300 x44/x45 (ops 0x29/0x2a/0x2b) + mcu PROGRAMMING the engine itself (IPP_TOP_CNTL,
      WEIGHT/CANVAS tables, SAO_VERSION kick, VLD_STATUS_CTRL, DC_SCALER, DOS_SW_RESET0,
      APB_ERR_STAT, MCRCC_STALL) — mcu is the engine sequencer, host ownership assumptions
      incomplete. v0.4 read-set identical (46 distinct) ⇒ H3 skeleton parity. Residue open,
      non-blocking: unaligned 0x3f80-0x3fff DOS writes (debug/trace area candidate), 4-5
      bit15-set load anomalies. Do NOT poke either from boards.
- [x] **R1' — hot-loop / WAIT-site diff (DONE 2026-12-10 entry 13 → docs/re-r1p-hotloop.md)**:
      H3-designated prereq, deepening step (checklist R0-R4/R8/R9 already closed; R0b-3/H12
      are board-loop items). ISA re-verified (top4==0, all 3 images) before disasm. FINDINGS:
      (1) v0.4 code extent 0x10d6 (image 0x10d7 words = 0x358B overflow past 16KiB; R1's 0x35c
      = trailing-word counting) — file tail past 0x10d7 is zero padding, so H3 must size
      IMEM_DMA_COUNT from the IMAGE extent, not the 9216-word file count (> 8192 cap).
      (2) WAIT census golden 65 / blob_12 64 / v0.4 70 — v0.4 has 2 WAITs in the OVERFLOW
      region (0x10ac, 0x10d6): NEW park points blob_12/golden physically cannot reach. 0x10ac
      = grown done/ff LMEM-dump handler (SCRATCH_F read 0x10a6 + LMEM_DMA ADR/COUNT 0xd44/48).
      (3) CMD_FETCH parse-echo sites preserved but relocated (+63/+80 words: 0x12f/0x2e5 →
      0x16e/0x335), same LI-mask→LOAD-0x450→echo shape. (4) WAIT_FLAG/SCRATCH_E surface grows:
      blob_12 2 decode-service reads (0x7c6/0xf2d, = R6 sites) → v0.4 keeps those (0x7df/0xfd3)
      + 2 early debug/trace reads (0xb0/0xb5, with SCRATCH_G/H) — H10 premise needs revisit
      under v0.4. (5) SCRATCH_F stays read-only in v0.4 (0x10a6 bit15-clear = read; R7
      invariant holds). (6) In-window sites re-laid-out (early +64 cluster then scattered,
      +4 new in-window WAITs) — do NOT map blob_12 mpc values 1:1 onto a v0.4 roll.
      SCOPE LIMIT: branch-displacement model UNVERIFIED (ISA.md known pairs fail both
      conventions) — no CFG/loop analysis this step; resolving it = next deepening candidate.
      → RESOLVED by R10 (entry 14): field was bits 18:6 not A[21:9]; anchors were right.
- [x] **R10 — branch-displacement model (DONE 2026-12-10 entry 14 → docs/re-r10-branchmodel.md)**:
      deepening (R1'-designated). Full-grid brute force (every bitfield x sign x base x scale,
      scored over ALL 417 golden branch sites) pins a UNIQUE winner: **disp = bits 18:6,
      13-bit signed, word units, target = pc + disp** (0 anomalies golden/blob_12/v0.4 =
      417/405/448 sites; runner-up 16). Three independent runtime anchors pass: 0x3e7->0x273
      (dispatch head, in-degree 28), 0x3fe->0x26 (WAIT), 0x771->0x771 SELF-POLL (= Dec-9
      "branch-if-zero self"). ISA.md was right on width/sign, WRONG on position (claimed
      A[21:9]) — entry 13's "both conventions fail" was that field-position error. dis3.py +
      ISA.md + cfg_entries.txt corrected in amrisc-re (local repo, no remote). CFG first
      fruits: live hot regions (idle 0x1ea, VLD 0x6e8-0x701, done 0xf2f-0xf33) have ZERO
      branch in-degree ⇒ entered by WAIT-resume fall-through, not branches; static reach
      from 0x0 = 391/3992 (indirect DEC_STATUS dispatch unmodeled = next offline step).
      DEAD ENDS closed same entry: image-truncation theory + wrap-mod-4096 were artifacts
      of a mid-analysis 11-bit field truncation, retracted — shipped images complete as
      loaded. op30 condition-selector (B[8:6]) semantics OPEN. No new board hypothesis
      (queue hygiene R5); H3 gains: v0.4 overflow region now exactly disassemblable.
- [x] **R11 — v0.4 overflow region exact disassembly (DONE 2026-12-10 entry 15 →
      docs/re-r11-overflow.md)**: H3-designated deepening. ISA re-verified (top4==0 ×3,
      file(1)=raw data) before disasm. Overflow anatomy: 0x1000-0x1002 = DISPATCH-LOOP TAIL
      (LOAD DEC_STATUS → b→0x2a6 dispatch head; block has zero static branch in-degree ⇒
      entered via indirect DEC_STATUS dispatch) + 0x1004-0x109f = done-path context/LMEM
      DUMP HANDLER body (0x1010-0x109f byte-exact == blob_12 0x5ee-0x67d, delta +0xa22;
      entry site 0xfd1 byte-parallel to blob_12 0xf2b) + 0x10a0-0x10ab dump preamble
      (SCRATCH_F read, LMEM_DMA ADR/COUNT read-only confirms, LI 0x1000=full-LMEM) +
      WAIT 0x10ac + 0x10ae-0x10d5 deferred-dispatch chain (8 cond exits to in-window
      service handlers) + terminal WAIT 0x10d6 (last word of image). KEY CROSS-CHECK:
      ZERO of 1252 board-log mpc samples lie in the blob_12 dump-handler window
      0x5e2-0x6b0 ⇒ the handler NEVER fires under our host protocol today ⇒ H3
      park-signature REVERSED: parking at 0x10ac/0x10d6 on a v0.4 roll = dump path
      NEWLY FIRED (real behavior delta), not a relocated-normal-park. DMA poll 0x971
      reads LMEM_DMA_CTRL+WRRSP_LMEM(0xd4c), writes 0x3e00/0x3e01 (R9 residue explained
      as mcu progress staging). DEC_STATUS byte-1 step-code channel found + audited
      (transient — host full-word writes wipe it) → H13. Residue: op30 polarity still
      open; indirect-dispatch table model = next CFG step.
- [x] **R12 — DEC_STATUS dispatch model (DONE 2026-12-10 entry 16 → docs/re-r12-dispatch.md)**:
      R10/R11-designated CFG step. The "indirect dispatch" is NOT a jump table: blob_12
      router = two-phase WAIT-resume **linear compare chain** (phase-1 LD DEC_STATUS@0x2f,
      phase-2 head LD@0x62, arms 0x67–0xf6 each = LD SCRATCH_3/SHIFTED_DATA → ST step-code
      to DEC_STATUS byte-1 → b→handler 0x699/0xa56/0xaca/0xc92/0xd58/0x20d or b→idle head
      0x266). **op2-zero = idle-return marker head** (golden 0x273/blob_12 0x266/v0.4 0x6a,
      ×5 in v0.4), not an indirect jump. BRANCH cc FIELD PINNED (closes R10 residue):
      bits 21:19 constant per opcode over 1270 sites/3 images (op31 cc=7 uncond, op30 cc=0
      flag-conditional, bit5==r==0 everywhere); condition comes from the preceding ALU op's
      flag — per-site selector was a misnomer. EMPIRICAL (st,mpc) table from 670 board-log
      samples: st=04 ×646 → VLD-refill WAIT window 0x6f0–0x6f3 ×598 (R8 victim model
      runtime-CONFIRMED: mcu WAITs on engine events at the wall, never polls DEC_STATUS →
      host re-kicks provably dead, H12 stands), st=05 ×22 → handler D re-poll 0x716–0x728.
      Inventory: DEC_STATUS word-loads 21/21/**27** (v0.4 +6 incl. relocated dispatcher
      head 0x6c + self-spin 0x6d), byte-1 step stores 29/35/38 (re-confirms R11). v0.4
      cc=2 branch @0x73 (parser-init block) = new class, H3 first-suspect if parser-init
      misbehaves. H13 strengthened: step codes mark WHICH DISPATCH ARM ran → router-level
      telemetry. No new board hypothesis (queue hygiene R5).
- [x] **R13 — H13 step-code decode table (DONE 2026-12-10 entry 17 → docs/re-r13-stepcodes.md)**:
      deepening (checklist closed). Byte-1 (0xc301) channel = 5 staging classes,
      identical skeleton all 3 images: cmd-echo ×1 (blob_12 0x68: dispatch head
      echoes the host command into bits 15:8), const ×3 (0x08 SLICE_SEGMENT_DONE
      @0x7eb done-path, 0x20 DECODE_BUFEMPTY @0x6af starve, 0x00 DEC_IDLE @0x926),
      copy ×4 (SCRATCH_I/NAL_SEARCH_CTL, IPP_TOP_STATUS 0xd004, SHIFT_STATUS-hi,
      DMEM cell), computed ×26 (op1e DMEM extracts; 11 = never-fired dump cluster).
      Sibling slots: cascade snapshots cmd→SCRATCH_0 b1, VLD SHIFTED_DATA→b2/b3+
      SCRATCH_1 b3, DMEM→SCRATCH_G (DEBUG_REG1) + SCRATCH_1 — NOT cleared by the
      word echo ⇒ H13 tracer upgraded to poll SCRATCH_0/1/2/4/5/8/G (+0xc348).
      Explains parked dinfo=0x7 (DECODE_INFO receives dispatch stamps). ENTRY
      REFINEMENT: cascade 0x67-f6 has ZERO static in-degree; preamble 0x0b-0x24 =
      AMRISC interrupt vector table; mcu re-arms MINT_VEC_BASE(0xcc08) from
      SCRATCH_I at 0xf48/49 — dispatch is vector-driven, host controls vector
      base via NAL_SEARCH_CTL (unexplored hazard, tracer can log it). Negative
      criterion: byte-1 all-zero at 5 ms poll ⇒ vector-entry theory wrong.
      v0.4: vocabulary SAME (dump cluster relocated to overflow 0x1074-0x1092,
      11 sites byte-parallel) ⇒ table ports to H3 roll unchanged.
- [x] **R14 — AMRISC vector table + MINT_VEC_BASE (DONE 2026-12-11 entry 18 →
      docs/re-r14-vectors.md)**: deepening (R13 §4-designated). Vendor
      `amrisc_regs.h` recovered from scratch → `external/vendor-regs/` NAMES the
      mcu control block: MINT_VEC_BASE=0xcc08, MCPU_INTR_MSK/REQ=0xcc10/14,
      CPU_TRACE=0xce00 (corrects R2-F5 "undefined"). ADDRESSING CORRECTION:
      direction = opcode class (0x18/19/1f/20 read, 0x24-0x2f write), NOT bit15
      (264 write-class stores have bit15 clear; imm16≈A×8+lane explains the
      correlation) — R13 byte-1 census UNAFFECTED (29/35/38 both rules) but its
      SCRATCH census missed mcu's OWN SCRATCH_I writes (blob_12 0x9ed/0xa01,
      v0.4 0xa58/0xa6c; golden never writes it) ⇒ R13 host-vector-base hazard
      BOUNDED: vendor mc overwrites SCRATCH_I in VLD service before the re-arm.
      VECTOR TABLE: identical 5-entry skeleton ×3 images (entry0 bif→parse
      service guarded by SCRATCH_0 b3 bit7; +0xa re-test loop; +0x15
      DECODE_SIZE→CPU_TRACE stamp; +0x17 STREAM_RD ack; +0x18/19 PARSER-IRQ
      LD 0xc484→RTI; v0.4-only +0x1b→idle-head; then WAIT+RTI). BASES:
      golden/blob_12 0x0b, **v0.4 0x4b — whole preamble shifted +0x40 = 4×0x10 =
      host auto NAL_SEARCH_CTL value** (block-index theory, suggestive NOT proven
      — golden works with SCRATCH_I=4 at block 0). MINT_VEC_BASE written exactly
      ONCE per image (golden 0xf84/blob_12 0xf49/v0.4 0x0fef, identical shape),
      inside the per-picture decode-done handler ⇒ fires per frame on vendor fw.
      BONUS: v0.4-ONLY MPSR/MPC_*/CPC_*/CINT_VEC_BASE read cluster 0xb50-0x10b4 =
      parser-core inspection path blob_12 lacks (H3 delta surface); mcu writes
      IMEM_DMA_CTRL ×4-5 = fw self-reload path exists. Open: vector formula +
      mcu's SCRATCH_I value ⇒ H14.
- [x] **R15 — parser-cmd program ISA (DONE 2026-12-11 entry 19 → docs/re-r15-parsercmd.md)**:
      deepening (checklist closed; attacks the wall class directly). Field model
      **cmd16 = op[15:12] | svc=bit12 | sm[11:10] | arg[9:0]** proven by mcu LI-0x1000
      mask + 341 pcst samples mapping 3/4 classes onto table words EXACTLY (idx 1/26/35);
      wall = idx 34 0xA40E opA-sm1 with LIVE arg 0x0E→0x1F (only long-running command
      in the program — counter-saturation candidate). 9 svc call points {op1×4, op9×3,
      opF, op7}; SKIP_CFG = LE resume-index byte lists {11,9}/{15,20,20,27}/{16,25,27,0}.
      R8 REFINED: CMD_FETCH site-2 decode = bit14 extract → ST?2a DEC_STATUS BYTE-1
      (H13 step channel), NOT the st=4/8 echo (those come from LI r9,{4,5,6,b} dispatch
      arms 0xb31-b4e→0x26a). BIGGEST FIND: mcu↔parser-core interface includes
      **PARSER_MANUAL_CMD 0xc4ac (×4 sites, LI 0x1483 = well-formed injected cmd16)** +
      **MEM_RD/WR_ADDR+MEM_RW_DATA 0xc4b0-4b8 cluster (parser internal-memory shuttle,
      cells 0x20/0x48 = the RPM data path)** — vendor host never touches them, chewitt
      AV1 proves the MEM window live. Program is host-provided ⇒ ports to H3 unchanged.
      Queued H15 (parser-window read-only tracer at park, settles op-0x18 direction +
      names the resource idx-34 waits on). Residue: op0/op8/opA exact semantics = parser
      RTL, offline-unreachable; substate lo-16 unmodeled.
- [x] **R16 — full static CFG + runtime cross-check (DONE 2026-12-11 entry 20 →
      docs/re-r16-cfg.md)**: deepening (R10-designated CFG gap). REFUTED the
      boot-only entry picture: it reaches just 375/4096 blob_12 words and explains
      4/40 observed mpc (2249-sample corpus). NEW: **SPIN-EXIT model** — the mcu
      parks in tight backward/self op31 spin loops too, and the interrupt+RTI
      resumes pc+1 of the spin branch (loop exit IS the interrupt); one added
      edge rule lifts reach to 2601/4096 and covers 33/40 observed values
      (golden 2636, v0.4 2805; ISA gate re-passed ×3 first). Residue 7/40
      (cmd-poll 0x1db, idle-poll 0x3ef) sit at FORWARD-jump fall-throughs =
      call/return via MSP emulation (op34 cluster @0x3fa-0x480), offline-open —
      next deepening candidate. CONSEQUENCES: cascade 0x67-f6 statically dead +
      zero runtime hits ⇒ live dispatch = vector entry0→0x738 + echo arms
      0xb31-b4e (R15 §2 confirmed); R11 dump window now 207/207 reachable ⇒
      entry-CONDITION-gated not reach-gated; MINT_VEC_BASE re-arm @0xf49 now
      reachable (H14 strengthened); H13 expected-values CORRECTED (cmd-echo
      @0x68, 0x08@0x7eb, 0x00@0x926 all in dead code — capture = positive
      cascade-vector test, absence = model default); pcst wall substate proven
      CONSTANT 0x3e0 ×1633 (with arg 0x1F saturation = parked loop cmd, not
      rotating counter). v0.4: overflow 0x1000-0x10d6 fully reachable (H3
      count=0x1100 re-confirmed).
- [x] **R17 — call/return model (DONE 2026-12-11 entry 21 → docs/re-r17-callreturn.md)**:
      deepening (R16-designated residue). VERDICT: **NO call/return mechanism exists** —
      op34 = MSP push/pop register save (imm bits18:6 negative, pre-WAIT cluster; boot
      op34 = MSP init; MSP never via LOAD/STORE, 0 hits ×3 images) and the 6 RTI words
      are pure interrupt returns. Residue closed by TWO mechanisms: (1) VECTOR HEADS —
      the cmd-poll dead run is exactly the cascade 0x067..0x265 headed by the same
      `op20 test LMEM[0x60] b7` guard as vector entry0 (skeleton identical ×3 images:
      golden 0x0a/0x6e/0x11f, blob_12 0x0a/0x67/0x111, v0.4 0x04a/0xe0/0x150); head
      0x111 = CMD_FETCH parse-service, has ZERO static in-degree ⇒ hardware-vector
      entry. (2) BRANCH-SQUASH — pending LEVEL IRQ re-fires inside a handler, RTI
      resumes pc+1, forward branch squashed: sites 0x3e6 (STREAM_RD-ack handler,
      vector 0x020→0x3e1; continuation stages RPM at 0x3e9) + 0x77f. FINAL MODEL:
      roots{0}+vec{0x111}+squash{0x3e6,0x77f} ⇒ reach 2850/4096, **40/40 observed mpc**
      (every component ablation-proven load-bearing; 119 fwd-op31 sites, only 2 squashed
      — selective, not the rejected 4096 over-approx). RUNTIME NAMING: wall spins are
      now identified services — 0x1dc-0x1df↔CMD_FETCH parse-service (st=04 intr=506
      pcst=fc000000), 0x3ef-0x3f1↔STREAM_RD-ack re-serve loop (st=04/05 intr=505
      pcst=84100013, rd/lvl frozen) ⇒ mcu faithfully re-serves dead upstream resources;
      H12/P10 stands. H14 expected-values SHARPENED (base must arm 0x67/0x111 family —
      else model reopens); H3 v0.4 heads noted. No new board hypothesis (R5 hygiene).
- [x] **R18 — dump-handler entry condition + op30 polarity audit (DONE 2026-12-11 entry 22
      → docs/re-r18-dumpgate.md)**: deepening (R11 §7 + R16-designated). Entry-arm census
      corrected: golden/blob_12 have FOUR arms into the dump window (main + 3 secondary
      sub-entries), v0.4 only TWO — secondary arms folded into its reorganized preamble
      (which adds op28 r=21 + LI 0x1620 staging and redirects cond-exits to DMA-poll
      0x971 vs blob_12 idle 0x906). MAIN GUARD BYTE-PARALLEL ×3 images: spin-park resumes
      at `op20 test LMEM[0x87] b4 → r8; op11 A=9 B=0 r=8; op30 → dump` — evaluated every
      frame on the live done path, never fires (0/2249). **Gate = LMEM[0x87] bit4, which
      has NO bit-op writer anywhere** (only bit0→bit8 latch copies in idle/DEC_IDLE
      regions) ⇒ written via block staging or DMEM image ⇒ R11 §4 "vendor host arms via
      discipline we don't replicate" CORRECTED: no host DEC_STATUS command reaches the
      guard — dump is an mcu-internal staging/anomaly latch; its own arming signal is
      [0x67] bit8 (WAIT_FLAG cache, set by the preamble at 0x681/0x68e/0x10a6, self-tested
      at sub-entry 0x699/0x6a7). op30 polarity: NOT statically decidable (entry0 guard
      cell [0x60] proven multi-bit status, not raw cmd — both st=05 and st=ff runtime in
      the svc) — and IRRELEVANT for H3: a v0.4 park at 0x10ac/0x10d6 = dump executed under
      either polarity; if it fires, chase v0.4's new staging ops, not our command writes.
      Residue (low priority): op29 operand class @arm 0x64, op24/25 staging encoding,
      op11 A=9 family semantics. No new board hypothesis (guard cell is LMEM =
      host-unreadable; mpc park remains the only observable). ~~guard cell LMEM~~
      CORRECTED by R23: guard = 0xc438 SHIFT_COMMAND bit 20 = HOST-READABLE.
- [x] **R19 — full AMRISC control-block census + cluster semantics (DONE 2026-12-11 entry 23
  → docs/re-r19-ctrlblock.md)**: deepening (R14 §6-designated "v0.4-only inspection
  cluster = H3 delta surface"). ISA gate re-passed ×3. **R14 §6 CORRECTED: the cluster
  is NOT v0.4-only** — golden 62/blob_12 60/v0.4 70 control-block sites, byte-parallel
  relocated (R14's claim was a window artifact: same-address compare vs relocated
  skeletons). DUAL-WINDOW addressing resolved: mcu DM 0xc000-0xc214 = AMRISC block,
  host DOS mirror 0xcc00-0xce14 (our mpc read 0xcc18=MPC_P anchors it); DEC_STATUS/
  SCRATCH shared at 0xc300+. Cluster semantics = boot self-snapshot + dump-handler DMA
  arm (never fires) + **per-picture done-service telemetry → CPU_TRACE 0xce00**
  (mcu writes ×12-15/image, vendor host NEVER reads it — free channel). TRUE v0.4-only
  deltas: **MAC/ACC unit usage (ACC0REG1 ×7, gates 3 branches, exports to SCRATCH_1 +
  CPU_TRACE; op1e↔MAC hypothesis)** + MPC_W read + preamble CPC_D/E tests + 3 extra
  LMEM_DMA_COUNT writes + parser-init preamble block (SHIFT_STARTCODE/PARSER_INT_CONTROL
  reads, cc=2 branch @0x73). GUARD-CELL IDENTITY COLLISION: R18's "LMEM[0x87] b4" =
  0xc438 HEVC_SHIFT_COMMAND under the shared-window reading (zero mcu writes ×3 images;
  vendor host writes bit4 via process_nal_sei SEI shuttle (1<<7)|16; our port defines
  SEI_DAT/SEI_DAT_DONE but never issues them, zero SHIFT_COMMAND writes; wall clip has
  1 SEI NAL at head) → H16 queued. Reachability: blob_12 34/60, v0.4 52/70 sites reach;
  zero mpc corpus hits at any site (fast telemetry, not parks — no falsification).
  Queue: H13 += CPU_TRACE 0xce00 poll; H14 witness moved to CPU_TRACE; H3 suspects
  re-pointed (ACC/op1e + preamble, not the shared cluster); H15 += 0xc438 read.
- [x] **R20 — residue sweep (DONE 2026-12-11 entry 24 → docs/re-r20-residues.md)**:
      deepening (R19 §7/R18 queued residues). ISA gate re-passed ×3. METHOD FIX:
      R19's exact-imm census MISSED byte-lane-offset sites — with lane masking +
      dual-view name priority (amrisc wins imm≤0x214 + mirror 0xc00-0xe14), all
      3 images write ACC1REG1/2 lanes (golden 14/blob_12 13/v0.4 21 MMIO sites).
      VERDICTS: (a) op20/op1f B = BIT INDEX (B spans 0-15; guard family A=0x87
      B=4 ×132/133 sites ×3) → ~~H16 bit-4 premise CONFIRMED~~ RETRACTED by R23
      (lane bits are address: B=4 at byte 0xc43a = SHIFT_COMMAND word bit 20). (b) op1e↔MAC
      REFUTED as stated (blob_12: 418 op1e sites, zero ACC reads; adjacency
      only 3/9) — true v0.4 delta = 8 NEW reads (ACC0REG1 ×7 + MAC_CTRL1 ×1),
      3 feeding branch gates with no blob_12 counterpart; MAC block is
      mcu-private (not in mirror band) but SCRATCH_1 0xc304 export = host
      witness on an H3 roll. (c) 0xc214 = CPU_TRACE slot 5: per-picture
      MCPU_INTR_MSK breadcrumb (done-service LD INTR_MSK→ST 0xc214/0xc216→
      re-read+test; service ST 0xc214 then ST INTR_MSK-via-mirror); whole
      0x200-0x21c band 37/40/43 WR, ZERO fw reads → host-readable 0xce14/0xce16
      free telemetry → H13 poll set += those. (d) golden MPSR writes @0xd4e/
      0xd58 = dead under R17 model (0 corpus hits, unreachable; blob_12/v0.4
      have ZERO MPSR writes) — vestigial self-park, CLOSED. No new board
      hypothesis (queue hygiene R5).
- [x] **R21 — v0.4 delta surface exact analysis (DONE 2026-12-11 entry 25 →
  docs/re-r21-v04delta.md)**: deepening (R19/R20-designated H3 first-suspects).
  ISA gate re-passed ×3. **MAC/ACC delta = telemetry + latch reads, NOT a new
  compute datapath**: v0.4 9 read sites (MAC_CTRL1×1+ACC0REG1×7+MAC_CTRL2×1 vs
  ×1 both others), all genuine insertions (no masked counterparts); the ACC
  "service" 0x878 is the SHARED park block (golden 0x882/blob_12 0x85f parallel,
  ST 0xc380→WAIT→MAC_CTRL2→WAIT→MBOX1) with a 1-word ACC read prepended — ZERO
  corpus hits in its window (never runs under our protocol); only functional
  consumer = ACC[12:8]→bif gate @0x321, statically UNREACHABLE; done-path 0x94a
  exports ACC0REG1→DMEM 0x13869 + **CPU_TRACE slot 1 0xce01 = true host witness
  (R20's SCRATCH_1 claim CORRECTED — store @0x2cb writes live-in r8, parallel
  blob_12 0x286)**. Preamble "parser-init" block 0x6f-0x8f = cc=2-gated parser
  inspection SNAPSHOT (reads only SHIFT/CABAC/PARSER_INT_* + IQIT, MSP re-init;
  zero host-visible writes ⇒ observation-only, not re-init). BONUS: wall-hot
  vector +0x15 service v0.4 0x431 ≡ blob_12 0x3e1 at +0x50 (same DECODE_SIZE→
  CPU_TRACE stamp + MEM shuttle), ONLY delta = gates redirect into ACC service.
  H3 re-pointed: risk DOWNGRADED; park predictions §4 (0x43f-0x441 = same wall
  relocated; 0x87a/0x87c = ACC path fired = real delta; 0x10ac/0x10d6 = dump).
- [x] **R22 — op24/25 staging encoding + DMEM cell map (DONE 2026-12-11 entry 26 →
      docs/re-r22-staging.md)**: deepening (R18 §7 + R9 §2 designated residue). ISA
      gate re-passed ×3. **Address model RESOLVED: byte = 0xc000 + (imm16 & 0x7fff)**
      for all data-movement ops — pinned by 3 anchors (DEC_STATUS read op20[0x300] ↔
      echo write op29[0x8300]; H13 byte-1 0x8301→0xc301; IPP_TOP_CNTL 0x9000→0xd000);
      bit15 = per-op MODE flag with hard invariants (op26/27 never set, op28/2f always
      set, op24/25 mixed), NOT address, NOT direction (r9 double-store dataflow).
      BAND MAP: LMEM latches 0xc218-0xc2ff (op26/27 B14) | shared regs 0xc300-0xc4ff |
      **SKIP_CFG resume-index cells 0xc3fa-0xc3ff replayed to STREAM_START_ADDR
      0xc408 = R2-F2 mechanism found** | mcu-private context latches 0xc500-0xcfff
      (R2-F5 "undefined window" = mcu scratch — host-poke futility explained) |
      engine 0xd000-dfff | **DMEM staging band 0xe000-0x13fff**: VLD/CABAC mirrors
      0x13049/0x13849, progress 0xfe00/0xfe01, event snapshots 0xff01/0xfd01,
      readbacks 0x13c90/0x13cbc (only 4 read sites, cells never fw-written). Staging
      = FLIGHT RECORDER not datapath (189-196 stash pairs/image; dump handler is the
      only export) — closes R9 §2 + R18 §7. CORRECTIONS: golden's 2nd wf-cache =
      0x9002→0xd002 not 0xf02 (per-fw cells, H10 note holds); R9 "word index" →
      masked BYTE model in DMEM band; Dec-10 "DRAM window = workspace" WRONG (RPM
      chain is multi-MB; DMEM is VDEC-internal). Runtime corpus: VLD window
      2083/2249, dump 0 ✓. v0.4: same vocabulary, new cells only in cold ACC/park
      block + preamble ⇒ H3 unchanged. DMEM band host-unreadable ⇒ **no new board
      hypothesis (R5); H13 poll set stands**. Residues: bit15 mode semantics
      (window-select vs strobe, op24/25 only), who populates 0x13c90/cbc, op2c-e
      lane encoding.
- [x] **R23 — dump-guard cell identity adjudication (DONE 2026-12-11 entry 27 →
  docs/re-r23-guardcell.md)**: deepening (checklist closed; R18/R19/R20 live
  identity collision: "LMEM[0x87] b4" vs "0xc438 bit 4" — same instruction under
  two field conventions, ×8 apart). ISA gate re-passed ×3. **M1 (masked-byte,
  lane IN address) CONFIRMED for the read/test family** by the runtime-named
  PARSER_INT_STATUS double anchor (golden 0x3fc final-state + 0x23 vector ack:
  M1→0xc484 ✓, M2(×8)→0xc480 ✗) + H13 byte-1 stores (0x301) inexpressible under
  M2. GUARD = **HEVC_SHIFT_COMMAND word bit 20** (byte 0xc43a B=4; family 132/
  132/134 sites uniform lane-2 + 1 lane-0 status arm/image), field-named via NEW
  TXHD `secure_apb.h` recovery (carved to external/vendor-regs/
  secure_apb-hevc-txhd.h, 722 HEVC_* regs w/ bitfields, same IP word index):
  bit 20 = **element_read_data[24]** — parser element-read result bit, ZERO fw
  writes ×3, vendor host writes only low-byte commands (h265ko.dis @0x116ec
  SEI shuttle = 0x90) ⇒ purely hardware-driven ⇒ R18 "anomaly latch"
  concretized AND now HOST-READABLE at 0xc438. Guard block re-read: op30 @0xf2b
  target = 0x5e2 = R11 dump window head (first DIRECT proof the guard arms the
  dump). CORRECTIONS: R18 identity wrong (bit-op-writer claim survives), R19
  register-right/bit-wrong, R20 "H16 bit-4 CONFIRMED" RETRACTED; BONUS FLAG:
  golden 0x3ee reads DECODE_SIZE 0xc35c (old-convention "never reads" claim
  dead; T3 verdict likely stands — snapshot not gate; re-audit queued). H16
  REWRITTEN (bit 20 observable); H3 dump-park trigger now named. Residues:
  op11 A=9 predicate semantics, op20 bit-order assumption, TXHD→GXL field
  transfer, DECODE_SIZE re-audit. No board state touched.
- [x] **R24 — DECODE_SIZE (0xc35c) full-access re-audit (DONE 2026-12-11 entry 28 →
  docs/re-r24-decodesize.md)**: deepening (R23 §7-designated). ISA gate re-passed ×3.
  Census under M1: reads 5/5/6 (golden/blob_12/v0.4), writes ZERO ×3 — old-A-convention
  control = 0 hits ⇒ Dec-10 "never reads" claim fully explained as scan artifact.
  FIVE site classes, byte-parallel ×3: (1) dead-cascade latch; (2) vector +0x15 stamp
  INSIDE the wall spin — blob_12/v0.4 → CPU_TRACE 0xce00 telemetry, **GOLDEN →
  IMEM_DMA_CTRL 0xcd00**; (3) VLD-refill latch (live corpus 16 hits) — golden kicks
  SAO_VERSION with the value; (4) done-handler staging (live corpus 18 hits) — cells
  + pre-WAIT ALU, no branch consumer; v0.4 has a 2nd duplicated site 0x722; (5) cold
  handler — golden/blob_12 echo DECODE_SIZE into DEC_STATUS full word (st-nibble
  pollution source candidate if it ever fires), v0.4 writes PARSER_VERSION/
  MPRED_VERSION kicks instead (H6 becomes a POSITIVE prediction on a v0.4 roll).
  VERDICT: **no read feeds any branch ⇒ no watermark gate ⇒ T3 + Dec-10 accumulation
  FAILED verdicts STAND on new grounds** (no-gate, not no-read; T3's 1/3 = lottery).
  NEW HAZARD (§4): IMEM_DMA_CTRL bit15 = DMA start (pinned by chewitt loader
  0x8000|(7<<16) recipe) ⇒ golden class-2 store of any watermark ≥0x8000 = spurious
  IMEM self-reload = fw self-corruption — candidate mechanism for the mislabeled-
  golden 0/5 incident; and **our esparser feed hook (esparser.c:405) is NOT gated on
  hevc_vendor_mc** → mainline-protocol run on golden fw arms the same path — ko
  one-liner flagged for board loop. H13 += 0xce00 = watermark witness on vendor-mc
  runs. Residues: golden +0x15 firing under mainline protocol unmeasured; op11 A=9
  (carried); class-5 arming command unknown. No new board hypothesis (R5 hygiene);
  no board state touched.
- [x] **R25 — op11 A=9 family semantics (DONE 2026-12-11 entry 29 → docs/re-r25-op11.md)**:
      deepening (R18/R23/R24 carried residue). VERDICT: op11 is NOT an ALU/CMP — A13=9 is
      the byte ADDRESS 0xc048 under M1; family ops 0x10-0x16 = byte-lane MMIO (lane↔reg
      convention 0xc048+k ↔ r8+k), **op10 = LOAD, op11 = STORE** (3 independent anchors:
      C1 latch→SCRATCH_I replay, C2 v0.4 LD SCRATCH_I→op11 MINT_VEC_BASE, C3 co-stores
      with proven write-class ops; "op11=load" leaves the replay source unwritten).
      GUARD: predicate = op20 bit-20 test flag DIRECTLY (op11@0xf2a = side-effect sample
      store to latch 0xc048; RTI restores flags across spin exit); main dump guard unique
      ×3 images (r=8 + op11[0xc048]) and its op30 lands EXACTLY on the R11 dump heads
      (blob_12→0x5e2, golden→0x5ef, v0.4→0x1004) — **H16 observable STANDS**; NEW witness
      0xcc48 byte0 = per-frame bit-20 sample (in-session read). BIGGEST: v0.4 preamble 0x72
      = the ONLY mcu-view MINT_VEC_BASE (0xc008) write in any image ⇒ **vector formula
      resolved offline = block-index (base<<4 words)**: golden/blob_12 real base stays 0
      (table 0x0b ✓, R14 counter-evidence dissolved — per-frame 0xcc08 writes are the
      mirror-band SHADOW, host telemetry only); v0.4 arms base←SCRATCH_I at boot (4→0x40,
      table 0x4b ✓ exact fit). H3 += boot-time SCRATCH_I preflight gate (≠4 ⇒ vectors into
      nops = dead on first IRQ). Residues: op15/16 variant widths, op12/13 class, 0xc1cc
      unnamed ACC-adjacent cell (17 op15 sites), v0.4 (B,r)=(10,14) outlier. No new board
      hypothesis (R5 hygiene; H13/H14/H16/H3 notes updated in place); no board state touched.
- [x] **R26 — op10-0x16 lane-op family census (DONE 2026-12-11 entry 30 →
      docs/re-r26-laneops.md)**: deepening (R25 §6 residue bundle). ISA gate re-passed ×3.
      FAMILY MAP: op10=LD, op11=ST spill/replay (lane↔r8+lane idiom), op12/13=rare ST
      variants (≤6 sites, same pc ×3 = ancient), **op14/17/21/22/23 unused ×3** (coherent
      usage map: lane 0x10-16 | read 0x18-1f+bit-test 20 | write 0x24-2f); B bit0 =
      address don't-care. NAMING COUP: hevc_regs.h 0x3300-0x3353 names the WHOLE mirror
      band — "latch bank" = MMIN/MMAX/MBREAK0 debug regs (host 0xcc48-0xcc53), MINDEX0-7,
      MDB/MSFTINT + full C-core mirror ⇒ R20 "MAC block mcu-private" CORRECTED (host
      bytes 0xcd80-0xcdcc named; vendor host never touches). 0xc1cc DOSSIER: word 0x373
      unnamed ×3 headers, op15-ONLY (17/17/12), EVERY site immediately after an op30,
      feeders = op1e/op1f LDs of MPSR+1/MPC_D/MBREAK_TYPE+3 ⇒ conditional core-status
      FLIGHT RECORDER in MAC block; zero fw reads, zero corpus parks; v0.4 gains 3 sites
      in the overflow region. op16@0xc3c8: write-only snapshot sink, 7/8 fed by op19 LD
      [0xcd40 LMEM_DMA_CTRL] = HOST-VIEW byte ⇒ dual-view mcu DM window CONFIRMED at
      instruction level; fw also READS+WRITES C-block (CINT_VEC_BASE ×21 sites) =
      cross-core traffic, C-core identity open. bit15@0x72: masked-address CONFIRMED
      (0x14008 no-man's land + v0.4 0x00-0x3f = 64/64 nops ⇒ un-armed vectors = dead
      shipping fw + arm runs before the cc=2 gate = unconditional) ⇒ H3 preflight #2 on
      proven grounds. (B,r)=(10,14) outlier: computed-value store (ALU-fed r14→MMAX+1),
      convention is idiom not rule — CLOSED. H13 poll set += 0xcdcc + 0xcc88. Residues:
      ST-variant microarch (RTL), 0xc1cc/0xc3c8 consumers, C-core identity, op1a/1c/1d/1e
      read variants, op12@0x71 r21 direction. No new board hypothesis (R5 hygiene); no
      board state touched.
- [x] **R27 — C-core identity dossier (DONE 2026-12-11 entry 31 → docs/re-r27-ccore.md)**:
      deepening (R26 §6 designated residue "C-core identity open"). ISA gate
      re-passed ×3. C block = FULL AMRISC debug-unit twin context (CSP/CPSR/
      CINT_VEC_BASE/CCPU_INTR_GRP/MSK/REQ/CPC_P/D/E/W/CINDEX0-7/CMIN/CMAX/
      CBREAK0-3/CDB/CSFTINT, host 0xcc80-0xccfc, named in vendor amrisc_regs.h
      + hevc_regs.h; same twin exists for vdec_1 ⇒ per-VDEC-block IP feature).
      Vendor host usage = HALT-ONLY: decoder_common.ko 3 sites (amhevc_stop
      @0xaf94, loadmc @0xb36c, vdec_release @0x5600) all write CPSR=0 beside
      MPSR=0; chewitt copies it; NO code path anywhere sets CPSR≠0. Mcu fw
      traffic heavy but symmetric (415/415/428 sites ×3, reads dominate:
      CINDEX5/6 ×23, CPC_*, CCPU_INTR_*, CBREAK/CDB/CSFTINT; writes:
      CINT_VEC_BASE 8W+13B, CMIN/CMAX, CSP, CBREAK_CTRL). VERDICT: **no live
      second core** — the config-looking writes are status exports (CSP ←
      CABAC_LEFT_INFO 0xc478, MSP ← DECODE_SIZE, CINT_VEC_BASE ← MPC_W/CINDEX —
      a running core would crash on per-dispatch SP overwrite; same class as
      proven CPU_TRACE telemetry); fw never writes CPSR ⇒ mcu doesn't boot it
      either. Parser core ≠ C core (16-bit cmd16 microprogram vs AMRISC 28-bit)
      ⇒ CPC_P-as-parser-PC hope NOT supported; pcst stays the parser's only
      window. DUAL-WINDOW CONFIRMED: v0.4 vector fit (R25) proves imm 0x000-0x214
      = mcu-view debug block (host −0xc00), NOT LMEM — R18's "LMEM[0x60]" label
      superseded; all prior M-block/CPU_TRACE readings stand. Residual
      RO-mirror-vs-latch + CINDEX liveness ambiguity ⇒ **H17 queued** (one cheap
      in-session readback settles both). H3 note: v0.4 +3 CBREAK_CTRL writes =
      staging class, no new risk. Residues: op2a ST CPC_W live-in feeder,
      vector-entry C-bit tests semantics (both H17-discriminated).
- [x] **R28 — read-class opcode family 0x18-0x20 census (DONE 2026-12-11 entry 32 →
      docs/re-r28-readops.md)**: deepening (R26 §6 residue "op1a/1c/1d/1e read
      variants"; completes the opcode usage map). ISA gate re-passed ×3. **THE FLIP:
      op18 = ST word, op19 = LD word** (direction test: op18 r live-in 131/194 +
      dead-after 116, ST-consume 8/194 vs op19 ST-consume 177/282; anchors: boot
      INTR_MSK←0xfff9, DEC_STATUS status echoes 0x24/0xf0, VLD SHIFTED_DATA ×120
      pop) — R14 "0x18/19/1f/20 reads" half-wrong, ISA.md inverted. **op1a = LI r,imm16**
      (NOT memory; boot LI r1,0x400→op34 MSP anchor, zeroing ×90, feeds ST ×105+) and
      **op1b = OR r,imm16<<16** (v0.4 LI 0x91+op1b 0x6940 = INT_CONTROL 0x69400091
      exact, R4 value) ⇒ the "MSP×89 read cells" were immediate-value artifacts.
      **op1c/1d + op38/3c = AMRISC IRQ-control instructions** (imm = IRQ id 1/8-0x18,
      NOT addresses; strict op38/op3c ×5 pairing; closes the 0xc010/14/18 census
      trap). WALL-CLASS FINDING: byte-parallel ×3 `LI r9,0xa41f → ST PARSER_MANUAL_CMD
      0xc4ac → LD 0xc4ac → branch` — the mcu MANUALLY INJECTS the wall command word
      (idx 34 saturated = exactly the frozen pcst upper 0xa41f03e0) and polls
      consumption ⇒ H15 sharpened (0xc4ac readback == 0xa41f at park = injection
      pending). CORRECTIONS: R11 "LMEM_DMA ADR/COUNT read-only" WRONG — mcu programs
      them via op18 (ADR/COUNT ×14-16, CTRL ×8-10) ⇒ H5 mechanism renamed (mcu
      copy, not HW auto-arm; observable stands); R23 "zero fw writes 0xc438" = census
      artifact — 20 op18 STs/image BUT all low-byte commands (0x90/0x88 SEI shuttle
      ×3 each), **bit 20 never set ⇒ H16 STANDS** + new fact: mcu itself issues the
      SEI shuttle (vendor-mc runs exercise element-read without host). op1e = LD
      byte-lane (feeds ST ×126), op1f = bit-test byte-lane (branch-next 44/287,
      R20 ✓). Residues: op32 singleton, op1f@MSP boot, op1c-vs-1d polarity, 5 LD-fed
      SHIFT_COMMAND values. No new board hypothesis (R5 hygiene); no board state touched.
- [x] **R29 — SHIFT_COMMAND LD-fed audit (DONE 2026-12-11 entry 33 → docs/re-r29-shiftcmd.md)**:
      deepening (R28 §7 designated residue). All 20 op18 ST sites/image on 0xc438-3b fully
      classified, byte-parallel ×3. **THE DECISIVE CHECK: the fw NEVER reads SHIFT_COMMAND
      as a value** — 133/133/135 read-class sites are ALL op20/op1f bit-tests (flag only),
      ZERO op19/op1e/op10 LDs ×3 ⇒ bit 20 (element_read_data[24]) cannot enter any mcu
      register ⇒ cannot be staged into any latch ⇒ no ST site can carry it ⇒ **H16 "bit 20
      purely parser-hardware-driven" now proven for ALL sites, not just LI-composable**.
      The 5 LD-fed sites = latch-replay tail of the NAL_DECODE_DONE handler (blob_12
      0x0dbe-0x0e2e): sources named via vendor hevc_regs.h mirror band — 0xc054=MBREAK1_REG,
      0xc067=MBREAK_CTRL b3 (both ZERO fw writers, reset-static), 0xc109=IMEM_DMA_COUNT b1,
      0xc048=MMIN_REG (R25's "latch 0xc048" — named); ZERO mpc corpus hits in the cluster
      = cold under our protocol (same class as the dump handler it guards). CORRECTION:
      R25/H16 "0xcc48 = per-frame bit-20 sample" DEAD — the guard's op11@0xf2a stores
      done-service r8 live-in, not a 0xc438 read (impossible per above); 0xcc48 stays in
      H13 set as r8 telemetry only. Whole MMIN/MMAX/MBREAK/MINDEX debug band = mcu scratch
      file (explains R26 latch bank). Also closed: op26/27 direction = ST CONFIRMED
      (live-in 28/51 vs redef 6/50), DECODE_SIZE op18 = ZERO ×3 exhaustive (R28 §7
      census-only residue). Residues: op1e/op10 B-lane encoding (moot for bit 20),
      r13/r12 live-in provenance (byte-lane scale, no risk), op32/op1c-1d/op1f@MSP (carried).
      No new board hypothesis (R5 hygiene); no board state touched.
- [x] **R30 — ISA micro-residue sweep #2 (DONE 2026-12-11 entry 34 → docs/re-r30-residues.md)**:
      deepening (checklist R0-R29 closed; carried residues R28 §7/R18 §7/R22 §6/R26 §6/
      R29 §6). ISA gate re-passed ×3. METHOD FIX: first-pass WAIT predicate was broken
      (opcode bits inside the zero-mask ⇒ 0 matches); corrected op33-zero re-census
      65/64/70 = exact R1' cross-validation. VERDICTS: (1) **op1c=MASK / op1d=UNMASK**
      — 4 discriminators: boot op1d(id=1) one-way global enable BEFORE first WAIT
      (flipped polarity = provably dead fw); bracket direction 1c→1d 23-24 pairs;
      DECISIVE: 30/30+40/41 (golden) IRQ-op sites live INSIDE backward-op31 spin bodies
      = per-iteration IRQ-protected RMW (matches R16 spin-exit); DEC_STATUS writes
      inside brackets. Unpaired 1c ×7-9 = mask-to-RTI (RTI restores mask, R25 contract).
      Boot stub @0x5-0x9: LI 0xfff9 → test[MSP]b0 → **ST MCPU_INTR_MSK(0xcc10 host-view)
      =0xfff9** → RTI ⇒ H14/H13 free witness: 0xcc10==0xfff9 after fw load = boot stub
      ran (reset-default ⇒ poisoned load). v0.4 +op38 id8/op3c {b,f} sites (cold).
      (2) op29@blob_12 0x63 = LD-fed snapshot: dispatch head STs DEC_STATUS→private
      latch 0xc530 before routing; op30@0x64 lands on dump sub-entry 0x699 (first
      direct proof arm 0x64 = dump entry, gated on RTI-restored flag). (3) op32
      singleton: NOT branch (disp +0xE00 → out-of-IMEM target), not WAIT/RTI/NOP;
      identical word ×3 at DMEM staging-commit point after the 0x1231e/0x1211e op25
      pair; class narrowed, semantics RTL-only (parks≠execution — no falsification).
      (4) op1f@MSP boot: MSP identity pinned (amrisc 0x0300 = host 0xcc00/HEVC_MSP —
      dual-window at word 0), probe inside IRQ-init stub, consumer = RTI flag state.
      (5) v0.4 op12@0x71 = ST of NEVER-DEFINED r21 (reset-zero) → preamble CLEARS
      MMIN_REG while arming vector base; op12=ST confirmed. (6) op24/25 bit15: both
      R22 candidates REFUTED — strobe (0/157.. readback-in-6w) and window-select
      (8-11 overlapping cells incl hot 0x13849); bit15-set concentrates on B=2 lane-1
      staging writes = per-store mode qualifier, RTL-only, no board observable.
      (7) **op1e/op10 B-lane encoding: B = (cell&3)<<1 + optional bit3 mode** (~94%
      sites ×3 images, both ops) — R29 residue closed at primary level. No new board
      hypothesis (R5 hygiene; H14 amended in place); no board state touched.
- [x] **R31 — TXHD→GXL field-transfer audit + op20 bit-order pinning (DONE 2026-12-11 entry 35 →
      docs/re-r31-fieldmap.md)**: deepening (R19/R23 carried residues). ISA gate re-passed ×3.
      (1) TXHD "map contradiction" = two ADJACENT registers (0x310e SHIFT_COMMAND vs 0x310f
      ELEMENT_RESULT) — R23 naming stands; 32-bit element result split [27:20] high byte /
      ELEMENT_RESULT[31:8] low 24. (2) **TXHD→GXL transfer CONFIRMED behaviorally**: mcu
      issues element-read commands (ST 0x180/0x380/0x480 = start_element_read ±
      signed_element/bytealign ±strobe) with ELEMENT_RESULT (0xc43c) LD at the ADJACENT pc —
      3 command/result pairs ×3 images byte-parallel; vendor host vh265.c process_nal_sei
      writes (1<<7)|16 / (1<<7)|8 = the mcu's own 0x90/0x88 values ⇒ bit7=strobe,[6:0]=
      shift_bits on GXL too. (3) **BIT-ORDER PINNED: bit = 8*lane + (B&7), B bit3 = INVERT
      modifier** — per-lane B set is exactly {2L,2L+1,2L+8,2L+9}; MSB-first dead (PARSER B=8
      lane0 → bit −1), naive LSB 4-bit dead (lane3 B=14/15 → bits 38/39); M-D scores
      135/135,135/135,138/138 defined TXHD fields (only model at 100%), alternatives die on
      the 2 PARSER_INT_STATUS B=8 sites → bit 0 startcode_found_int INVERTED, coherent with
      the adjacent vector entry masking IRQ 0 (LI 0xfffe→0xcc10) and b.cond→idle-WAIT =
      "if !startcode_found → wait". **Guard = SHIFT_COMMAND bit 20 = element_read_data[24]
      UNCHANGED ⇒ H16 observable stands (0xc438 & 0x100000)**; new mechanism: dump guard
      tests the mcu's OWN element-read result bit (parsed-value condition, not anomaly latch;
      TEST sites flank the element-read cluster at 0xaaa/0xab3/0xabb). Residual: mod-32 wrap
      survives at 133/135 ⇒ H15 += PARSER_INT_STATUS 0xc484 full-word read (bit 0 vs bit 8
      toggling = runtime arbiter) + ELEMENT_RESULT 0xc43c read. No new board hypothesis
      (queue hygiene R5; H15/H16 amended in place); no board state touched.
- [x] **R32 — parser-core window full census (DONE 2026-12-11 entry 36 →
      docs/re-r32-parserwindow.md)**: deepening (checklist R0-R31 closed); converts
      H15 from "read the window" into a per-register expectation table (41 words
      touched ×3 images, TXHD-named, ISA gate re-passed ×3). KEY VERDICTS:
      (1) **CMD_FETCH 0xc450 is a WRITE-ONLY strobe** — LI 0x8000 (TXHD bit15
      start_cmd_fetch/fetch_busy W/R alias) ×2 + LCU_START 0xc490 staged immediately
      before each strobe; ZERO LDs ⇒ R8's "polled at 2 sites (LI 0x1000 mask)"
      CORRECTED (pre-M1 artifact; the LI 0x1000 is unrelated LMEM staging) ⇒ H15
      reads of 0xc450 (busy/ready[14]/status[11:8]/addr[7:0]) + 0xc490 (last
      commanded LCU) = direct fetch-engine + wall-position probes.
      (2) RESULT_0/1 + QUANT_READ + STREAM_LEVEL byte lanes = **mcu→parser COMMAND
      ports** (op2d cmd bytes 0x19/0x5/0x63 inside op1c/1d IRQ brackets, spin
      `LD[0xc049];b-4` exited by cmd_done squash, then LMEM_DMA_ADR fed from DMEM
      0x13c90) — NOT parser outputs; spin sites 0x4c7/0x4e2/0x4f9 never in corpus.
      (3) MEM shuttle cells 0x100↔0x240 CONFIRMED inside the live STREAM_RD-ack
      service (adjacent HOT 0x3f1) ⇒ park expects 0xc4b0/4b4 ∈ {0x100,0x240}.
      (4) PARSER_CORE_CONTROL: mcu writes enable=0 ONLY (error arms, step codes
      1-3 → echo arm 0x26a) — mcu can kill but not start the parser core (H12/P10
      note). (5) **v0.4 preamble REPROGRAMS the parser front-end** (SHIFT_STARTCODE
      =0x100, EMULATECODE=0x300, SHIFT_CONTROL=0xe5, CABAC_CONTROL=1, INT_CONTROL
      |=0x69400091, IF_CONTROL=0x25) ⇒ R21 §4 "observation-only" CORRECTED; H3
      gains boot-completion witness reads 0xc420/24/28/40/88 + self-reinit risk
      note; v0.4 also redirects CABAC_LEFT_INFO export 0xcc80→0xd180 (live delta).
      (6) R22 §6 residue CLOSED: 0x13c90 producer = preamble SCRATCH_3 copy
      (blob_12 0x29/v0.4 0x92, golden none); 0x13cbc zero fw writers ×3 ⇒
      hardware-filled DMEM cell = parser→mcu-DMEM write path proven.
      (7) op24/25 window hits split: STREAM_START_ADDR lane0 all-bit15-set =
      replay class; paired 0xc409/0xc424 = flight recorder — runtime arbiter
      queued into H15 (read 0xc424 at park). STREAM_WR_PTR read by blob_12/v0.4
      done-tail, never golden. No new board hypothesis (R5 hygiene); no board
      state touched.
- [x] **R33 — TXHD HEVC_PARSER field map applied (DONE 2026-12-11 entry 37 →
      docs/re-r33-parserfields.md)**: deepening (checklist R0-R32 closed). The
      parser block 0x3110-0x313f in the TXHD header (word-index parity with GXL
      re-confirmed) names the whole parser-core register set. VERDICTS: (1) **pcst
      substate CLOSED** — CMD_STATUS = [31:16] parser_cmd | [9:5] parser_function |
      [4:0] cmd_status: wall a41f03e0 = idx34, function **31 (field max)**, status 0;
      healthy 84010036 = fn1/st22; 84100013 = fn0/st19; END = fn0/st0; and
      parser_command[5:0]=cmd16[15:10] reproduces R8's "op-0x29" independently.
      (2) **MANUAL_CMD 0xc4ac = CABAC context-bin decode port** (write [24:16]
      ctx_addr+[15:0] cmd; read decodeBin/EP/Trm/Bit 31:28, parser_command 27:22,
      ready 21, cmd_status 20:16, data 15:0) — corrected-direction disasm proves the
      mcu injects **0xa41f (the wall cmd, ctx_addr=0)** at TWO dispatch arms ×3
      images (R15's "0x1483" = old A[21:9] misread, 0xa41f>>3; R28 confirmed), one
      arm branching straight into the wall-hot VLD-refill window ⇒ the mcu's own
      re-serve channel IS MANUAL_CMD. (3) **MEM shuttle cells named**: 0x100 =
      context_mem[0], 0x240 = cmd_mem_WR[64] (read port accepts write-bank alias);
      live STREAM_RD-ack service pokes the DEC_STATUS value INTO context_mem[0] as
      a handshake token + drains cmd_mem[64] (reads discarded = side-effect drains).
      (4) **SKIP_CFG named**: slice_type I→15/P,B→20/RET→27, pred_mode INTRA→16/
      INTER→25/RET→27, SaoMerge→11/SaoOffData→9 — program = HEVC slice-header
      parser with conditional resume; INTER target = opA-sm2 (opA family at grammar
      join points ✓ R15). (5) INT_CONTROL 0x69400091 decoded = stream_buffer_empty
      wm3 + stream_fifo_empty wm2 + amrisc en (b24/b22) + dec_done(b7) +
      startcode_found(b4) — the parser IRQs the mcu directly; PARSER_INT_STATUS bit6
      = stream_empty_int_amrisc (R8 vendor-watchdog empty_flag NAMED). (6) Direction
      census ×3: CMD_FETCH LD=0 ✓ (R32 write-only re-confirmed), CORE_CTRL ST-only ✓
      (kill-not-start), LCU_INFO LD×2+DMEM snapshot ⇒ fields end_of_picture/uiLin/
      uiCol ⇒ **H15 += LCU_INFO = wall POSITION witness**; QUANT_READ lanes ST-only
      zero-LD but TXHD marks it RO w/ marker bits [7/15/23]=1 ⇒ GXL-transfer
      arbiter queued into H15. H15 amended in place; H12/P10 note: P10's CMD_WRITE
      program re-send is COMPLEMENTARY to the mcu's MANUAL_CMD re-serve. Residues:
      cmd_status code semantics, ctx0-token purpose, cmd_mem cell 64 identity.
      No new board hypothesis (R5 hygiene); no board state touched.
- [x] **R34 — MANUAL_CMD consumer audit + cmd_status/parser_function vocabulary (DONE
  2026-12-11 entry 38 → docs/re-r34-cmdstatus.md)**: deepening (R33 §8 residue). ISA gate
  re-passed ×3 (harness bug caught in-entry: gate tested bits 27:24 not 31:28 AND annotate
  compared op==30 decimal vs 0x30 — first pass mislabeled every op30 CONDITIONAL branch as
  unconditional; corrected before analysis). CORRECTIONS to R33 §2: the injection arms
  end in **op30 BRcc gated by TSTW CABAC_LEFT_INFO 0xc478 bit0** (byte-parallel ×3), and
  the MANUAL_CMD readback VALUE is DISCARDED at both targets (arm2 LDs SAO_INT_STATUS
  into r9, arm1 LI 0x240) ⇒ side-effecting drain, not a tested value ⇒ H15 "0xc4ac ==
  0xa41f = injection pending" reworded. arm1 taken target 0x409 = R33 §3 shuttle
  RECLASSIFIED: cmd_mem_WR[64]→context_mem[0] one-word COPY (LD/ST MEM_RW_DATA pair),
  + SLICE_INFO LD→ST self-poke; not-taken arm1 = CABAC_CONTROL RMW → CMD_FETCH strobe
  block (0x2df-0x2e7: LCU_START staged, LI 0x8000 strobe — R32 re-confirmed in place) →
  VLD window 0x6f5. WALL STORY SHARPENED: last mcu act before park = inject manual CABAC
  bin-decode 0xa41f + drain + stage SAO_INT_STATUS→DMEM 0xff01 + WAIT ⇒ freeze = a
  manual context-bin decode the parser accepted but never finished (601-sample class).
  VOCABULARY VERDICT: cmd_status/parser_function have ZERO consumers anywhere (mcu,
  vendor host named+numeric, chewitt) ⇒ pure RTL debug window; correlation table
  published (wall fn31/st0, idx26 fn0/st19 @STREAM_RD-ack, idx1 fn1/st22 healthy,
  END fn0/st0); fn=31==decodeBin bit-position coincidence flagged (idx26 breaks
  arg==fn ⇒ suggestive only). H15 amended in place: read-map decode + ARBITER-1
  0xc4ac[20:16]==pcst[4:0] + ARBITER-2 decodeBin[31]/ready[21] + READ 0xc478 gate value.
  Corpus: 688 samples, no new pcst values (richer vocabulary needs h13poll v8 field logs —
  board loop). Residues: fn enumeration, op30 polarity at arm2, SLICE_INFO poke
  side-effect, r30 provenance @0x2df. No new board hypothesis (R5 hygiene); no board
  state touched.
- [x] **R35 — AMRISC IRQ id ↔ vector-slot ↔ source map (DONE 2026-12-11 entry 39 →
  docs/re-r35-irqmap.md)**: deepening (checklist R0-R34 closed; R14 §5(a) residual).
  ISA gate re-passed ×3. **Vector model CONFIRMED: slot = table+id, zero words =
  NOP fall-through** (slot 0x18 LD PARSER_INT_STATUS → slot 0x19 b→V4 only works
  sequentially); ids 1-0x14 vector to NOP+retest/V2 — wake value IS the RTI resume
  (R16 spin-exit). Census CORRECTION: R30 missed **id 0xc** (9-10 UNMASK, 0 MASK,
  1 WAITIRQ — always-live parse-service line). NAMING via bracket resources +
  WAITIRQ/ACKIRQ chains: **9 = host command doorbell** (unmasked before idle-head
  WAITs, 17 MASK brackets over DEC_STATUS-adjacent latches), **d = parser/shift
  command-completion** (brackets protect DEC_STATUS/LCU_START/SHIFT_COMMAND
  staging; ACKIRQ d in parse-service preamble), **8 = engine done-status**
  (SAO/MPRED INT_STATUS brackets), 12 = SHIFT/VLD (touches MBOX0), a = LMEM dump
  staging, b = PARSER_INT_CONTROL pair. **WALL-PARK VERDICT: all 3 images enter the
  park WAIT with UNMASK irq 0xd 4-8 words earlier** (golden 0x6f8→WAIT 0x6fc/0x701,
  blob_12 0x6ea→WAIT 0x6ee/0x6f3, v0.4 0x6ca→WAIT 0x6ce/0x6d3); corpus 1180/1252
  in-window, mpc=0x6f2 ×941 all intr=504/st=04/pcst=a41f03e0 ⇒ the wall = sleep at
  WAIT@0x6f3 awaiting IRQ d = completion of the R34-injected manual bin decode.
  MASK-width note: 0xfff9 covers ids 0-15; parser vector ids 16-19 gated by
  PARSER_INT_CONTROL enables instead — **cmd_done_amrisc b5=0 there ⇒ T7's stuck
  0xc484=0x2 (cmd_done) cannot be the awaited event** (symptom, not cause).
  H15 amended with 3-way park arbiter (lost-pulse vs parser-frozen vs wake-broken,
  reads 0xcc10/0xcc14/0xc484/0xd810 — all already in poll sets); H14 amended
  (0xcc10 bit decode); **H3 park prediction CORRECTED: v0.4 VLD wall window =
  0x6ca-0x6d3, not 0x43f-0x441** (0x431 = V2 telemetry service); v0.4 gained
  ACKIRQ {b,f}+WAITIRQ 8 @0x509-0x511 = new event vocabulary witness on H3 rolls.
  Residues: d's exact HW emitter (arbiter decides), op1c/d↔0xcc10 identity
  assumption, WAIT/ACK cross-pair order. No new board hypothesis (R5 hygiene; H15/
  H14/H3 amended in place); no board state touched.
- [ ] **R5 — ongoing**: keep HYPOTHESIS QUEUE fed; every entry = one testable sentence +
      expected observable + which board should test it (crash-lottery board-D-wifi vs safe board-A).

## HYPOTHESIS QUEUE
- H17 (from R27, read-only tracer, cheap — extends the armed h13-session v2 poller):
  the mcu stages status values into the C debug context (host 0xcc80-0xccfc) every
  dispatch cycle (CSP ← CABAC_LEFT_INFO 0xc478, MSP ← DECODE_SIZE, CINT_VEC_BASE ←
  MPC_W/CINDEX6, CCPU_INTR_GRP ← CINDEX5) — testable sentence: if those debug-band
  registers are writable latches (not RO mirrors), an in-session poller on .178
  reading 0xcc80/0xcc84/0xcc88/0xcc8c/0xcc90/0xcc94/0xcc98/0xcc9c/0xccb8/0xccbc at
  ≤5 ms during a p9-class park captures CSP tracking the live CABAC_LEFT_INFO and
  CINT_VEC_BASE nonzero (= staged MPC_W/CINDEX value), proving the export-latch
  model and adding a free per-LCU CABAC-context witness to the tracer set; if all
  read 0/reset-static, the writes are ignored RO mirrors ⇒ C band is vestigial on
  GXL, drop it from all future expectations (and R27 §5 verdict stands either way —
  no live second core is the default). Observable: per-address value histogram +
  change-count in the h13 RESULT line. Safety: same block as the proven-safe 0xcc18
  mpc read; strictly in-session per the H13 idle-read hang rule. Board: board-D-wifi.
- H12 (from R8, TOP PRIORITY after the P4-fixed rebuild): the wall is parser-core-side
  (mcu provably parked at a WAIT, pcst frozen mid last-command despite lvl=2.16MB), and
  P10 (codec_hevc_p10_recover — vendor hevc_recover port with SW_RESET3 pulse + parser
  program re-send) is the only rung that resets that block, but its A/B was never clean
  (P4 storm poisoned every p9/p10/p11/p12 ladder) — testable sentence: on the P4-fixed ko
  (hevc_p4_starve=0 default) with hevc_p10_recover=1, a p9-class wall roll fires
  `hevc-p10: recovery done` and the post-recovery pcst readback CHANGES from 0xa41f03e0
  (parser unfrozen) with the run advancing past the pic-31/43 wall (outputs > 43) or
  degrading to a clean error-marked skip, on board-D-wifi. Observable: hevc-p10 lines + pcst
  before/after + RESULT outputs/vdone on 3-run medians. Board: board-D-wifi (crash-lottery —
  SW_RESET3 pulse + MPSR reboot is the riskiest rung; /tmp ko deploy per doctrine).
  NOTE: P10 fires only after P11/P12 rungs in the hook order — keep those defaults,
  one variable per roll means also pinning hevc_p11/p12 to their fixed-build defaults.
- H11 (REWRITTEN by R7 — original premise REFUTED: our port DOES write SCRATCH_F
  at codec_hevc_setup_workspace :923 + restore_scratch :573). New form: the
  v19-era vendor-mode strobe wait+ack (codec_hevc.c:3814) reads back our own
  LMEM_DUMP_ADR as a fake "strobe" on event 1, then ACKS BY WRITING 0 — and the
  mcu reads SCRATCH_F x4 in the done/ff region, seeing 0 for the rest of the
  session (fw scan: mcu NEVER writes SCRATCH_F, 0 write sites both blobs;
  vendor get_rpm_param is debug-flag-only vh265.c:7805). Every later event burns
  the full 50000-iter dead spin (logs: f=0 left=0, ~150 ms intervals). Testable
  sentence: on board-D-wifi a ko variant DELETING the :3814 strobe block + the :2028
  RPM_CMD_REG FIFO drain keeps park-time SCRATCH_F readback nonzero
  (= wkaddr+LMEM_OFFSET), removes the per-event dead spin, and changes the wall
  class (outputs>43 or different park signature vs 43/150 baseline). Observable:
  absence of hevc-strb/hevc-rpmF lines + park SCRATCH_F value + RESULT line.
  CAVEAT: settle/ladder timings were tuned with the spin present — judge on
  3-run medians, expect settle re-tune if rolls regress. Board: board-D-wifi (live /tmp
  ko deploy per doctrine). Cheap ko-only deletion; pair with H7/H10 ladder.
- H5 (from R2-F4, FRAMING CORRECTED by R7 §4): the LMEM_DMA triple is read-only
  for BOTH host and mcu (vendor host never programs it either — not a
  host-vs-vendor delta); the mcu's done-region reads interleave SCRATCH_F with
  ADR/COUNT reads, consistent with HW auto-arming from SCRATCH_F. Testable
  sentence: reading HEVC_LMEM_DMA_CTRL/ADR/COUNT (0xcd40/44/48) + SCRATCH_F at
  the park on board-D-wifi: ADR==wkaddr+LMEM_OFFSET confirms the auto-copy; ADR==0 +
  SCRATCH_F==0 confirms the H11 ack-corruption path is live. Board: board-D-wifi.
  NOTE: reads only — never WRITE these regs (skill hang warning).
  R28 MECHANISM RENAMED (entry 32, docs/re-r28-readops.md §3): "HW auto-arm" was a
  census artifact — the mcu PROGRAMS ADR/COUNT/CTRL itself via op18 STs (×14-16
  each, dump preamble + done-region); observable unchanged (ADR readback still
  confirms the SCRATCH_F→ADR copy, just mcu-copied not HW-copied).
- H10 (from R4, ko-only vendor-mode fix, pair-test with H7; SITES CORRECTED by R6):
  making WAIT_FLAG bit1 sticky in vendor mode — drop the `&= ~BIT(1)` clears in
  codec_hevc_parse_next_kick (codec_hevc.c:2541) and the ff-ladder 4-kick rung
  (:3345, recheck<20 branch only; keep clears on ACTION_DONE/skip/recover rungs,
  vendor-faithful) — matches the vendor steady state wf=0x3 that the mcu samples at
  its two TRUE SCRATCH_E reads (fw 0x7c6/0xf2d: LOAD[0x338] → snapshot into local
  cell 0x702/0xf02 during decode-service; mainline golden same skeleton at
  0x7e8/0xf64 ⇒ discipline matters per-fw, keep the change vendor-mode-gated) —
  testable sentence: on board-D-wifi a p9-class vendor-mc roll with sticky bit1 changes the
  stall class: park-time HEVC_ASSIST_SCRATCH_E readback == 0x3 (vs 0x1 today) and
  either outputs>43 or a clean stall with vdone==real-decode-count; hollow intr=504
  nibble-4 dones drop (interaction with H7: test H7-first, then H7+H10 — one variable
  per roll). Observable: dmesg wf readback at park (add one print at the existing
  :2408 trace) + RESULT line outputs/vdone. Board: board-D-wifi (live /tmp ko deploy per
  doctrine).
  ENTRY-13 NOTE (R1', docs/re-r1p-hotloop.md): if the loaded fw is v0.4 (H3), its WAIT_FLAG
  sampling surface is 4 sites — 0x7df/0xfd3 decode-service (= blob_12 0x7c6/0xf2d) PLUS 2
  early debug/trace reads 0xb0/0xb5 (with SCRATCH_G/H) — the sticky-bit1 premise was derived
  from the 2-site blob_12 model; re-verify site coverage before rolling on a v0.4 base.
- H7 (from R3-G-A, TOP PRIORITY — cheap ko-only host fix): the vendor-done poll arbiter
  (codec_hevc.c:2586, `(inq & 0xff0) == 0x500`) consumes the persistent INTR_REQ=0x504
  parse-ack level as a decode completion whenever decode_pending is set, which is exactly
  the hollow vdone=195/dpb=0 storm class (storm logs: intr=504 ×292; healthy: intr=500,
  1:1 with outputs) — testable sentence: ko variant requiring `(inq & 0x0f) != 4` at the
  vendor-done gate, and on nibble==4 + st==5 instead ringing MBOX0 doorbell + re-writing
  DEC_STATUS=5+MAIN_REQ (bounded 5 retries), turns p9-class storm rolls into either
  outputs>0 or a clean diagnosable stall (vdone <= real decode count) on board-D-wifi.
  Observable: RESULT verdict line + `vendor done intr=` nibble distribution in dmesg
  (expect zero nibble-4 dones). Board: board-D-wifi (live /tmp ko deploy per doctrine).
  BOARD VERDICT (ROADMAP entry 70, cited): DEAD for the storm class — 618 re-kicks, no
  rescue; the storm itself was the P4 STARVE regression (fixed, hevc_p4_starve=0 default).
- H8 (from R3-G-C): the mcu emits DEC_STATUS echo 0xe (NAL_DECODE_DONE; staged via
  LI+DMEM at fw seg 0xc92, proven) which our ISR/PARKED-ACK paths coerce into the parse
  path (codec_hevc.c:3647 maps all st<=0x27 except 4/5/8 to parse-done) — testable
  sentence: a trace-only ko variant logging the raw stq/dec_status nibble histogram at
  ISR entry + parked gate during a p9-class run on board-D-wifi shows 0xa/0xe values present at
  the wall; if confirmed, route 0xa/0xe to codec_hevc_vendor_done bookkeeping instead.
  Observable: histogram lines; no behavior change in step 1 (pure observation). Board: board-D-wifi.
  BOARD VERDICT (ROADMAP entry 71, cited): DEAD — st histogram shows only 04/05/08 buckets at
  any gate, no 0xa/0xe present; routing fix moot for this class.
- H9 (from R3-G-B, REPLACES H4 premise; ADDRESSES PINNED by R9): with MPRED_INT_EN proven
  unprogrammed by BOTH vendor host and mcu (R3 §4), the mcu's MPRED/SAO INT_STATUS polls
  read raw status — and R9 proved the mcu's LAST act before the wall WAIT is staging
  SAO_INT_STATUS (fw 0x6fe LOAD 0x1810). Testable sentence: a read-only tracer on .178
  samples MPRED_INT_STATUS (0xc810), SAO_INT_STATUS (0xd810) and IPP_TOP_STATUS (0xd004)
  every 5 ms during a run; expected observable: SAO done-bit SET while the mcu parks
  (poll satisfiable ⇒ gate is elsewhere, i.e. H7/H8 class) vs never-set ⇒ engine stage
  never completed ⇒ parser-starvation upstream (H12 class). Board: board-D-wifi (reads only).
- H4 (from R2-F3/R3-gate2, PRIORITY for the vdone=195/outputs=0 wall): the mcu's decode-done
  poll segment (0x16e: MPRED_INT_STATUS) can never be satisfied because mainline meson-vdec
  never programs HEVC_MPRED_INT_EN (0xc80c) — testable sentence: on board-D-wifi at the wall, tracer
  module reads MPRED_INT_STATUS + MPRED_INT_EN (0xc810/0xc80c) every 5 ms during a run;
  expected observable: INT_EN==0 while INT_STATUS shows done-bits set-and-stuck (or never set
  while mpc parks in the 0x16e poll window). Board: board-D-wifi (read-only tracer, safe).
  SUPERSEDED by H9 (R3 §4: INT_EN==0 is vendor-normal, premise refuted; keep the read,
  drop the "gap" expectation).
- H6 (from R2-F6, cheap add-on to any board-D-wifi tracer run): PARSER_VERSION/MPRED_VERSION writes
  by the mcu are live alias-kicks, not dead stores — observable: 0xc400/0xc800 readback
  differs from reset default after a decode run.
- H1 (from R0, TOP PRIORITY — UNBLOCKED entry 7: no DTB glue needed, ko binds live DT as-is):
  chewitt's stateless request-endpoint model
  (DECODE_SIZE per-request endpoint, park DEC_STATUS=0x0a, resume 0xff without MCPU IRQ) does NOT
  hit our parser-core freeze — testable sentence: meson-amvdec.ko decoding hevc_1080p30.h265 via
  `h265parse ! v4l2slh265dec` on board-D-wifi yields dst_buf_done > 100 (vs our stateful wall at 43).
  Observable: driver trace lines + Buffer-done ts count; pixel depth-check per doctrine. Board: board-D-wifi.
- H2 (from R0 fw find): vendor mc v0.4 (fw/gxl_hevc_v0.4_2025.bin, 2025-08) behaves differently
  from blob_12 on our hevc_vendor_mc=1 path — testable sentence: swapping only the fw file on the
  current ko changes the event/output profile on board-D-wifi (outputs != 0-43 band, or different stall
  class). Observable: hevc-ev count + park signature vs blob_12 baseline. Board: board-D-wifi. GATE
  RESOLVED by R1 but REPLACED by H3: v0.4 first-16K IS a loadable AMRISC image (top4==0, HEVC
  fingerprint) BUT code overflows 16KiB by 0x35c B — a plain file swap truncates mid-body
  (poisoning risk); do NOT blind-swap, use H3 instead.
- H3 (from R1, PRIORITY over H2): v0.4 becomes loadable and changes the parse-handoff stall
  class when the IMEM DMA count is raised from 0x1000 to 0x1100 words (image = 0x10d6 words;
  hw counter maxes at 8192 words / 32KiB physical IMEM) — testable sentence: ko variant that
  reads image size and sets IMEM_DMA_COUNT=fw_words (capped 8192) + v0.4 fw on board-D-wifi yields a
  different park signature or outputs>43 vs the blob_12 baseline. Observable: dmesg IMEM
  readback count == fw word count, hevc-ev count, mpc/pcst park values at the wall. Board: .178
  (crash-lottery; risky fw + reg change). ~~Prereq: R1' hot-loop diff (below) to predict which
  wait sites moved — cheap, do first~~ PREREQ RESOLVED (entry 13 → docs/re-r1p-hotloop.md):
  image = 0x10d7 WORDS (last-nonzero 0x10d6; 0x1100 covers it) — size IMEM_DMA_COUNT from the
  IMAGE extent, NOT the file word count (file = 9216 words > 8192 cap, tail is zero padding).
  PREDICTIONS for the roll: v0.4 WAITs at 0x10ac/0x10d6 (overflow region) are NEW park points
  blob_12 cannot reach — parking at mpc≈0x10ac/0x10d6 = new stall class = overflow code
  executed; CMD_FETCH parse-echo sites relocated +63/+80 words (parse-side mpc drift expected);
  in-window WAIT sites re-laid-out (early +64 cluster, +4 new) — do NOT map blob_12 mpc 1:1.
  R10 ADDENDUM (entry 14): branch model resolved → the 0x1000-0x10d6 overflow region can now be
  exactly disassembled offline BEFORE the roll (predict which handlers it feeds, sharpen the
  park-signature expectations); next offline entry candidate.
  R11 ADDENDUM (entry 15, docs/re-r11-overflow.md) — PREDICTIONS CORRECTED: (a) do NOT roll
  v0.4 at count=0x1000 — the dispatch-loop tail (0x1000-0x1002: LOAD DEC_STATUS + b→0x2a6
  dispatch head) lies in the overflow, truncated load = provably broken; go straight to
  0x1100. (b) mpc=0x10ac/0x10d6 park is NOT a relocated-normal-park: the blob_12 equivalents
  (0x687/terminal) have ZERO hits in 1252 logged samples — the overflow code is a done-path
  context/LMEM DUMP HANDLER that our host protocol never triggers; parking there on v0.4 =
  the dump path NEWLY FIRED = genuine behavior delta (chase the 0xfd1 entry condition).
  (c) events=0 + mpc garbage >0x1000 = count-too-small artifact — verify IMEM_DMA_COUNT
  readback before blaming the fw. (d) overflow region adds no LMEM_DMA write risk (reads only).
  R14 ADDENDUM (entry 18, docs/re-r14-vectors.md): v0.4's whole boot preamble+vector
  table is shifted +0x40 (boot @0x40, table @0x4b, 0x00-0x3f = nops) — park/trace
  expectations from blob_12 must add the block shift; v0.4 gained a UNIQUE
  MPSR/MPC_*/CPC_*/CINT_VEC_BASE parser-core inspection cluster (0xb50-0x10b4) that
  blob_12/golden lack — first-suspect delta surface alongside the cc=2 branch @0x73
  if a v0.4 roll misbehaves; and RUN H14 FIRST — if the vector-base re-arm does not
  fire on the blob_12 baseline, v0.4's relocated table may never be armed by the host
  protocol = PREFLIGHT GATE before spending a roll.
  R18 ADDENDUM (entry 22, docs/re-r18-dumpgate.md): park at 0x10ac/0x10d6 = dump path
  executed under EITHER op30 polarity (park is inside the handler) — signal stands;
  but the dump guard is LMEM[0x87] b4 = mcu-internal staging (no host command reaches
  it), so if it fires, chase v0.4's NEW preamble staging (op28 r=21 @0x10a1, LI 0x1620
  @0x10a3), not our DEC_STATUS discipline.
  R19 CORRECTION (entry 23, docs/re-r19-ctrlblock.md): the inspection cluster is NOT a
  v0.4 delta (shared ×3 images, relocated) — first-suspect surface is instead v0.4's
  MAC/ACC usage (ACC0REG1 ×7, branch gates 0x2cc/0x321/0x884, exports SCRATCH_1+
  CPU_TRACE; op1e↔MAC hypothesis) and its parser-init preamble block (0x6f-0x7f:
  SHIFT_STARTCODE/PARSER_INT_CONTROL reads + cc=2 branch @0x73). Guard cell [0x87]
  re-reads as 0xc438 SHIFT_COMMAND under the dual-window model (see H16;
  R23: register RIGHT, bit WRONG — guard tests word bit 20, not bit 4).
  R20 CORRECTION (entry 24, docs/re-r20-residues.md §3): op1e↔MAC REFUTED (blob_12
  runs 418 op1e sites with zero ACC reads; adjacency only 3/9) — the delta is 8 NEW
  ACC/MAC READS (ACC0REG1 ×7 + MAC_CTRL1 ×1), 3 feeding branch gates (@0x2c8/0x31d/
  0x878) with no blob_12 counterpart; ACC1REG1/2 lane WRITES are shared ×3 (R19
  census missed them: byte-lane imm). Host witness on a v0.4 roll = SCRATCH_1
  (0xc304) carrying ACC-derived values; the MAC block itself is mcu-private.
  R21 ADDENDUM (entry 25, docs/re-r21-v04delta.md) — RISK DOWNGRADED + PARK PREDICTIONS:
  the ACC reads are telemetry/latch reads in cold regions (the 0x878 "service" is the
  SHARED park block golden 0x882/blob_12 0x85f, 0/2249 corpus hits; the only
  functional gate @0x321 is statically unreachable; SCRATCH_1 witness claim
  CORRECTED — true ACC witness = CPU_TRACE slot 1 0xce01/0xce04). Wall-hot vector
  +0x15 service maps blob_12 0x3e1→v0.4 0x431 (+0x50), its two mid-block gates now
  redirect INTO the ACC service = the one live-path delta. PREDICT on the roll:
  same-wall-relocated park = mpc 0x43f-0x441-class; ACC path fired (real delta) =
  park 0x87a/0x87c; dump = 0x10ac/0x10d6 (R11/R18 unchanged). Preamble cc=2 block =
  inspection-only (zero host-visible writes) — not a risk. H13 poll set += 0xce04.
  R24 ADDENDUM (entry 28, docs/re-r24-decodesize.md §5): v0.4's class-5 cold handler
  writes PARSER_VERSION/MPRED_VERSION alias kicks where blob_12 echoes DECODE_SIZE
  into DEC_STATUS ⇒ H6 observables (0xc400/0xc800 readback ≠ reset default) are
  POSITIVE predictions on a v0.4 roll; v0.4 also gained a 2nd class-4 staging read
  @0x722 (park-window witness near the ACC service block). No park-prediction change.
  R25 ADDENDUM (entry 29, docs/re-r25-op11.md §4) — PREFLIGHT GATE #2: v0.4's boot
  preamble arms the REAL MINT_VEC_BASE from SCRATCH_I at 0x72 (block-index formula,
  4→0x40 = v0.4's boot/table block). If SCRATCH_I != 4 when the preamble runs (host
  must have NAL_SEARCH_CTL=4 written BEFORE mcu release), v0.4 vectors into its nop
  field 0x00-0x3f = dead on first IRQ — check host 0xc348/SCRATCH_I ordering in the
  roll recipe, not just the IMEM count. Guard dump-head 0x1004 re-confirmed.
  R26 ADDENDUM (entry 30, docs/re-r26-laneops.md §5): preflight #2 STRENGTHENED — the
  0x6f-0x72 arm runs BEFORE the cc=2 gate @0x73 (unconditional at boot) and the
  masked-address reading is now proven (unmasked 0x14008 = no-man's land; un-armed
  base = vectors into v0.4's 64/64-nop field = dead fw). Overflow region also carries
  3 op15@0xc1cc debug-sample sites (0x10b2/0x10c5/0x10d5) — park/trace expectations
  there unchanged, but 0xcdcc movement = overflow code executing = extra H3 witness.
  R32 ADDENDUM (entry 36, docs/re-r32-parserwindow.md §5) — RISK RE-UPGRADE +
  BOOT WITNESS: v0.4's preamble REPROGRAMS the parser front-end with word
  writes golden/blob_12 never issue (SHIFT_STARTCODE=0x100, SHIFT_EMULATECODE
  =0x300, SHIFT_CONTROL=0xe5, CABAC_CONTROL=1, PARSER_INT_CONTROL |= 0x69400091,
  PARSER_IF_CONTROL=0x25) — R21 §4 "observation-only" was wrong. After a v0.4
  load, host reads of 0xc420/0xc424/0xc428/0xc440/0xc488 showing those constants
  = preamble executed (boot-completion witness, same class as R30's 0xcc10=0xfff9);
  INT_CONTROL/IF_CONTROL values are idempotent with our host prot_init, but
  STARTCODE/EMULATECODE/SHIFT_CONTROL/CABAC_CONTROL are NEW writes on our path.
  Also: v0.4 redirects the live CABAC_LEFT_INFO export 0xcc80→0xd180 (engine) —
  H17 CSP expectation is blob_12-only; on a v0.4 roll CSP may stay stale.
  R35 CORRECTION (entry 39, docs/re-r35-irqmap.md §4) — PARK PREDICTION MOVED:
  v0.4's VLD-refill wall WAIT window = **0x6ca-0x6d3** (UNMASK d @0x6ca,
  WAIT@0x6ce/0x6d3), NOT the R21 §4 "0x43f-0x441-class" — that region is the V2
  DECODE_SIZE→CPU_TRACE telemetry service (vector fall-through target), not a VLD
  park. Same-wall-relocated expectation is now mpc 0x6d2/0x6d3-class. New v0.4-only
  witnesses: parse preamble services IRQ ids b/f (WAITIRQ 8 @0x509, ACKIRQ f
  @0x50c, ACKIRQ b @0x511) — 0xcc14/0xcc10 bit 11/15 traffic = v0.4 vocabulary.
- H13 (from R11, read-only tracer, cheap): the mcu writes step codes into DEC_STATUS bits 15:8
  (SCRATCH_0 byte 0xc301; 35 write sites blob_12 / 38 v0.4, incl. idle/dispatch/service regions)
  but they are TRANSIENT — host full-word DEC_STATUS command writes wipe them and we only read
  at event/park times (every logged st= is ≤0xff). Testable sentence: a read-only kthread
  polling HEVC_ASSIST_SCRATCH_0 every ≤5 ms during a healthy p4off run on board-D-wifi (or board-A safe)
  captures nonzero bits 15:8 step-code values between host commands = free fine-grained mcu
  progress telemetry; expected observable: histogram of (st>>8)!=0 samples with timestamps
  correlated to the event stream.  If bits 15:8 stay 0 even at 5 ms polling, the write sites
  are all on never-taken paths (strengthens R11 §4) — also a useful negative. Board: .178
  preferred (crash-lottery already armed), board-A acceptable (pure reads).
  **HAZARD CORRECTION (work entry 80): "board-A acceptable (pure reads)" IS FALSE for
  idle-state reads — an h13poll readl while meson_vdec had no active session HARD-HUNG
  the wall panel silently (no pstore, self-recovered after ~70 min). Assist regs are
  read-safe ONLY inside a live decode session (block powered). v2 poller +
  scripts/h13-session.sh enforce the power window; run ONLY on board-D-wifi.**
  R12 STRENGTHENING (entry 16): step-code stores sit INSIDE the dispatch arms (blob_12
  0x68/0x73/0x78/0x7e/0xbf/0xcd/0xde/0xe6/0xea + dump-handler cluster) ⇒ the poll captures
  WHICH DISPATCH ARM was taken = router-level telemetry, not just service progress.
  R13 DECODE TABLE (entry 17, docs/re-r13-stepcodes.md): expected byte-1 values on a healthy
  p4off run = cmd-echo (byte-1 == current host cmd: 04/05/ff) + occasional 0x08
  SLICE_SEGMENT_DONE (done-path stamp @0x7eb) + 0x20 DECODE_BUFEMPTY (starve @0x6af) +
  0x00 DEC_IDLE (@0x926); dump-cluster values = dump path fired = new behavior. UPGRADE the
  tracer: poll SCRATCH_0/1/2/4/5/8/G (0xc300/304/308/310/314/320/340) + SCRATCH_I 0xc348
  (host-written NAL_SEARCH_CTL = mcu vector-base source — log it, do NOT write it).
  NEGATIVE CRITERION: bits 15:8 all-zero at 5 ms during service ⇒ dispatch head 0x68 not
  entered ⇒ R13 §4 vector-entry theory wrong.
  R19 ADDENDUM (entry 23): ADD CPU_TRACE 0xce00 (host view) to the poll set — the mcu
  writes it 12-15×/image incl. inside the per-picture done-service (vendor host never
  reads it: free channel). On a v0.4 roll expect SCRATCH_1 to carry ACC-derived values.
  R20 ADDENDUM (entry 24, docs/re-r20-residues.md §4): the CPU_TRACE block is
  0xc200-0xc21c mcu-view = 0xce00-0xce1c host-view, 37/40/43 WR sites, ZERO fw reads
  (no read race) — ADD 0xce14 + 0xce16: per-picture MCPU_INTR_MSK breadcrumb written by
  the done-service right before the MINT_VEC_BASE re-arm ⇒ doubles as H14 re-arm witness.
  R21 ADDENDUM (entry 25): on a v0.4 roll ADD 0xce04 (CPU_TRACE slot 1 word) — the
  done-path exports ACC0REG1 byte-9 there (0xc201 B3 store @0x950); it is the true
  ACC host witness (SCRATCH_1 is not — R21 §2).
  R16 CORRECTION (entry 20, docs/re-r16-cfg.md §4): the flip side — heads 0x68/0x7eb/0x926 are
  statically DEAD under the validated spin-exit model AND have zero mpc hits, so all-zero
  byte-1 is now the MODEL DEFAULT, not a falsification; a nonzero cmd-echo capture becomes the
  POSITIVE test that the cascade is vector-entered. Expect only dump-window 0x20 if it fires.
  R24 NOTE (entry 28): on a vendor-mc run, CPU_TRACE 0xce00 slot 0 = the DECODE_SIZE
  watermark echoed per STREAM_RD-ack (class-2 site, inside the wall spin) — a
  nonzero climbing 0xce00 is a free witness our feed hook is live. NEVER pair golden
  fw with the watermark discipline: golden's same site stores it into IMEM_DMA_CTRL
  (bit15 = DMA start) = fw self-corruption (docs/re-r24-decodesize.md §4).
  R25 ADDENDUM (entry 29, docs/re-r25-op11.md §3): += 0xcc48 (mcu latch 0xc048 mirror)
  — ~~the main dump guard stores the bit-20 sample there once per frame; secondary
  free witness for H16~~ CORRECTED by R29: 0xcc48 = MMIN_REG scratch, guard site stores
  done-service r8 (NOT bit-20 — fw never LDs 0xc438); keep polling as r8 telemetry.
  0xcc08 transitions = shadow re-arm telemetry (see H14 R25).
  R26 ADDENDUM (entry 30, docs/re-r26-laneops.md §3/§4): += **0xcdcc** — the mcu stores
  conditional core-status samples (MPSR+1/MPC_D/MBREAK_TYPE+3, all post-op30, op15-only
  sink 0xc1cc) there; nonzero/moving 0xcdcc in-session = the service-band debug path is
  LIVE (never yet witnessed). += **0xcc88** (CINT_VEC_BASE) — fw writes the C-core vector
  base ×9 sites (op11) + reads CMIN/CINT bytes; cross-core traffic our host never touches
  today. Latch-bank note: 0xcc48-0xcc53 = MMIN/MMAX/MBREAK0 debug regs (named, §2).
- H14 (from R14, read-only tracer, gates H3): the vector base is re-armed from
  SCRATCH_I once per decoded picture (blob_12 0xf49, inside the decode-done
  handler), and the vendor mc OVERWRITES SCRATCH_I itself at 0x9ed/0xa01 — but the
  hardware vector formula (word address vs ×0x10 block index) and the stored value
  are unresolvable offline (v0.4's table at 0x4b = 4×0x10 = host auto value is
  suggestive; golden working with SCRATCH_I=4 at block 0 is counter-evidence).
  Testable sentence: extend the h13-session v2 poller set with MINT_VEC_BASE
  (0xcc08) + MCPU_INTR_MSK (0xcc10) + MCPU_INTR_REQ (0xcc14) during a healthy
  p4off vendor-mc run on board-D-wifi: expected observable — SCRATCH_I transitions from
  host 0x4 to an mcu-computed value AND MINT_VEC_BASE changes from its reset value
  after the first frame-done ⇒ formula settled (0/4/0x40) BEFORE any v0.4 roll;
  if both stay constant, the re-arm never fires and v0.4's +0x40 table placement
  depends on host pre-writing the vector base = H3 PREFLIGHT FAIL, do not roll.
  Board: board-D-wifi (reads only, strictly in-session per the H13 idle-read hang rule).
  R16 STRENGTHENING (entry 20): the re-arm site 0xf49 is now provably on a
  spin-model-reachable path, and the cascade 0x67-f6 (zero static reach, zero mpc)
  can ONLY be alive via hardware vectoring — H14's MINT_VEC_BASE readback is now the
  direct discriminator between "vector-driven cascade" and "cascade superseded by
  the 0x738 service path".
  R17 SHARPENING (entry 21, docs/re-r17-callreturn.md): expected base values now
  CONCRETE — the base must arm one of the guard heads {0x0b-table, 0x67 cascade,
  0x111 CMD_FETCH-service} (formula unknown: word vs block). The 0x1db-0x1df wall
  parks have ZERO other static entry ⇒ if MINT_VEC_BASE never leaves the 0x0b
  family, the vector-head model is falsified and the residue reopens.
  R19 WITNESS (entry 23, docs/re-r19-ctrlblock.md §4): the re-arm @0xf49 sits in the
  done-service that also writes CPU_TRACE 0xce00 — CPU_TRACE transitions are the
  upstream witness that the re-arm region executed; poll both together.
  R25 REINTERPRETATION (entry 29, docs/re-r25-op11.md §4): the re-arm sites (golden
  0xf84/blob_12 0xf49/v0.4 0xfef) write 0xcc08 = mirror-band SHADOW latch, NOT the
  real MINT_VEC_BASE — host 0xcc08 per-frame transitions = done-service telemetry
  (witness role unchanged). The real base is block-index (base<<4 words) and is armed
  ONLY by v0.4's boot preamble 0x72 from SCRATCH_I (golden/blob_12 real base stays at
  reset 0 → table 0x0b ✓; v0.4 4→0x40 → table 0x4b ✓ exact fit) — the word-vs-block
  formula no longer needs board discrimination; H3 gains the SCRATCH_I-at-boot gate.
  R30 AMENDMENT (entry 34, docs/re-r30-residues.md §1): the boot stub writes
  MCPU_INTR_MSK (host 0xcc10) = **0xfff9** via host view right after the global
  IRQ enable ⇒ expected value concrete: 0xcc10 == 0xfff9 after fw load = boot
  preamble executed (reset-default there = poisoned/truncated load — cross-check
  with H3 IMEM readback); op1c/op1d = mask/unmask polarity now proven, so any
  0xcc10 transitions during a run = live per-spin IRQ brackets, not noise.
  R35 AMENDMENT (entry 39, docs/re-r35-irqmap.md §2/§3): 0xcc10 bits decode =
  census ids {1,8,9,a,b,c,d,11,12} (id 0xc added — R30 miss); id 9 = host command
  doorbell, d = parser command completion, 8 = engine done-status, 12 = SHIFT/VLD;
  transitions on those bits during a run = bracket traffic (mask during DEC_STATUS
  RMW, unmask before WAIT) — bit 13 + bit 9 values AT THE PARK are the H15 arbiter
  inputs (see H15 R35 AMENDMENT).
- H15 (from R15, read-only tracer, informs H12): the parser core exposes a whole
  window the mcu shuttles through (SLICE_INFO 0xc444, LCU_INFO 0xc458, HEADER_INFO
  0xc45c, RESULT_0-3 0xc460-46c, QUANT_READ 0xc498, MANUAL_CMD 0xc4ac,
  MEM_RW_DATA 0xc4b8) that our tracer has NEVER sampled — the wall command (idx 34
  opA-sm1, live arg 0x1F = 5-bit max) waits on one of these internal resources.
  Testable sentence: extend the h13-session v2 in-session poller with READS ONLY of
  that parser window during a p9-class park on board-D-wifi: expected observable — the
  frozen-vs-live pattern names what idx 34 awaits (RESULT/QUANT static ⇒ CABAC-data
  stall; SHIFTED_DATA/LEVEL live ⇒ bit-supply stall), AND CMD_FETCH readback ==
  0x1000 would prove the mcu write-strobe model (R15 §2 direction question).
  R28 SHARPENING (entry 32, docs/re-r28-readops.md §4): the mcu MANUALLY INJECTS the
  wall cmd via `LI r9,0xa41f → ST PARSER_MANUAL_CMD 0xc4ac → LD 0xc4ac → branch`
  (byte-parallel ×3 images) ⇒ at a p9-class park expect **0xc4ac readback == 0xa41f**
  (injection pending = parser frozen on the manual cmd) vs 0x0000/consumed (freeze
  downstream); this is now the primary H15 discriminator.
  R31 ADDENDUM (entry 35, docs/re-r31-fieldmap.md): += **ELEMENT_RESULT 0xc43c**
  (read-only) — the mcu reads it right after each start_element_read command
  (3 pairs ×3 images) so it is live parser-hardware output; and += **full-word
  PARSER_INT_STATUS 0xc484** — runtime arbiter for the B-bit3=invert vs mod-32
  wrap residual: if bit 0 (startcode_found) toggles with parser feed state ⇒
  invert model confirmed; if bit 8 moves ⇒ GXL drifted from TXHD and the
  word-address model reopens (guard would then be bit 8, not 20).
  R32 AMENDMENT (entry 36, docs/re-r32-parserwindow.md) — per-register semantics
  now concrete: += **CMD_FETCH 0xc450 full word** (mcu only STROBES it —
  readback at park = fetch-engine state: bit15 fetch_busy, bit14 cmd_ready,
  [11:8] cmd_fetch_status, [7:0] addr; nonzero busy at the wall = parser fetch
  stalled mid-command) += **PARSER_LCU_START 0xc490** (last commanded LCU idx
  [23:0] — wall position witness, written immediately before every fetch strobe)
  += **STREAM_WR_PTR 0xc410** (parser-side feed watermark; compare vs esparser
  WP: frozen-low ⇒ bits never reached parser core) += **MEM_RD_ADDR/MEM_WR_ADDR
  0xc4b0/0xc4b4 + MEM_RW_DATA 0xc4b8** (shuttle phase: expect ∈ {0x100,0x240} +
  last shuttled word) += **PARSER_CORE_CONTROL 0xc44c** (if bit0 reads 0 at the
  wall, the mcu's own error arm disabled the core — step codes 1-3 precede it).
  RECLASSIFY: RESULT_0/1 0xc460-464 + QUANT_READ 0xc498 are mcu→parser COMMAND
  inputs (last commanded byte), not outputs — still read them (progress witness).
  ARBITER for R30 §6/op24 staging question: read SHIFT_STARTCODE 0xc424 at park
  — value ≈ SHIFT_BYTE_COUNT-like ⇒ op24 staging hits the register window;
  startcode-like ⇒ DMEM-only cells.
  DO NOT write MEM_RD_ADDR/MEM_WR_ADDR/MANUAL_CMD from the host (mcu-owned pointers).
  R33 AMENDMENT (entry 37, docs/re-r33-parserfields.md): decode pcst lo-16 as
  parser_function[9:5]+cmd_status[4:0] — wall expectation **fn=31 status=0** (idx 34);
  MANUAL_CMD 0xc4ac readback must be decoded per the READ map (parser_command[27:22]
  == 0x29 + cabac_context_ready[21] + cmd_status[20:16], NOT a naive ==0xa41f compare —
  0xa41f is the WRITE value the mcu re-injects at two dispatch arms); += **LCU_INFO
  0xc458** read = wall POSITION (end_of_picture[31], uiLin[23:12], uiCol[11:0]) —
  compare vs LCU_START 0xc490 last-commanded; += **QUANT_READ 0xc498 marker-bit
  arbiter** (bits 7/15/23 == 1 ⇒ TXHD RO-output map transfers to GXL and the mcu's
  lane writes are no-ops; == 0 ⇒ R32 command-port wins, field map drifts on GXL.
  R34 AMENDMENT (entry 38, docs/re-r34-cmdstatus.md §2/§5): the mcu's MANUAL_CMD readback
  is a SIDE-EFFECT DRAIN (value discarded at both arms — R33 §2 "injection pending"
  framing reworded); decode the park readback per the READ map, expect
  parser_command[27:22]==0x29 at the wall. **ARBITER-1**: cmd_status[20:16] == pcst[4:0]
  (both expected 0 at wall) ⇒ same status register exposed on both ports; mismatch ⇒
  pcst decode stays empirical-only. **ARBITER-2**: decodeBin bit[31] SET +
  cabac_context_ready bit[21] CLEAR at park ⇒ CABAC-context starvation CONFIRMED
  (supports fn=31=decodeBin, R34 §4); ready SET + still parked ⇒ completion lost
  upstream (H9 class). **+= READ CABAC_LEFT_INFO 0xc478 full word** — bit0 provably
  gates the mcu's inject/shuttle branch (op30 after the drain, byte-parallel ×3);
  its park value = the exact gate input the mcu saw.
  R35 AMENDMENT (entry 39, docs/re-r35-irqmap.md §4/§5) — **3-way park arbiter, all
  reads already in poll sets**: the wall park (WAIT@0x6f3 blob_12) is entered with
  UNMASK irq 0xd 5 words earlier ⇒ awaited event = IRQ d (parser command completion
  of the R34 manual bin decode). At park sample 0xcc10+0xcc14+0xc484+0xd810:
  (1) completion bit SET in 0xc484/0xd810 + 0xcc14 bit 13 CLEAR = **lost IRQ pulse**
  (PULSE mode, b1=0; fired while masked) = new fixable class; (2) all status bits
  CLEAR = parser never finished ⇒ **H12/P10 CONFIRMED**; (3) 0xcc14 bit 13 SET while
  parked = wake path broken downstream (model reopens). Side: 0xcc10 bit 13 fixes
  MSK polarity empirically; **0xcc10 bit 9 (host doorbell) CLEAR at park =
  mechanistic proof re-kicks cannot wake the mcu** (H12 why); NOTE cmd_done_amrisc
  (PARSER_INT_CONTROL b5) = 0 in prot_init value ⇒ T7's stuck 0xc484=0x2 is a
  symptom, not the awaited event.
  Board: board-D-wifi only, strictly in-session per the H13 idle-read hang rule.
- H16 (from R19 §5, REWRITTEN by R23 — original "bit 4" observable was a
  field-convention artifact, RETRACTED: the guard tests HEVC_SHIFT_COMMAND word
  bit 20 = element_read_data[24] per the TXHD secure_apb field map; zero fw
  writes ×3 images, vendor host writes only low-byte commands (0x90/0x88 SEI
  shuttle), so bit 20 is purely parser-hardware-driven and NOW HOST-READABLE):
  testable sentence: extend the h13-session v2 in-session poller with READS ONLY
  of HEVC_SHIFT_COMMAND (0xc438) full word + SHIFT_BYTE_COUNT (0xc434) during a
  p9-class park on board-D-wifi: expected observable — 0xc438 bit 20 (0x100000) SET at
  the wall = the parser element-read result armed the dump guard (R18 anomaly
  latch = element-read data, concretized); bit 20 CLEAR = dump arming lives
  elsewhere (op11 A=9 predicate residue). Additionally log whether bits 7/4 ever
  read back nonzero (SEI strobe residue — our port never issues the shuttle).
  DO NOT write 0xc438 from the host (shift-engine strobe; vendor-only).
  Board: board-D-wifi only, strictly in-session per the H13 idle-read hang rule.
  ~~R20 CONFIRMATION (entry 24): bit-4 observable is the right one~~ CANCELLED by
  R23 (lane bits are address; B=4 at byte 0xc43a = word bit 20).
  R25 CONFIRMATION (entry 29, docs/re-r25-op11.md §3): the guard predicate is the op20
  bit-20 test flag DIRECTLY (op11@0xf2a is a side-effect sample store to latch 0xc048,
  not a CMP — the "field==9" alternative is dead), and the main guard's op30 lands
  exactly on the R11 dump heads in all 3 images (0x5e2/0x5ef/0x1004). Observable
  unchanged; ~~+= secondary witness: host 0xcc48 byte 0 = last per-frame bit-20 sample~~
  CORRECTED by R29: 0xcc48 = MMIN_REG holds done-service r8, NOT a bit-20 sample (fw
  never LDs 0xc438 — zero value-read sites ×3 images).
  R29 FULL PROOF (entry 33, docs/re-r29-shiftcmd.md §3): the fw NEVER reads SHIFT_COMMAND
  as a value (133/133/135 read-class sites all bit-tests, zero LDs ×3) ⇒ bit 20 cannot
  enter any mcu register or latch ⇒ ALL 20 ST sites/image provably bit-20-clean (incl.
  the 5 LD-fed latch replays, sources = MBREAK1/MBREAK_CTRL/IMEM_DMA_COUNT/MMIN scratch
  cells, cluster cold per corpus) ⇒ H16 premise holds with no open provenance.
  R28 RE-CONFIRMATION + NEW FACT (entry 32, docs/re-r28-readops.md §5): R23's "zero fw
  writes to 0xc438" was a census artifact — the mcu STs SHIFT_COMMAND ×20/image via
  op18, but ALL LI-composable values are low-byte commands (0x90/0x88 SEI shuttle ×3
  each, 0x84/0x4/0x10/0x180/0x380/0x480), bit 20 never set ⇒ observable STANDS. New:
  the mcu itself issues the SEI shuttle (not only the vendor host) ⇒ on vendor-mc runs
  the element-read path is firmware-driven — raises the odds of a POSITIVE bit-20
  capture at the wall clip's head SEI; log 0xc438 full word regardless.
  R31 CONFIRMATION + MECHANISM (entry 35, docs/re-r31-fieldmap.md): bit-order model
  PINNED byte-lane LSB-first (bit = 8*lane + B&7, B bit3 = invert) at 135/135
  defined-field coverage ×3 images — guard = **word bit 20 = element_read_data[24]
  STANDS (0xc438 & 0x100000)**; and the guard tests the mcu's OWN element-read
  result (fw issues start_element_read 0x180/0x380/0x480 + LDs ELEMENT_RESULT at
  adjacent pcs, ×3 images) ⇒ bit 20 = parsed-value condition live in-session,
  dump fires on it. Full-word log of 0xc438 REQUIRED (not just bit 20) — also
  discriminates the minority word-address reading (bit 8 = start_element_read).
- H0 (from R0, PRIORITY): integrate chewitt's GXL HEVC path INTO our port (his gxl_hevc.bin fw + his AMRISC handshake) — target: our existing 150-event harness shows outputs>0 on board-D-wifi. No LibreELEC flashing (user ruled out). (board loop consumes top untested items)
  UPDATE entry 2: his gxl_hevc.bin == mainline golden (no fw delta); H0 now means R0b (adopt his
  driver as 2nd module), H1 is its test.

## Worklog
- 2026-12-11 12:52 (entry 39) — R35 DEEPENING executed (checklist R0-R34 closed →
  bounded deepening per loop rule; R14 §5(a) residual: IRQ id ↔ source naming) →
  docs/re-r35-irqmap.md + scripts/mc_r35_irqmap.py. ISA gate re-passed ×3.
  VERDICTS: (1) vector table = slot-per-id with NOP fall-through CONFIRMED at
  instruction level (slot 18 LD pis → slot 19 b→V4 sequential); ids 1-0x14 slots
  are zero ⇒ wake value IS the RTI resume (R16 spin-exit model). (2) Census
  CORRECTION: R30 missed id 0xc (0 MASK / 9-10 UNMASK / 1 WAITIRQ — always-live
  parse-service line). (3) Bracket-resource naming: id 9 = host command doorbell
  (UNMASK before idle-head WAITs, 17 MASK brackets over DEC_STATUS-adjacent
  latches), id d = parser/shift command-completion (brackets protect DEC_STATUS/
  LCU_START/SHIFT_COMMAND staging; ACKIRQ d in parse preamble), id 8 = engine
  done-status (SAO/MPRED brackets), id 12 = SHIFT/VLD (touches MBOX0). (4) WALL
  VERDICT: all 3 images enter the park WAIT with UNMASK irq 0xd 4-8 words earlier
  (golden 0x6f8→0x6fc/0x701, blob_12 0x6ea→0x6ee/0x6f3, v0.4 0x6ca→0x6ce/0x6d3);
  corpus 1180/1252 in-window, mpc=0x6f2 ×941 all intr=504/st=04/pcst=a41f03e0 ⇒
  wall = sleep at WAIT@0x6f3 awaiting IRQ d = completion of the R34-injected
  manual bin decode. MASK-width note: ids 16-19 gated via PARSER_INT_CONTROL
  enables (cmd_done_amrisc b5=0) ⇒ T7's stuck 0xc484=0x2 = symptom not cause.
  (5) H15 amended: 3-way park arbiter on 0xcc10/0xcc14/0xc484/0xd810 (lost-pulse
  vs parser-frozen vs wake-broken) + bit-9-at-park = re-kick-dead proof; H14
  amended (0xcc10 bit decode); H3 CORRECTED (v0.4 VLD wall window 0x6ca-0x6d3,
  not 0x43f-0x441) + v0.4 ACKIRQ {b,f} new-vocabulary witness. Residues: d's HW
  emitter (arbiter decides), op1c/d↔0xcc10 identity assumption, WAIT/ACK
  cross-pair order. No new board hypothesis (R5 hygiene); no board state touched.
- 2026-12-11 12:25 (entry 38) — R34 DEEPENING executed (checklist R0-R33 closed →
  bounded deepening per loop rule; R33 §8 residue: cmd_status/parser_function
  vocabulary) → docs/re-r34-cmdstatus.md + scripts/mc_r34_cmdstatus.py. ISA gate
  re-passed ×3 (bits 31:28==0 on raw words) after fixing two in-entry harness bugs
  (gate masked wrong nibble; annotate compared op==30 decimal ⇒ all op30 conditionals
  first printed as unconditional — corrected BEFORE analysis). VERDICTS: (1) R33 §2
  CORRECTED — injection arms end in op30 BRcc gated by TSTW CABAC_LEFT_INFO 0xc478
  bit0 (byte-parallel ×3: golden 0x2a4-, blob_12 0x297-, v0.4 0x2dc-); MANUAL_CMD
  readback VALUE discarded at both targets ⇒ side-effect drain ⇒ H15 "0xc4ac==0xa41f
  pending" reworded. (2) arm1 taken target = MEM shuttle RECLASSIFIED as
  cmd_mem_WR[64]→context_mem[0] one-word COPY + SLICE_INFO LD→ST self-poke; not-taken
  arm1 = CABAC_CONTROL RMW → CMD_FETCH strobe block (LCU_START staged + LI 0x8000 at
  blob_12 0x2e3-5, R32 re-confirmed) → VLD window 0x6f5. (3) WALL STORY SHARPENED:
  last mcu act before park = inject manual CABAC bin-decode 0xa41f + drain + stage
  SAO_INT_STATUS→DMEM 0xff01 + WAIT ⇒ the a41f03e0 class = manual context-bin decode
  accepted-but-never-finished (601/688 corpus samples; rd/lvl frozen per stall).
  (4) VOCABULARY: cmd_status/parser_function have ZERO consumers anywhere (mcu census,
  vendor host named+numeric search, chewitt) ⇒ pure RTL debug window; correlation
  table published (wall fn31/st0; idx26 fn0/st19 @STREAM_RD-ack+0x716; idx1 fn1/st22
  healthy intr=100; END fn0/st0 @0x1dc); fn=31==decodeBin bit-position coincidence
  flagged suggestive-only (idx26 breaks arg==fn). H15 amended in place: read-map
  decode + ARBITER-1 (0xc4ac[20:16]==pcst[4:0]) + ARBITER-2 (decodeBin[31]/ready[21])
  + READ 0xc478 gate value. Corpus join found NO new pcst values (4 distinct, same as
  R33) — richer vocabulary awaits h13poll v8 field logs on the board side. Residues:
  fn enumeration, arm2 op30 polarity, SLICE_INFO poke side-effect, r30 provenance
  @0x2df. No new board hypothesis (R5 hygiene); no board state touched.
- 2026-12-11 11:55 (entry 37) — R33 DEEPENING executed (checklist R0-R32 closed →
  bounded deepening per loop rule; target = the unmined TXHD HEVC_PARSER block
  0x3110-0x313f, the parser IP's own field map) → docs/re-r33-parserfields.md +
  scripts/mc_r33_parserfields.py + mc_r33b_ctx.py + mc_r33c_manual.py. ISA gate
  re-passed ×3 (top4==0, corrected imm16 model) before census. VERDICTS: (1) pcst
  substate CLOSED — CMD_STATUS = parser_cmd[31:16] | parser_function[9:5] |
  cmd_status[4:0]; wall a41f03e0 = idx34 fn=31(max) st=0, healthy 84010036 = fn1
  st22, 84100013 = fn0 st19; parser_command[5:0]=cmd16[15:10] reproduces R8's
  op-0x29 independently. (2) MANUAL_CMD = CABAC context-bin decode port; corrected
  disasm shows `LI r9,0xa41f; ST 0xc4ac; LD 0xc4ac; BR1->{shuttle|VLD-refill}`
  byte-parallel ×3 — mcu re-serves the WALL CMD via the manual port (R15's 0x1483
  = old A[21:9] misread of 0xa41f>>3; R28 confirmed; ctx_addr always 0). (3) MEM
  shuttle cells named: 0x100=context_mem[0], 0x240=cmd_mem_WR[64] (read port
  accepts write-bank alias); STREAM_RD-ack service tokens DEC_STATUS into
  context_mem[0] + drains cmd_mem[64] (discarded LDs = side-effect drains).
  (4) SKIP_CFG named (slice_type I/P/B/RET→15/20/20/27, pred_mode INTRA/INTER/RET
  →16/25/27, SaoMerge/SaoOffData→11/9) — program = HEVC slice-header parser with
  conditional resume; INTER target = opA-sm2. (5) INT_CONTROL 0x69400091 decoded =
  stream-empty watermarks wm3/wm2 + amrisc enables b24/b22 + dec_done b7 +
  startcode_found b4 ⇒ parser IRQs the mcu directly (wake contract behind the
  STREAM_RD-ack service); PARSER_INT_STATUS bit6 = stream_empty_int_amrisc =
  R8's vendor-watchdog empty_flag, NAMED. (6) Direction census ×3: CMD_FETCH LD=0 ✓
  R32, CORE_CTRL ST-only ✓, LCU_INFO LD×2+DMEM snapshot ⇒ H15 += uiLin/uiCol wall
  POSITION; QUANT_READ lanes ST-only zero-LD vs TXHD RO marker-bits claim ⇒ H15
  marker-bit arbiter. H15 amended in place; H12/P10 note (CMD_WRITE re-send
  complementary to MANUAL_CMD re-serve). Residues: cmd_status semantics, ctx0
  token purpose, cmd_mem cell 64 identity. No new board hypothesis (R5 hygiene);
  no board state touched.
- 2026-12-11 11:25 (entry 36) — R32 DEEPENING executed (checklist R0-R31 closed →
  bounded deepening per loop rule; target = the parser-core window H15 samples but
  nobody had fully mapped) → docs/re-r32-parserwindow.md +
  scripts/mc_r32_parserwindow.py + scripts/mc_r32b_fetch.py. ISA gate re-passed
  (file(1)=data, top4==0 ×3, md5s match pins) before census; census restricted to
  true MMIO ops (first pass counted branch/ALU/LI imms as addresses — false
  positives like "CMD_STATUS other30" removed; CMD_STATUS 0xc454 confirmed ZERO
  mcu accesses). 41 words touched ×3 images, TXHD-named. VERDICTS: (1) CMD_FETCH
  0xc450 = WRITE-ONLY strobe (LI 0x8000 start_cmd_fetch ×2 + LCU_START 0xc490
  staged immediately before; zero LDs) ⇒ R8 "polled at 2 sites / LI 0x1000 mask"
  CORRECTED (pre-M1 artifact; LI 0x1000 consumer traced = unrelated LMEM staging
  op2b) ⇒ H15 += 0xc450 full word (busy/ready/status/addr = direct fetch-engine
  probe) + 0xc490 (last commanded LCU = wall position). (2) RESULT_0/1 +
  QUANT_READ + STREAM_LEVEL byte lanes = mcu→parser COMMAND ports (op2d bytes
  0x19/0x5/0x63 in op1c/1d IRQ brackets + cmd_done-squash spin LD[0xc049];
  spin sites 0x4c7/0x4e2/0x4f9 never in corpus) — RECLASSIFIED for H15 (inputs,
  not outputs). (3) MEM shuttle 0x100↔0x240 confirmed inside the live
  STREAM_RD-ack service (adjacent HOT 0x3f1); H15 += 0xc4b0/4b4/4b8 phase
  expectation. (4) PARSER_CORE_CONTROL: mcu writes enable=0 ONLY (error arms,
  step codes 1-3 → echo arm 0x26a) — mcu can kill but not start the parser core
  (H12/P10 note); H15 += 0xc44c. (5) v0.4 preamble REPROGRAMS the parser
  front-end (SHIFT_STARTCODE=0x100/EMULATECODE=0x300/SHIFT_CONTROL=0xe5/
  CABAC_CONTROL=1/INT_CONTROL|=0x69400091/IF_CONTROL=0x25) ⇒ R21 §4
  "observation-only" CORRECTED; H3 += boot-completion witness reads
  0xc420/24/28/40/88 + self-reinit risk re-upgrade; v0.4 redirects live
  CABAC_LEFT_INFO export 0xcc80→0xd180 (H17 CSP expectation blob_12-only).
  (6) R22 §6 residue CLOSED: 0x13c90 producer = preamble SCRATCH_3 copy (blob_12
  0x29/v0.4 0x92, golden none); 0x13cbc zero fw writers ×3 ⇒ hardware-filled
  DMEM cell = parser→mcu-DMEM write path proven. (7) op24/25 window split:
  STREAM_START_ADDR lane0 all-bit15-set = replay class, paired 0xc409/0xc424 =
  flight recorder ⇒ runtime arbiter queued into H15 (read 0xc424 at park).
  STREAM_WR_PTR read by blob_12/v0.4 done-tail, never golden. H15 + H3 amended
  in place; no new board hypothesis (R5 hygiene); no board state touched.
- 2026-12-11 10:41 (entry 35) — R31 DEEPENING executed (checklist R0-R30 closed →
  bounded deepening per loop rule; R19/R23 carried residues: TXHD→GXL field
  transfer + op20 bit-order assumption) → docs/re-r31-fieldmap.md +
  scripts/mc_r31_fieldmap.py + scripts/mc_r31b_ctx.py. ISA gate re-passed
  (file(1)=data, top4==0 ×3, md5s match pins) before census. VERDICTS: (1) The
  apparent TXHD map contradiction (R23 header comment vs line-1077) = two
  ADJACENT registers — 0x310e SHIFT_COMMAND keeps R23's [27:20]=element_read_data
  [31:24] map, the 31:8/7:2/1:0 map belongs to 0x310f ELEMENT_RESULT; the 32-bit
  element result is split across the pair. (2) TRANSFER CONFIRMED behaviorally:
  mcu issues element-read commands ST 0x180/0x380/0x480 (start_element_read ±
  signed_element/bytealign, all with bit7 strobe) with ELEMENT_RESULT LD at the
  ADJACENT pc — 3 command/result pairs per image, byte-parallel ×3 (golden
  0x278/79,0x27f/80,0xae2/3; blob_12 0x26b/c,0x272/3,0xaac/ad; v0.4
  0x2ab/ac,0x2b2/b3,0xb17/8); ELEMENT_RESULT read ×3/image, NEVER written;
  vendor host vh265.c process_nal_sei writes (1<<7)|16 / (1<<7)|8 = the mcu's
  own 0x90/0x88 values ⇒ bit7=strobe, [6:0]=shift_bits on GXL (h265ko.dis
  @0x116ec same shuttle compiled). (3) BIT-ORDER PINNED: per-lane B set is
  exactly {2L,2L+1,2L+8,2L+9} ⇒ MSB-first dead (PARSER B=8 lane0 → bit −1),
  naive 4-bit LSB dead (lane3 B=14/15 → bits 38/39); M-D (bit = 8*lane + B&7,
  bit3 = invert modifier) is the ONLY model at 100% defined-TXHD-field coverage
  (135/135, 135/135, 138/138); alternatives die exactly on the 2 PARSER_INT_STATUS
  B=8 sites → bit 0 startcode_found_int INVERTED, coherent with the adjacent
  vector entry masking IRQ 0 (LI 0xfffe → ST 0xcc10 → RTI) and b.cond→0x3fe idle
  WAIT = "if !startcode_found → wait"; 0/226 (byte,bit) pairs tested both
  polarities (each check has one direction). GUARD = SHIFT_COMMAND bit 20
  UNCHANGED ⇒ H16 observable stands; new mechanism: dump guard tests the mcu's
  own element-read result bit (TEST sites flank the read cluster 0xaaa/0xab3/
  0xabb) = parsed-value condition, not anomaly latch. Residual (honest): mod-32
  wrap survives at 133/135 ⇒ runtime arbiter queued into H15 (full-word 0xc484 +
  0xc43c reads at park); INTR_MSK bit-30 test vs max IRQ id 0x18 noted benign.
  H15 += ELEMENT_RESULT 0xc43c + full-word PARSER_INT_STATUS; H16 += R31
  confirmation + full-word requirement. No new board hypothesis (R5 hygiene);
  no board state touched.
- 2026-12-11 10:35 (entry 34) — R30 DEEPENING executed (checklist R0-R29 closed →
  bounded deepening per loop rule; carried ISA micro-residues bundle: R28 §7 +
  R18 §7 + R22 §6 + R26 §6 + R29 §6) → docs/re-r30-residues.md +
  scripts/mc_r30_residues.py + scripts/mc_r30b_followups.py. ISA gate re-passed
  (file(1)=data, top4==0 ×3, md5s match pins) before census. METHOD FIX caught
  in-entry: first-pass WAIT predicate masked opcode bits 23/22 into the zero-check
  ⇒ 0 matches; corrected op33-zero census 65/64/70 = exact R1' cross-validation.
  VERDICTS: (1) op1c=MASK/op1d=UNMASK proven by 4 discriminators — boot op1d(id=1)
  one-way global enable BEFORE first WAIT (flip = dead fw), bracket direction,
  DECISIVE spin-body membership 30/30+40/41 golden (per-iteration IRQ-protected
  RMW, matches R16 spin-exit), DEC_STATUS writes inside brackets; unpaired 1c =
  mask-to-RTI. Boot stub corollary: mcu writes MCPU_INTR_MSK 0xcc10=0xfff9 via
  host view ⇒ H14 amended with concrete expected value (reset-default = poisoned
  load; transitions = live IRQ brackets). (2) op29@0x63 = LD-fed DEC_STATUS
  snapshot → private latch 0xc530; op30@0x64 lands on dump sub-entry 0x699 =
  first direct proof arm 0x64 is a dump entry. (3) op32 singleton: branch reading
  DEAD (disp +0xE00 out-of-IMEM), class narrowed to DMEM staging-commit candidate,
  RTL-only; corpus 0 parks noted as non-falsifying (parks≠execution). (4) op1f@MSP
  boot: MSP identity pinned at word 0 (0xc000=host 0xcc00=HEVC_MSP, dual-window
  re-confirmed), probe inside IRQ-init stub. (5) v0.4 op12@0x71 = ST of never-
  defined r21 ⇒ preamble clears MMIN_REG while arming vector base; op12=ST.
  (6) op24/25 bit15: strobe REFUTED (0 readbacks/6w, 6 splits), window-select
  REFUTED (8-11 overlapping cells incl 0x13849); bit15-set = B=2 lane-1 staging
  concentration ⇒ per-store mode qualifier, RTL-only, no board observable.
  (7) op1e/op10 B-lane encoding RESOLVED: B = (cell&3)<<1 + optional bit3 mode
  (~94% sites ×3 images) — R29 residue closed. No new board hypothesis (R5
  hygiene; H14 amended in place); no board state touched.
- 2026-12-11 09:47 (entry 33) — R29 DEEPENING executed (checklist R0-R28 closed →
  bounded deepening per loop rule; R28 §7 designated residue: LD-fed SHIFT_COMMAND
  stores bit-20 audit) → docs/re-r29-shiftcmd.md + scripts/mc_r29_shiftcmd.py +
  mc_r29b_shiftctx.py. ISA gate re-passed (file(1)=data, top4==0 ×3, md5s match pins)
  before census. VERDICTS: (1) THE DECISIVE CHECK — fw NEVER reads SHIFT_COMMAND as a
  value: 133/133/135 read-class sites on 0xc438-3b are ALL op20/op1f bit-tests, ZERO
  op19/op1e/op10 LDs ×3 ⇒ bit 20 cannot enter any register/latch ⇒ ALL 20 ST sites/
  image provably bit-20-clean ⇒ H16 premise fully proven (was LI-only before). (2) The
  5 LD-fed sites = latch-replay tail of the NAL_DECODE_DONE handler (blob_12
  0x0dbe-0x0e2e, byte-parallel ×3, shape LD[latch]→op26 stage[SCRATCH_H]→ST[0xc438]);
  sources named via hevc_regs.h mirror: 0xc054=MBREAK1_REG, 0xc067=MBREAK_CTRL b3
  (zero fw writers, reset-static), 0xc109=IMEM_DMA_COUNT b1, 0xc048=MMIN_REG (R25's
  "latch 0xc048"); ZERO mpc hits in cluster+guard windows (1271-sample corpus) = cold
  under our protocol. (3) CORRECTION: R25/H16 "0xcc48 = per-frame bit-20 sample" DEAD
  — op11@0xf2a stores done-service r8 live-in; 0xcc48 stays in H13 set as r8 telemetry
  only (both queue entries amended in place). Debug band MMIN/MMAX/MBREAK/MINDEX =
  mcu scratch file (explains R26 latch bank). (4) op26/27 direction = ST CONFIRMED
  (r live-in 28/51 vs redef-after 6/50 — R22 claim now tested). (5) DECODE_SIZE op18
  ZERO ×3 exhaustive (R28 §7 census-only residue CLOSED). Residues: op1e/op10 B-lane
  encoding (moot for bit 20), r13/r12 live-in provenance (byte-lane scale), op32
  singleton, op1c-vs-op1d polarity, op1f@MSP boot (carried). No new board hypothesis
  (queue hygiene R5); no board state touched.
- 2026-12-11 09:16 (entry 32) — R28 DEEPENING executed (checklist R0-R27 closed →
  bounded deepening per loop rule; R26 §6 designated residue: read-class opcode
  family 0x18-0x20) → docs/re-r28-readops.md + scripts/mc_r28_readops.py +
  mc_r28b_readops.py + mc_r28c_disc.py. ISA gate re-passed (file(1)=data, top4==0 ×3)
  before census. VERDICTS: (1) THE FLIP — op18 = ST word / op19 = LD word (direction
  test + boot INTR_MSK write + DEC_STATUS 0x24/0xf0 status echoes + SHIFTED_DATA pop
  anchor); R14 "0x18/19/1f/20 reads" half-wrong, ISA.md inverted; full opcode usage
  map now coherent (§1 table). (2) op1a = LI r,imm16 (boot MSP anchor, zeroing ×90)
  and op1b = OR r,imm16<<16 (INT_CONTROL 0x69400091 reconstruction anchor) — the
  "MSP×89 cells" were immediate artifacts. (3) op1c/1d + op38/3c = AMRISC IRQ-control
  instructions (imm = IRQ id 1/8-0x18, not addresses; op38/op3c strict ×5 pairing) —
  closes the 0xc010/14/18 census trap. (4) WALL-CLASS FINDING: byte-parallel ×3
  LI 0xa41f → ST PARSER_MANUAL_CMD 0xc4ac → LD → branch = mcu manually injects the
  exact wall command word (idx 34 saturated = frozen pcst upper) and polls
  consumption ⇒ H15 primary discriminator = 0xc4ac readback at park. (5) CORRECTIONS:
  R11 "LMEM_DMA read-only" wrong (mcu programs ADR/COUNT/CTRL via op18) ⇒ H5
  mechanism renamed; R23 "zero fw writes 0xc438" = artifact — 20 op18 STs/image but
  all low-byte SEI-shuttle commands, bit 20 never set ⇒ H16 STANDS + mcu-issues-SEI
  new fact (raises H16 positive-capture odds on vendor-mc runs). op1e = LD byte-lane,
  op1f = bit-test byte-lane (R20 ✓). Residues: op32 singleton, op1f@MSP boot,
  op1c-vs-1d polarity, 5 LD-fed SHIFT_COMMAND values. No new board hypothesis
  (queue hygiene R5); no board state touched.
- 2026-12-11 08:40 (entry 31) — R27 DEEPENING executed (checklist R0-R26 closed →
  bounded deepening per loop rule; R26 §6 designated residue: C-core identity) →
  docs/re-r27-ccore.md + scripts/mc_r27_ccore.py. ISA gate re-passed
  (file(1)=data, top4==0 ×3) before census. C block = full AMRISC debug-unit
  TWIN context (CSP/CPSR/CINT_VEC_BASE/CCPU_INTR_GRP/MSK/REQ/CPC_P/D/E/W/CINDEX0-7/
  CMIN/CMAX/CBREAK0-3/CDB/CSFTINT = host 0xcc80-0xccfc; named in vendor
  amrisc_regs.h beside the M set; vdec_1 has the same twin ⇒ per-block IP feature,
  not HEVC-specific). HOST SIDE: decoder_common.ko is the only vendor user — 3
  sites (amhevc_stop @0xaf94, loadmc @0xb36c, vdec_release @0x5600) all write
  CPSR=0 paired with MPSR=0 (and poll IMEM_DMA_CTRL bit15 — re-confirms R24);
  chewitt copies the discipline and starts ONLY MPSR=1; NOTHING anywhere sets
  CPSR≠0. FW SIDE: 415/415/428 C-band sites ×3 images (reads dominate — CINDEX5/6
  ×23, CPC_*, CCPU_INTR_*, CBREAK/CDB/CSFTINT; writes CINT_VEC_BASE 8W+13B-lane,
  CMIN/CMAX, CSP, CBREAK_CTRL). VERDICT: no live second core — the two
  config-looking writes are status exports (CSP ← CABAC_LEFT_INFO 0xc478,
  MSP ← DECODE_SIZE; a running core would crash on per-dispatch SP overwrite;
  same class as proven CPU_TRACE telemetry), and the fw never writes CPSR.
  Parser core ≠ C core (cmd16 16-bit microprogram vs AMRISC 28-bit) ⇒ the
  "CPC_P = parser PC" hope is NOT supported statically; pcst stays the parser's
  only window. BONUS: DUAL-WINDOW CONFIRMED — v0.4 vector fit (R25) proves imm
  0x000-0x214 = mcu-view debug block (host −0xc00), NOT LMEM ⇒ R18's "LMEM[0x60]"
  label superseded, all prior M-block/CPU_TRACE/H13 readings stand unchanged;
  R26 residue CLOSED. Residual RO-mirror-vs-latch + CINDEX-liveness ambiguity is
  runtime-only ⇒ H17 NEW (board-D-wifi in-session read-only C-band poller extension,
  same safety class as the 0xcc18 mpc read). H3 note: v0.4 +3 CBREAK_CTRL writes
  = staging class, no new risk. No board state touched.
- 2026-12-11 08:07 (entry 30) — R26 DEEPENING executed (checklist R0-R25 closed →
  bounded deepening per loop rule; R25 §6 residue bundle: op10-0x16 lane-op family) →
  docs/re-r26-laneops.md + scripts/mc_r26_laneops.py. ISA gate re-passed
  (file(1)=data, top4==0 ×3) before census. FAMILY MAP: op10=LD / op11=ST spill
  (lane↔r8+lane idiom) / op12/13=rare ST variants / op14,17,21,22,23 unused ×3
  (coherent usage map) / op15=ST conditional core-status sample / op16=ST post-LD
  snapshot; B bit0 = address don't-care (odd-B on both LD and ST). NAMING COUP:
  hevc_regs.h 0x3300-0x3353 names the whole mirror band — latch bank = MMIN/MMAX/
  MBREAK0 debug regs + MINDEX0-7 + MDB/MSFTINT + full C-core mirror ⇒ R25 "unnamed"
  corrected; R20 "MAC block mcu-private" CORRECTED (host 0xcd80-0xcdcc named in
  hevc_regs.h + TXHD; vendor host never touches). 0xc1cc DOSSIER: op15-only 17/17/12
  sites, EVERY one immediately post-op30, feeders = op1e/op1f LDs of MPSR+1/MPC_D/
  MBREAK_TYPE+3 ⇒ conditional core-status FLIGHT RECORDER in MAC block (consumer =
  RTL residue); zero fw reads, zero corpus parks; v0.4 overflow carries 3 sites.
  op16@0xc3c8: write-only snapshot sink, 7/8 fed by op19 LD [0xcd40 LMEM_DMA_CTRL
  HOST-VIEW] ⇒ mcu DM dual-view CONFIRMED at instruction level; fw reads+writes the
  C-block (CINT_VEC_BASE ×21 sites) = cross-core traffic, C-core identity open.
  bit15@0x72: masked-address CONFIRMED (0x14008 no-man's land + v0.4 0x00-0x3f =
  64/64 nops ⇒ un-armed = dead shipping fw + arm pre-dates cc=2 gate ⇒ unconditional)
  — H3 preflight #2 on proven grounds. (B,r)=(10,14) outlier CLOSED: computed-value
  store (ALU-fed r14→MMAX+1), convention is idiom not ISA rule. H13 poll set +=
  0xcdcc + 0xcc88 (in-session rule unchanged); H3 += R26 addendum. Residues:
  ST-variant microarch, 0xc1cc/0xc3c8 consumers, C-core identity, op1a/1c/1d/1e read
  variants, op12@0x71 r21 direction. No new board hypothesis (queue hygiene R5); no
  board state touched.
- 2026-12-11 07:55 (entry 29) — R25 DEEPENING executed (checklist R0-R24 closed →
  bounded deepening per loop rule; R18/R23/R24 carried residue: op11 A=9 predicate
  semantics) → docs/re-r25-op11.md + scripts/mc_r25_op11.py. ISA gate re-passed
  (file(1)=data, top4==0 ×3) before disasm. VERDICT: op11 NOT ALU/CMP — A13=9 is the
  byte ADDRESS 0xc048 (M1); ops 0x10-0x16 = byte-lane MMIO bank with lane↔register
  convention (0xc048+k ↔ r8+k, golden/blob_12 exact); **op10=LOAD, op11=STORE** pinned
  by 3 independent anchors (C1 latch→SCRATCH_I replay 0x9fd→0xa01; C2 v0.4 LD
  SCRATCH_I→op11 MINT_VEC_BASE 0x6f→0x72; C3 co-stores with proven write-class ops
  0xf20/21 + 0xa9/aa; "op11=load" leaves STREAM_START_ADDR replay source unwritten).
  GUARD: predicate = op20 bit-20 flag DIRECTLY (op11 = side-effect sample store; RTI
  restores flags across spin exit); main dump guard unique ×3 (r=8 + op11[0xc048]) and
  its op30 lands EXACTLY on R11 dump heads (blob_12→0x5e2, golden→0x5ef, v0.4→0x1004)
  — H16 STANDS, += 0xcc48 byte-0 secondary witness (per-frame bit-20 sample latch).
  BIGGEST: v0.4 preamble 0x72 = ONLY mcu-view 0xc008 write in any image ⇒ vector
  formula RESOLVED offline = block-index (base<<4): golden/blob_12 real base stays 0
  (table 0x0b ✓, R14 counter-evidence dissolved — per-frame 0xcc08 writes are the
  mirror-band SHADOW = host telemetry only); v0.4 arms base←SCRATCH_I at boot (4→0x40,
  table 0x4b ✓ exact fit). H14 REINTERPRETED (shadow vs real base), H3 += SCRATCH_I-
  at-boot PREFLIGHT GATE #2 (≠4 ⇒ vectors into nops = dead on first IRQ), H13 += 0xcc48,
  H16 CONFIRMED. Residues: op15/16 variant widths, op12/13 class, 0xc1cc unnamed cell
  (17 op15 sites, ACC1REG2-adjacent), v0.4 (B,r)=(10,14) outlier, bit15@0x72 mode-vs-
  address ambiguity. No new board hypothesis (queue hygiene R5); no board state touched.
- 2026-12-11 06:50 (entry 28) — R24 DEEPENING executed (checklist R0-R23 closed →
  bounded deepening per loop rule; R23 §7-designated DECODE_SIZE re-audit) →
  docs/re-r24-decodesize.md + scripts/mc_r24_decodesize.py. ISA gate re-passed
  (file(1)=data, top4==0 ×3) before census. READS 5/5/6, WRITES 0 ×3; old-A-convention
  control = 0 hits ⇒ Dec-10 "never reads" claim = scan artifact, formally retracted.
  5 site classes (§2): dead-cascade / vector+0x15 stamp IN the wall spin (blob_12+v0.4
  →CPU_TRACE telemetry; GOLDEN →IMEM_DMA_CTRL) / VLD-refill latch (live, golden kicks
  SAO_VERSION) / done-handler staging (live, cells+pre-WAIT ALU; v0.4 2nd site 0x722) /
  cold handler (golden+blob_12 echo DECODE_SIZE into DEC_STATUS full word = st-nibble
  pollution candidate; v0.4 → PARSER/MPRED_VERSION kicks = H6 positive on v0.4).
  VERDICT: no read feeds any branch ⇒ NO watermark gate ⇒ T3 + Dec-10 accumulation
  DEAD verdicts stand on new grounds (no-gate not no-read; T3 1/3 = lottery).
  NEW HAZARD: IMEM_DMA_CTRL bit15=DMA start (chewitt loader recipe) ⇒ golden class-2
  store of watermark ≥0x8000 = spurious IMEM self-reload = fw self-corruption —
  candidate mechanism for the mislabeled-golden 0/5 incident; our esparser feed hook
  (esparser.c:405) is NOT gated on hevc_vendor_mc → mainline+golden pairing arms it —
  ko one-liner flagged for board loop (NOT touched here: offline loop). H13 += 0xce00
  watermark-witness note; H3 += v0.4 class-5 kick delta. No new board hypothesis
  (queue hygiene R5); no board state touched.
- 2026-12-11 06:35 (entry 27) — R23 DEEPENING executed (checklist R0-R22 closed →
  bounded deepening per loop rule; adjudicated the live R18/R19/R20 dump-guard
  identity collision: "LMEM[0x87] b4" vs "0xc438 bit 4" = same instruction under
  A=bits21:9 vs imm=bits21:6 conventions) → docs/re-r23-guardcell.md +
  scripts/mc_r23_guardcell.py + external/vendor-regs/secure_apb-hevc-txhd.h
  (NEW: 722 HEVC_* regs with bitfield docs, recovered from TXHD u-boot
  secure_apb.h via googlesource — first public field map of this IP; same word
  index 0x310e as GXL). ISA gate re-passed (file(1)=data, top4==0 ×3) first.
  VERDICT: M1 masked-byte model CONFIRMED for read/test family (PARSER_INT_STATUS
  double anchor golden 0x3fc + vector 0x23: M1→0xc484 ✓ vs M2(×8)→0xc480 ✗; H13
  byte-1 stores inexpressible under M2; dump-preamble SCRATCH_F coherence).
  GUARD = HEVC_SHIFT_COMMAND word bit 20 = element_read_data[24] (family 132/
  132/134 sites uniform lane-2 + 1 lane-0 status arm/image; ZERO fw writes to
  0xc438-3b ×3; vendor host writes only 0x90/0x88 low-byte SEI commands per
  h265ko.dis @0x116ec) ⇒ purely parser-hardware-driven AND host-readable —
  R18 "anomaly latch" concretized. Guard block re-read: op30@0xf2b → 0x5e2 =
  R11 dump window head (first DIRECT arm-the-dump proof). Corrections applied
  in-place: R18/R19/R20 markers, H16 REWRITTEN (observable = 0xc438 bit 20
  0x100000 at park, board-D-wifi in-session reads only), H3 dump-park trigger named.
  BONUS FLAG: golden 0x3ee reads DECODE_SIZE 0xc35c (Dec-10 "never reads" claim
  was an old-convention artifact; snapshot-to-latch, T3 verdict likely stands —
  re-audit queued). Residues: op11 A=9 predicate, op20 bit-order, TXHD→GXL
  transfer. No new board hypothesis beyond the H16 rewrite (queue hygiene R5);
  no board state touched.
- 2026-12-11 05:25 (entry 26) — R22 DEEPENING executed (checklist R0-R21 closed →
  bounded deepening per loop rule; R18 §7 + R9 §2 designated residue: op24/25
  staging encoding) → docs/re-r22-staging.md + scripts/mc_r22_staging.py. ISA gate
  re-passed (file(1)=data, top4==0 ×3) before decode. ADDRESS MODEL RESOLVED:
  masked byte (0xc000 + imm&0x7fff) for ALL data-movement ops — 3 independent
  anchors (DEC_STATUS read↔echo pair, H13 byte-1 channel, IPP_TOP_CNTL); bit15 =
  per-op mode flag (op26/27 never set, op28/2f always set, op24/25 mixed), not
  address, not direction (r9 double-store dataflow kills both alternatives).
  BAND MAP delivered (§2): LMEM latches / shared regs / SKIP_CFG resume-index
  cells→STREAM_START_ADDR replay (R2-F2 mechanism) / mcu-private 0xc500-0xcfff
  (R2-F5 explained) / engine / DMEM staging band 0xe000-0x13fff (VLD+CABAC
  mirrors, progress, event snapshots, 4 orphan readbacks). VERDICT: staging =
  write-mostly flight recorder, not a datapath — dump handler is the only export
  ⇒ R9 §2 + R18 §7 CLOSED. Corrections: golden wf-cache-B = 0xd002 not 0xf02
  (per-fw cells); Dec-10 DRAM=workspace claim retracted (RPM chain multi-MB).
  Corpus: VLD window 2083/2249, dump 0 ✓. v0.4 delta = cold-region cells only ⇒
  H3 unchanged. No new board hypothesis (DMEM host-unreadable; R5 hygiene; H13
  poll set stands). No board state touched.
- 2026-12-11 05:00 (entry 25) — R21 DEEPENING executed (checklist R0-R20 closed →
  bounded deepening per loop rule; R19 §3/R20 §3-designated: v0.4 MAC/ACC delta +
  parser-init preamble = H3 first-suspects, never exactly disassembled) →
  docs/re-r21-v04delta.md + scripts/mc_r21_v04delta.py. ISA gate re-passed
  (file(1)=data, top4==0 ×3) before decode. FINDINGS: (1) MAC/ACC block named
  (amrisc 0xc180-0xc1c8, outside SCRATCH band, mcu-private) — v0.4 read census
  9 sites vs ×1 both others, ALL genuine insertions (masked-counterpart search
  negative). (2) VERDICT: telemetry + latch reads, NOT a new compute datapath —
  the 0x878 ACC "service" is the SHARED park block (golden 0x882/blob_12 0x85f
  byte-parallel: ST 0xc380→WAIT→MAC_CTRL2→WAIT→MBOX1) with a 1-word ACC read
  prepended; ZERO hits in 2249-sample corpus at any service window ⇒ never runs
  under our protocol; the only functional consumer (ACC[12:8] bif gate @0x321)
  is statically unreachable under the R16/R17 model; boot/ack/done reads discard
  or stage values. (3) R20 CORRECTION: SCRATCH_1 store @0x2cb writes live-in r8
  (parallel blob_12 0x286) — true ACC host witness = CPU_TRACE slot 1 (0xce01
  byte / 0xce04 word, done-path export @0x950) → H13 poll set += 0xce04.
  (4) Preamble cc=2 @0x73 block 0x6f-0x8f = parser inspection SNAPSHOT (reads
  SHIFT/CABAC/PARSER_INT_*/IQIT, MSP re-init, ST only mcu-private) — zero
  host-visible writes ⇒ observation-only, H3 risk DOWNGRADED. (5) BONUS:
  wall-hot vector +0x15 service byte-parallel blob_12 0x3e1 ≡ v0.4 0x431 (+0x50,
  same DECODE_SIZE→CPU_TRACE stamp + MEM shuttle), ONLY delta = two gates
  redirect into the ACC service ⇒ PARK PREDICTIONS for the roll: 0x43f-0x441 =
  same wall relocated, 0x87a/0x87c = ACC path fired (real delta), 0x10ac/0x10d6
  = dump (unchanged). Residue: cc per-value semantics, op0202 operand class,
  ACC read-side-effects (latch-on-read?) — offline-open low-priority. No new
  board hypothesis (queue hygiene R5; H3/H13 notes updated in place). No board
  state touched.
- 2026-12-11 04:13 (entry 24) — R20 RESIDUE SWEEP executed (checklist R0-R19
  closed → bounded deepening per loop rule; R19 §7 + R18 queued residues) →
  docs/re-r20-residues.md + scripts/mc_r20_residues.py. ISA gate re-passed
  (file(1)=data, top4==0 ×3) before decode. FINDINGS: (0) METHOD FIX — R19's
  exact-imm census missed byte-lane MMIO sites; with lane masking + dual-view
  name priority (amrisc wins imm≤0x214 + mirror 0xc00-0xe14; hevc 0x3001/
  0x3004/0x3061 clobber hazard documented) all 3 images write ACC1REG1/2 lanes
  (14/13/21 MMIO sites, ST25 sites excluded as DMEM staging per R9).
  (a) op20/op1f B = BIT INDEX (spans 0-15; guard family A=0x87 B=4 ×132/132/
  134) → H16 bit-4 observable CONFIRMED. (b) op1e↔MAC REFUTED as stated
  (blob_12 418 op1e sites, zero ACC reads; adjacency 3/9 not "all") — true
  v0.4 delta = 8 NEW reads ACC0REG1×7+MAC_CTRL1×1, 3 feeding branch gates
  (0x2c8/0x31d/0x878, no blob_12 successor match); MAC block mcu-private,
  host witness = SCRATCH_1 0xc304 export → H3 note rewritten. (c) 0xc214 =
  CPU_TRACE slot 5 (word 0x385): per-picture MCPU_INTR_MSK breadcrumb —
  done-service LD INTR_MSK→ST 0xc214/0xc216→re-read+test, service ST 0xc214
  + ST INTR_MSK-via-mirror; whole 0x200-0x21c band 37/40/43 WR, ZERO fw reads
  ⇒ host-readable 0xce14/0xce16 free telemetry, doubles as H14 re-arm witness
  → H13 poll set += 0xce14/0xce16. (d) golden MPSR writes @0xd4e/0xd58 =
  EXTR-computed value → ST MPSR → clear → bif→idle-head self-park shape,
  DEAD under R17 model (unreachable, 0/2230 corpus hits; blob_12/v0.4 have
  ZERO MPSR writes) → CLOSED, no board consequence. No new board hypothesis
  (queue hygiene R5). No board state touched.
- 2026-12-11 04:02 (entry 23) — R19 DEEPENING executed (checklist R0-R18 closed →
  bounded deepening per loop rule; R14 §6-designated: the "v0.4-only" parser-core
  inspection cluster = H3 delta surface) → docs/re-r19-ctrlblock.md +
  scripts/mc_r19_ctrlblock.py. ISA gate re-passed (top4==0 ×3) before decode.
  FINDINGS: (1) R14 §6 REFUTED by full-image census — control-block inspection sites
  exist in ALL 3 images (golden 62/blob_12 60/v0.4 70), byte-parallel relocated;
  R14's claim was a same-address window artifact. (2) DUAL-WINDOW model resolves the
  naming collision: mcu DM 0xc000-0xc214 = AMRISC core block, host DOS mirror
  0xcc00-0xce14 (anchor: our working mpc read = 0xcc18 = MPC_P); DEC_STATUS/SCRATCH
  shared at 0xc300+. (3) Cluster semantics: boot self-snapshot + dump-handler DMA arm
  (never fires) + per-picture done-service telemetry → CPU_TRACE 0xce00 (mcu writes
  12-15×/image; vendor host never reads — free channel; H13 poll set += 0xce00, H14
  re-arm witness). (4) TRUE v0.4-only deltas: MAC/ACC unit usage (ACC0REG1 ×7 +
  MAC_CTRL1; 3 branch gates; exports to SCRATCH_1 + CPU_TRACE; op1e↔MAC hypothesis —
  new H3 first-suspect) + MPC_W read + preamble CPC_D/E tests + 3 extra
  LMEM_DMA_COUNT writes + parser-init preamble block (SHIFT_STARTCODE/
  PARSER_INT_CONTROL reads, cc=2 @0x73). (5) GUARD IDENTITY: R18's "LMEM[0x87] b4"
  re-reads as 0xc438 HEVC_SHIFT_COMMAND (zero mcu writes ×3 images; vendor host
  writes bit4 in process_nal_sei SEI shuttle (1<<7)|16; our port defines
  SEI_DAT/SEI_DAT_DONE but never issues them, zero SHIFT_COMMAND writes; wall clip
  carries 1 SEI NAL at head) → H16 queued (board-D-wifi read-only 0xc438/0xc434 + nal39 log).
  (6) Reachability blob_12 34/60, v0.4 52/70; zero mpc corpus hits at any census site
  (fast telemetry — no falsification). Residue: op20 B = bit vs lane; op1e↔MAC
  unproven; golden-only MPSR writes @0xd4e/0xd58; 0xc214 stash purpose. No board
  state touched.
- 2026-12-11 03:22 (entry 22) — R18 DEEPENING executed (checklist R0-R17 closed →
  bounded deepening per loop rule; R11 §7/R16-designated: dump-handler entry condition
  + op30 polarity) → docs/re-r18-dumpgate.md + scripts/mc_r18_dumpgate.py. ISA gate
  re-passed (top4==0 ×3) before disasm. FINDINGS: (1) entry-arm census corrected —
  golden/blob_12 FOUR arms (main 0xf62/0xf2b + secondaries 0x64/0x2cc/0xe48 + golden
  parallels), v0.4 TWO (secondary arms folded into reorganized preamble: +op28 r=21
  +LI 0x1620 staging, cond-exits redirect idle-0x906→DMA-poll-0x971). (2) MAIN GUARD
  BYTE-PARALLEL ×3: op20 test LMEM[0x87] b4 → op11 A9B0 → op30 → dump; per-frame
  evaluation, zero fires in 2249 samples. (3) [0x87] bit4 has NO bit-op writer (only
  bit0→bit8 latch copies ×3 sites) ⇒ mcu-internal staging/DMEM-image armed ⇒ R11 §4
  "vendor host arms via discipline we don't replicate" CORRECTED — no host command
  reaches the guard; dump's own arming latch = [0x67] bit8 (WAIT_FLAG cache) set by
  the preamble, self-tested at sub-entry 0x699/0x6a7. (4) op30 polarity NOT statically
  decidable (entry0 guard cell [0x60] = multi-bit status, both st=05/ff runtime in svc
  0x738) and PROVEN IRRELEVANT for H3 — park at 0x10ac/0x10d6 = dump executed under
  either polarity; chase v0.4 staging ops if it fires. (5) runtime (st,mpc) corpus
  re-mined: 1667 pairs/42 distinct. No new board hypothesis (guard cell host-unreadable);
  no board state touched.
- 2026-12-11 02:24 (entry 21) — R17 DEEPENING executed (checklist R0-R16 closed →
  bounded deepening per loop rule; R16-designated residue: the "call/return via MSP
  emulation" hypothesis) → docs/re-r17-callreturn.md + scripts/mc_r17_callreturn.py.
  ISA gate re-passed (top4==0 ×3) before decode. VERDICT: call/return REFUTED — op34 =
  MSP push/pop (negative bits-18:6 imm, pre-WAIT save cluster, boot MSP-init site;
  MSP never via LOAD/STORE 0 hits ×3), RTI = interrupt-return only. Residue closed by
  vector head 0x111 (CMD_FETCH parse-service, zero static in-degree, guarded by the
  entry0-pattern op20 [0x60]b7 test — skeleton identical ×3 images) + branch-squash
  sites 0x3e6 (STREAM_RD-ack handler) / 0x77f. MINIMAL MODEL reach 2850/4096 covers
  40/40 observed mpc (ablation: all components load-bearing; selective vs the rejected
  4096 over-approx). Runtime naming: the two wall hot-spins are now identified service
  loops (CMD_FETCH re-serve @st=04/506/fc000000; STREAM_RD-ack re-serve @st=04-05/505/
  84100013) — mcu faithfully re-serves dead upstream resources, H12/P10 stands, H15
  still names the awaited resource. Queue: H14 expected-values sharpened (base must arm
  0x67/0x111 family else model reopens); H3 v0.4 heads 0x04a/0x0e0/0x150 noted; ISA.md
  op34 line corrected in amrisc-re (local). No new board hypothesis; no board state
  touched.
- 2026-12-11 01:58 (entry 20) — R16 DEEPENING executed (checklist R0-R15 closed →
  bounded deepening per loop rule; R10-designated CFG gap: full static reachability
  + runtime cross-check) → docs/re-r16-cfg.md + scripts/mc_r16_cfg.py. ISA gate
  re-passed (top4==0 ×3) before decode. FINDINGS: (1) boot-only CFG (reproduces
  R10's 391 exactly) explains just 4/40 observed mpc in the 2249-sample corpus —
  entry picture REFUTED. (2) Reverse cones show every observed dead cluster rooted
  at the fall-through AFTER an unconditional branch ⇒ NEW SPIN-EXIT MODEL: op31
  with disp<=0 (self/backward spin loops; 73 sites blob_12) is a park whose exit
  IS the interrupt (RTI resumes pc+1 past the branch). One edge rule: reach
  375→2601/4096, observed 4→33/40 (golden 2636, v0.4 2805). All-op31-link
  over-approx (4096/4096) rejected as non-explanatory. (3) Residue 7/40 (cmd-poll
  0x1db-0x1df, idle-poll 0x3ef/0x3f0) sit at FORWARD-jump fall-throughs =
  call/return via MSP emulation (op34 cluster 0x3fa-0x480, only 6 RTI words) —
  offline-open, next deepening candidate. (4) CASCADE DEMOTED: 0x67-f6 0/242
  reachable + zero mpc hits ⇒ live dispatch = vector entry0→0x738 + echo arms
  0xb31-b4e→0x26a/0xb40 (reachable ✓, R15 §2 runtime-confirmed). (5) R11 dump
  window now 207/207 reachable ⇒ never-fired is entry-CONDITION-gated (0xfd1),
  not reachability-gated. (6) MINT_VEC_BASE re-arm @0xf49 reachable ✓ (H14
  strengthened to direct discriminator). Queue: H13 expected-values CORRECTED
  (cmd-echo/0x08/0x00 sites in dead code — all-zero byte-1 = model default,
  capture = positive vector-entry test), H14 note added. pcst residue logged:
  wall substate CONSTANT 0x3e0 ×1633 + arg 0x1F saturation = parked loop cmd with
  pinned counter, not rotating internal counter; H15 stays the discriminator.
  No board state touched.
- 2026-12-11 01:25 (entry 19) — R15 DEEPENING executed (checklist R0-R14 closed →
  bounded deepening per loop rule; chose the wall-class attack: decode the 16-bit
  parser-command ISA) → docs/re-r15-parsercmd.md + scripts/mc_r15_parsercmd.py.
  ISA gate re-passed (top4==0 ×3) before disasm. No public prior art exists (web
  search negative). FINDINGS: (1) field model cmd16 = op[15:12]|svc=bit12|sm[11:10]|
  arg[9:0] — proven via mcu LI-0x1000 fetch mask + 341 pcst samples: 3/4 observed
  classes map onto table words EXACTLY (idx 1 healthy, idx 26 transient class, idx 35
  END); wall = idx 34 0xA40E opA-sm1 with LIVE arg 0x0E→0x1F (only long-running cmd
  in the program; 5-bit saturation = counter-stuck candidate). (2) 9 svc call points
  {op1×4, op9×3, opF, op7}; SKIP_CFG regs = LE resume-index byte lists. (3) R8
  REFINED: CMD_FETCH site-2 decode extracts bit14 → ST?2a DEC_STATUS BYTE-1 = H13
  step channel (END-vs-mid-program marker), NOT the st=4/8 echo — those come from
  LI r9,{4,5,6,0xb} dispatch arms 0xb31-b4e→0x26a full-word ST?29. (4) BIGGEST:
  mcu↔parser-core interface includes PARSER_MANUAL_CMD 0xc4ac (×4 sites, adjacent
  LI 0x1483 = well-formed cmd16 injection candidate) + MEM_RD/WR_ADDR/RW_DATA
  0xc4b0-4b8 shuttle cluster (cells 0x20/0x48 = parser internal memory = RPM data
  path); vendor host never touches them; chewitt AV1 codec is live public proof the
  MEM window works. (5) Program is host-provided ⇒ identical under H3/v0.4 rolls.
  Queue: H15 NEW (parser-window read-only tracer at park on board-D-wifi — names the
  resource idx 34 waits on, settles op-0x18 direction question, informs H12/P10).
  Residue: op0/op8/opA exact semantics = parser RTL (offline-unreachable); substate
  lo-16 unmodeled. No board state touched.
- 2026-12-11 00:52 (entry 18) — R14 DEEPENING executed (R13 §4-designated: model the
  AMRISC interrupt vector table + MINT_VEC_BASE re-arm) → docs/re-r14-vectors.md +
  scripts/mc_r14_vectors.py + external/vendor-regs/ (vendor amrisc_regs.h et al.
  rescued from 24h-eroding scratch). ISA gate re-passed (top4==0 ×3) before decode.
  FINDINGS: (1) control block FULLY NAMED (MINT_VEC_BASE 0xcc08, INTR_MSK/REQ
  0xcc10/14, CPU_TRACE 0xce00 — corrects R2-F5). (2) ADDRESSING CORRECTION:
  direction = opcode class not bit15 (264 write-class stores bit15-clear;
  imm16≈A×8+lane); R13 byte-1 census unaffected (29/35/38 both rules) but its
  SCRATCH census missed the mcu's OWN SCRATCH_I writes (blob_12 0x9ed/0xa01,
  v0.4 0xa58/0xa6c, golden none) ⇒ host-controls-vector-base hazard BOUNDED.
  (3) VECTOR TABLE: identical 5-entry skeleton ×3 (entry0 bif→parse service,
  re-test loop, DECODE_SIZE→CPU_TRACE stamp, STREAM_RD ack, PARSER-IRQ ack;
  v0.4-only +0x1b→idle-head; WAIT+RTI park). Bases 0x0b/0x0b/0x4b — v0.4 preamble
  shifted +0x40 = 4×0x10 = host auto NAL_SEARCH_CTL (block-index theory, unproven:
  golden works with SCRATCH_I=4 at block 0). (4) MINT_VEC_BASE written exactly once
  per image (0xf84/0xf49/0x0fef, identical shape) inside the per-picture
  decode-done handler. (5) v0.4-ONLY MPSR/MPC_*/CPC_*/CINT_VEC_BASE parser-core
  inspection cluster 0xb50-0x10b4 + mcu IMEM_DMA_CTRL self-write sites. Queue:
  H14 NEW (vector-base tracer, board-D-wifi in-session reads — PREFLIGHT GATE for H3);
  H3 + H13 notes updated in place. No board state touched.
- 2026-12-10 23:37 (entry 17) — R13 DEEPENING executed (checklist R0-R12 closed →
  bounded deepening per loop rule; H13-designated: build the step-code decode table
  the board tracer needs) → docs/re-r13-stepcodes.md + scripts/mc_r13_stepcodes.py.
  ISA gate re-passed (top4==0 ×3) before decode. FINDINGS: (1) byte-1 channel = 5
  staging classes with identical skeleton in all 3 images (cmd-echo ×1 / const ×3 /
  copy ×4 / computed ×26 / unknown ×1 for blob_12) — H13 expected values now
  concrete: cmd-echo (byte-1==host cmd), 0x08 done-stamp @0x7eb, 0x20 starve @0x6af,
  0x00 idle @0x926; dump-cluster (11 computed sites) never fires per R11.
  (2) SIBLING TRACE SLOTS: dispatch cascade snapshots cmd→SCRATCH_0 b1, VLD
  SHIFTED_DATA→b2/b3+SCRATCH_1 b3, DMEM→SCRATCH_G/DEBUG_REG1+SCRATCH_1 — persistent
  (word echo doesn't clear them) ⇒ H13 tracer upgraded to 8 poll addresses; explains
  parked dinfo=0x7. (3) ENTRY MODEL REFINED: cascade has ZERO static in-degree;
  preamble 0x0b-0x24 = AMRISC interrupt vector table; mcu re-arms MINT_VEC_BASE
  from SCRATCH_I (=host NAL_SEARCH_CTL) at 0xf48/49 ⇒ dispatch is vector-driven
  (corrects R12 "compare chain" scope to phase-1 + static arm 0x699); host
  indirectly controls vector base = noted hazard, tracer logs 0xc348 read-only.
  (4) v0.4 vocabulary SAME (dump cluster relocated to overflow 0x1074-0x1092,
  11 byte-parallel sites — re-confirms R11) ⇒ table ports to H3 roll unchanged.
  Queue hygiene: no new board hypothesis; H13 + H3 notes updated in place. No board
  state touched.
- 2026-12-10 23:04 (entry 16) — R12 DEEPENING executed (R10/R11-designated CFG step:
  model the DEC_STATUS dispatch) → docs/re-r12-dispatch.md + scripts/mc_r12_dispatch.py.
  ISA gate re-passed (top4==0 ×3) before decode. FINDINGS: (1) dispatch = two-phase
  WAIT-resume LINEAR COMPARE CHAIN (blob_12 phase-1 LD@0x2f, phase-2 head LD@0x62, arms
  0x67-0xf6 → handler/idle-head), op2-zero = idle-return marker (0x273/0x266/0x6a), NOT
  a jump table — CFG gap explained by WAIT-resume fall-through + static arms. (2) Branch
  cc field bits 21:19 pinned constant-per-opcode over 1270 sites (op31=7 uncond, op30=0
  flag-cond; bit5==r==0 always) — closes R10 "B[8:6] selector" residue (was a misnomer);
  one v0.4-only cc=2 site @0x73 in the parser-init block (H3 first-suspect). (3) EMPIRICAL
  (st,mpc) correlation mined from 670 board-log samples: st=04 → VLD-refill WAIT window
  0x6f0-0x6f3 ×598 = R8 victim model runtime-CONFIRMED (mcu WAITs on engine events at
  the wall; host DEC_STATUS re-kicks provably useless — H12 stands); st=05 → handler D
  re-poll 0x716-0x728. (4) Inventory: DEC_STATUS word-loads 21/21/27 (v0.4 +6, relocated
  dispatcher 0x6c + self-spin 0x6d), byte-1 step stores 29/35/38 (re-confirms R11 under
  imm16 model). H13 strengthened (step codes = dispatch-arm markers → router telemetry).
  Queue hygiene: no new board hypothesis; H12/H3/H13 notes updated in place. No board
  state touched.
- 2026-12-10 22:52 (entry 15) — R11 DEEPENING executed (H3-designated: exact disassembly of
  the v0.4 overflow region 0x1000-0x10d6) → docs/re-r11-overflow.md +
  scripts/mc_r11_overflow.py. ISA re-verified (file(1)=raw data, top4==0 all 3 images)
  before disasm. FINDINGS: (1) overflow = dispatch-loop tail (0x1000-0x1002, zero static
  in-degree ⇒ indirect-dispatch arm) + done-path context/LMEM DUMP HANDLER relocated from
  blob_12 0x5ee-0x67d (byte-exact, delta +0xa22; entry 0xfd1 ≡ blob_12 0xf2b) + grown
  preamble (SCRATCH_F + LMEM_DMA confirms + LI 0x1000) + WAIT 0x10ac + deferred-dispatch
  chain (8 cond exits to service handlers) + terminal WAIT 0x10d6. (2) KEY: ZERO of 1252
  board-log mpc samples in blob_12 handler window 0x5e2-0x6b0 ⇒ handler never fires on
  our protocol ⇒ H3 predictions CORRECTED (park at 0x10ac/0x10d6 = dump NEWLY FIRED =
  real delta; truncated 0x1000 load provably broken — roll straight at 0x1100).
  (3) DMA poll 0x971: LMEM_DMA_CTRL×2 + WRRSP_LMEM read + 0x3e00/0x3e01 writes (R9 residue
  explained = mcu progress staging). (4) NEW CHANNEL: DEC_STATUS byte-1 step codes
  (35/38 write sites) — audited transient vs our full-word host writes → H13 queued
  (≤5 ms read-only poll tracer, board-D-wifi preferred). Residue: op30 polarity open, indirect
  dispatch table = next CFG step. No board state touched.
- 2026-12-10 21:39 (entry 14) — R10 DEEPENING executed (R1'-designated next step: resolve
  the branch-displacement model) → docs/re-r10-branchmodel.md + scripts/mc_r10_branchmodel.py.
  Full-grid brute force over all 417 golden branch sites pins UNIQUE model: disp = bits 18:6,
  13-bit signed, word units, target = pc+disp — 0/417, 0/405, 0/448 anomalies across
  golden/blob_12/v0.4 (runner-up 16). All three runtime anchors pass incl. the independent
  0x771 self-poll. ROOT CAUSE of entry-13 confusion: ISA.md claimed field = A[21:9]; actual
  bits 18:6 — width/sign were right. Mid-analysis 11-bit truncation briefly produced a
  false "images truncated at 16KiB" theory (tail branches to 0x103b-0x127e) — retracted
  within the entry once the 13-bit model decoded every site in-range; wrap-mod-4096 and
  op30-unsigned variants tested and dead. CFG first fruits: 0x273 dispatch head in-degree
  28; live hot regions (0x1ea idle, 0x6e8-0x701 VLD, 0xf2f-0xf33 done) have zero branch
  in-degree ⇒ WAIT-resume entry; static reach from 0x0 only 391/3992 → indirect DEC_STATUS
  dispatch is the next offline CFG step. amrisc-re repo fixed locally (dis3.py decode,
  ISA.md branch+dispatch lines, cfg_entries.txt regenerated; no remote there). Board-log
  mpc scan (1252 samples, max 0xf33) consistent. Queue: no new board hypothesis (R5 hygiene
  — nothing forced); H3 note added (overflow region now exactly disassemblable). No board
  state touched.
- 2026-12-10 20:16 (entry 13) — R1' DEEPENING executed (H3-designated prereq "hot-loop diff,
  cheap do first"; checklist R0-R4/R8/R9 closed, R0b-3/H12 are board-loop items) →
  docs/re-r1p-hotloop.md + scripts/mc_r1p_hotloop.py. ISA re-verified top4==0 all 3 images
  before disasm (critical rule). FINDINGS: (1) v0.4 code extent 0x10d6 → image 0x10d7 words =
  0x358B overflow past 16KiB (R1's 0x35c = trailing-word count); file tail past 0x10d7 is zero
  padding → H3 must size IMEM_DMA_COUNT from IMAGE extent, not the 9216-word file count (>cap).
  (2) WAIT census 65/64/70 — v0.4 has 2 WAITs in the OVERFLOW region (0x10ac, 0x10d6): NEW park
  points blob_12/golden cannot reach; 0x10ac = grown done/ff LMEM-dump handler (SCRATCH_F read
  0x10a6 + LMEM_DMA ADR/COUNT 0xd44/48). (3) CMD_FETCH parse-echo preserved but relocated
  +63/+80 words (0x12f/0x2e5→0x16e/0x335), same LI-mask→LOAD-0x450→echo shape. (4) WAIT_FLAG
  surface grows under v0.4: 2 decode-service reads (0x7df/0xfd3 = blob_12 0x7c6/0xf2d) + 2
  early debug/trace reads (0xb0/0xb5 w/ SCRATCH_G/H) → H10 premise needs revisit on a v0.4 base.
  (5) SCRATCH_F read-only in v0.4 too (0x10a6 bit15-clear) — R7 invariant holds. (6) In-window
  sites re-laid-out (early +64 cluster then scattered, +4 new) — don't map blob_12 mpc 1:1.
  SCOPE LIMIT: branch-displacement model UNVERIFIED (ISA.md known pairs fail both conventions) —
  first attempt's back-edge/loop output discarded as noise; no CFG analysis this step. Resolving
  the branch model = next deepening candidate. Queue hygiene: H7/H8 marked DEAD per board-loop
  ROADMAP entries 70/71 (cited); H3 prereq resolved w/ predictions; H10 v0.4 caveat added;
  header "current wall" refreshed to the p4off/P4-regression state. No board state touched.
- 2026-12-10 18:58 (entry 12) — R9 deepening executed (R8 §4 designated next candidate:
  imm≥0x1000 out-of-window class) → docs/re-r9-immwindow.md + scripts/mc_r9_immwindow.py.
  cyrozap disasm.py re-fetched = raw bit dumper, no addressing modes; vendor global-word
  headers were the discriminator. FINDINGS: (1) LOADS byte model holds out-of-window —
  110 sites/46 distinct, 108 named, ALL VDEC_HEVC engine block (IPP TOP 0x34xx, DBLK
  0x35xx, MPP weight/canvas, SAO 0x36xx, IQIT-SCALELUT 0x37xx); models (b)/(c) dead.
  (2) Pre-WAIT staging decoded: LOAD SAO_INT_STATUS(0x1810→0x3604) → stash → WAIT ⇒
  mcu awaits frame-write/SAO event ⇒ H9 addresses pinned (0xd810/0xc810/0xd004).
  (3) STORES split: ops 0x24/0x25 = LMEM/DMEM VLD staging (0xf849-class unaligned,
  0x800/0x2000 blocks) — R2's 212-MMIO-store count inflated ~2x; ops 0x28-0x2f = real
  MMIO: echo 0x8300 x44/45 + mcu programs engine itself (IPP_TOP_CNTL, WEIGHT/CANVAS,
  SAO_VERSION kick, VLD_STATUS_CTRL, DC_SCALER, DOS_SW_RESET0/APB_ERR_STAT/MCRCC_STALL)
  — mcu is the engine sequencer. (4) v0.4 read-set identical (46 distinct) ⇒ H3 skeleton
  parity confirmed offline. Residue (non-blocking, no board pokes): unaligned DOS
  0x3f80-0x3fff writes (debug/trace candidate), 4-5 bit15-set load anomalies.
- 2026-12-10 18:47 (entry 11) — R8 deepening executed (skill-designated next RE step:
  CMD_FETCH/CMD_STATUS refs + the 0x700 halt function) → docs/re-r8-parser-halt.md +
  scripts/mc_r8_fetch_halt.py. FINDINGS: (1) parse-event generator PROVEN = CMD_FETCH
  poll x2 sites/blob (LI 0x1000 mask → LOAD 0xc450 → decode → DEC_STATUS echo);
  CMD_STATUS has ZERO mcu refs — pcst is host-only mirror, mcu-polls-CMD_STATUS dead.
  (2) The mpc=0x700 park is a WAIT instr (golden 0x701) ⇒ mcu is VICTIM not culprit;
  wall is parser-core-side: pcst=0xa41f03e0 = frozen mid op-0x29 (table idx 34, last
  substantive cmd; count field live-progress, not programmed 0x0e) with lvl=2.16MB
  ⇒ host "wake the mcu" probes are dead ends. (3) P10 (hevc_recover port: SW_RESET3
  pulse + parser-core off/on + 37-cmd re-send) is the mechanistically correct rung,
  NEVER cleanly measured (P4 storm poisoned its ladder) → H12 queued TOP after the
  P4-fixed rebuild (board-D-wifi). Vendor watchdog parity confirmed (10ms timer, empty_flag=
  PARSER_INT_STATUS bit6, LEVEL>0x200, 30+10 entry escalation = our pswd/ladder class).
  (4) OPEN: imm≥0x1000 out-of-window class ~150 sites (pre-WAIT LOAD 0x1810 x12 →
  ST 0x3f01; clusters match VDEC_1/VDEC_HEVC global bytes OR DMEM extension; bank
  model weakened by in-window 0x810 x7) — discriminator next deepening candidate,
  do NOT poke from boards.
- 2026-12-10 17:55 (entry 10) — R7 DEEPENING executed (resolving the R6-vs-Dec-10
  SCRATCH_F contradiction) → docs/re-r7-scratchf.md + scripts/mc_r7_scratchf.py.
  FINDINGS: (1) mcu NEVER writes SCRATCH_F — 0 write sites in blob_12 AND mainline
  golden (reads x4/x5) → the "vendor mc pulses RPM strobe" model REFUTED; vendor
  get_rpm_param (SCRATCH_F bit16 spin) is H265_DEBUG_SEND_PARAM_WITH_REG-gated
  (vh265.c:7805), debug-only. (2) H11 premise REFUTED — our port already writes
  SCRATCH_F=wkaddr+LMEM_OFFSET at setup_workspace(:923)+restore_scratch(:573).
  (3) REAL BUG FOUND: our :3814 strobe wait reads back our own LMEM_DUMP_ADR as
  event-1 "strobe" (log: f=2cea0100 left=50000), ACKS BY WRITING 0, destroying
  the LMEM dump destination the mcu reads x4 at done/ff; every later event burns
  the full 50000-iter dead spin (f=0 left=0, ~150 ms intervals). H11 rewritten =
  DELETE strobe block + :2028 FIFO drain (board-D-wifi, ko-only, timing-retune caveat).
  (4) LMEM_DMA triple read-only for both sides (0 mcu writes, vendor host never
  programs) → H5 reframed as auto-arm confirmation read, not a host delta.
- 2026-12-10 17:40 (entry 9) — R6 DEEPENING executed (checklist R0–R4 closed; targeted
  the entry-8 candidates: op08/op15 semantics at 0x531 + LMEM triple consumer) →
  docs/re-r6-waitflag-sites.md + scripts/mc_r6_scratch_sites.py. FINDING: R4
  mislabeled the register — vendor header is WORD-indexed, byte 0xc334 = SCRATCH_D =
  SCALELUT (vh265.c:683), so the 0x531/0x568 reads are the SCALELUT buffer address
  feeding the LMEM_DMA triple (address bit-field ops, host parity: we write it too at
  :567/:916 — no delta, triple-consumer question CLOSED as DMA-setup, not a gate).
  TRUE WAIT_FLAG (SCRATCH_E=0xc338) mcu reads: blob_12 0x7c6/0xf2d, mainline golden
  0x7e8/0xf64 — LOAD→snapshot-to-local-cell in decode-service (0xf2d sits right before
  the F3 SAO-poll window). H10 premise survives, sites rewritten, stays vendor-gated.
  BONUS: LMEM_DUMP_ADR = SCRATCH_F (vh265.c:686), mcu reads it x4 in the done/ff
  handler region (0x681–0x6a1), our port NEVER writes it → H11 queued (board-D-wifi one-liner).
- 2026-12-10 16:58 (entry 8) — R4 executed → docs/re-r4-feedpath.md + scripts/mc_r4_waitflag.py.
  Feed handshake diffed vendor-vs-ours site-by-site: INT_CONTROL identical (0x69400091,
  vh265_init bit15 block = dead FORCE_CLK knob), esparser write_data carries ZERO
  handshake on both sides (P6/R3 §6 pre-answer confirmed). NEW FINDING: WAIT_FLAG
  (SCRATCH_E 0xc334) bit1 lifecycle — vendor sticky-0x3 during normal decode
  (set at slice-header 5174; parse-next 7774 and 5-kick 8025 never touch it;
  clear+ACTION_DONE = skip-AU only), ours clears bit1 at parse_next_kick + ladder
  4-kick → mcu samples wf=1 where vendor mc samples wf=3; fw reads SCRATCH_E at
  exactly 0x531/0x568, both feeding the LMEM_DMA triple (0xd40/44/48) — a real
  host→mcu signal at the frame-write gate, invisible to park-snapshot checks.
  H10 (sticky bit1 in vendor mode) queued for board-D-wifi, pair-tested after H7. All
  checklist items R0–R4 now CLOSED; R5 ongoing (queue fed). Next offline candidates:
  deepening (op08/op15 bit-op semantics at 0x531; LMEM_DMA triple consumer trace)
  or chewitt amvdec ISR comparison vs R3 findings.
- 2026-12-10 16:32 (entry 7) — R0b-2 RESOLVED with NO DTB work: entry-6 spec was wrong again —
  board 7.2 meson-gxl.dtsi:971 already carries chewitt's byte-identical &vdec override
  (clocks dos_parser/dos/vdec_1/vdec_hevc + RESET_PARSER/esparser; mainline meson-vdec needs
  the same reset). Verified against the SHIPPED deb DTB (7.2.15 P180f): clocks=<54,17,153,156>
  per gxbb-clkc.h, resets=<&reset 40>, compatible "amlogic,gxl-vdec","amlogic,gx-vdec" —
  every probe requirement satisfied (mbox0 optional-absent OK). ko NOT inert: modinfo alias
  matches live DT → auto-load race with meson-vdec if installed → /tmp-staging recipe +
  rmmod/insmod switch written into R0b-2; VP9 mis-advertisement caveat (gxl table on GXLX2)
  noted; 666MHz clk policy flag unchanged. H1 UNBLOCKED — R0b-3 board test ready for
  hevc work log NOW (ko artifact md5 a31f64a9…). R4 still open.
- 2026-12-10 16:20 (entry 6) — R0b-1 DONE: meson-amvdec.ko builds clean on board 7.2 worktree
  (artifacts/, md5 a31f64a9…, BTF-stripped, vermagic match). Snapshot completed to 39 files;
  COMPAT(7.2): VC1 dropped wholesale (7.3-only uAPI, 212 errs), H264 dropped (no
  CONFIG_V4L2_H264 on board; WARN stubs for esparser's unreachable call sites), amvdec_compat.h
  adds AM21C/AM21B/VC1_SLICE fourccs. R0b-2 spec corrected: his probe REQUIRES DT clocks
  (dos_parser/dos/vdec_1/vdec_hevc via his meson-gxl.dtsi &vdec override) — of_match extension
  alone would EPROBE_DEFER forever; DTB route needed + clk_set_rate(666MHz) policy flag raised
  for board loop. H1 prereq now: DTB glue only. R4 still open.
- 2026-12-10 13:35 — file created; loop stood up (user approved doctrine v2: boards
  verify, workstation thinks).
- 2026-12-10 14:05 (entry 2) — R0 executed: chewitt amvdec sources + meson-firmware fetched
  (snapshot external/chewitt-amvdec/); fw comparison done (gxl_hevc.bin==mainline golden;
  NEW v0.4 vendor blob extracted from video_ucode.bin → fw/); GXLX claim confirmed;
  handshake analysis + verdict MERGE-as-2nd-driver in docs/re-chewitt-eval.md; R0b + H1/H2
  queued. Not upstream (torvalds master has no amvdec dir).
- 2026-12-10 13:50 (entry 3) — R1 executed → docs/re-mcu-blobs.md. ISA PROVEN AMRISC
  (capstone: MIPS/ARM/AArch64/RV32 garbage 99.7-100%; AMRISC top4==0 invariant holds
  4096/4096; scripts/isa_check.py). All 20 mc_blobs identified (header=name@code−0x300;
  carve offsets verified delta=0 in emmc_full_backup.img): only blob_12=gxl_hevc +
  blob_11=g12a_hevc are HEVC; vendor container 48KiB=seg0 GXL+sc2_mmu+tl1_mmu (carved
  to fw/). v0.4: new build (4025/4096 words differ vs golden), same skeleton incl. both
  CMD_FETCH poll sites, but code overflows 16KiB by 0x35c B → H2 gate resolved, H3
  (IMEM_DMA_COUNT=0x1100 load) queued as priority board test for board-D-wifi. R2 unblocked.
- 2026-12-10 14:55 (entry 4) — R2 executed → docs/re-mcu-regwrites.md + scripts/mc_regwrites.py.
  Address model re-validated (imm16=byte operand, LI=A; ISA.md DRAM reading was artifact);
  fetched vendor GXL hevc_regs.h @1bd6972c (721 defs — names the whole 0xc800-0xce00 window).
  212 stores/300 loads/64 waits segmented; per-state write graph built; echo=4 pinned at 0xb40.
  F1 mcu never writes MBOX/INTR_REQ (wait=handshake), F2 mcu owns STREAM_START_ADDR
  repositioning, F3 decode/SAO-done are polled segments, F4 GXL HAS LMEM_DMA (skill
  corrected), F5 0xc500-7fc/0xca00 = mcu-private (stop poking), F7 CPU_TRACE hooks live.
  H4/H5/H6 queued for board-D-wifi (MPRED_INT_EN gap, LMEM_DMA busy, version-kick alias). R3 unblocked.
- 2026-12-10 15:23 (entry 5) — R3 executed → docs/re-r3-vdone-gates.md + scripts/mc_r3_gates.py.
  Wall answer: vdone is HOST-side (poll arbiter level-scan), not an mcu state; log-mining gives
  the discriminator — storm = `intr=504 st=05` ×292 (stale parse-ack, 5-kick unconsumed),
  healthy = `intr=500 st=05` ×159 1:1 with DPB/outputs. FW proof: seg 0xc92 stages DEC_STATUS
  echo 0xe NAL_DECODE_DONE (LI+DMEM→SCRATCH_0), vendor routes 0xa/0xe to pic_done
  (vh265.c:7441-7510), our ISR coerces to parse path. H4 premise REFUTED (vendor never
  programs MPRED_INT_EN — CTRL1 bit24 is the dead clk-knob). H7 (nibble-4 arbiter fix,
  TOP PRIORITY, ko-only)/H8 (0xa/0xe routing trace)/H9 (raw-status poll readback) queued
  for board-D-wifi. R4 pre-answered (§6): feed-path delta = completion-consumption context, not
  WAIT_FLAG/INT_CONTROL.
