# R7 — SCRATCH_F full usage profile: strobe model refuted, ack bug found (entry 10, 2026-12-10)

Deepening step (checklist R0–R4 closed). Trigger: resolve the contradiction between
R6's "LMEM_DUMP_ADR = SCRATCH_F, mcu READS it x4, our port never writes it" (H11)
and the Dec-10 "2021 VENDOR PROTOCOL" note claiming the mcu WRITES SCRATCH_F as
an RPM event strobe that the host acks with 0.

## 1. The alias is real and double-purpose
Vendor vh265.c:685-686 defines BOTH names on the same register:
```c
#define RPM_CMD_REG     HEVC_ASSIST_SCRATCH_F   /* 0xc33c */
#define LMEM_DUMP_ADR   HEVC_ASSIST_SCRATCH_F
```
Host writes LMEM_DUMP_ADR once at config_work_space (vh265.c:3464) with
`hevc->lmem_phy_addr` — a dedicated kmalloc'd+dma_map'd buffer, LMEM_BUF_SIZE =
0x500 words (vh265.c:832, "non mmu mode lmem size: 0x400, mmu mode: 0x500").

## 2. Firmware scan: the mcu NEVER writes SCRATCH_F (scripts/mc_r7_scratchf.py)
- blob_12 (vendor): READ sites 0x681, 0x699, 0x69f, 0x6a1 — WRITE sites: **0**.
- mainline golden: READ sites 0x68e, 0x6a7, 0x6ad, 0x6af, 0x915 — WRITE sites: **0**.
The "mc pulses SCRATCH_F with bit16 ready-strobe" model is REFUTED at the ISA level.
Corroboration: the vendor's `get_rpm_param()` (the SCRATCH_F bit16 spin+ack loop,
vh265.c:1948-1961) is called ONLY under `H265_DEBUG_SEND_PARAM_WITH_REG`
(vh265.c:7805) — a debug-only alternate RPM channel, never in the normal path.
Normal vendor RPM consumption = DRAM block only.

## 3. Our port DOES write SCRATCH_F — then our v19-era ack destroys it
- codec_hevc_setup_workspace (:923) writes `LMEM_DUMP_ADR = wkaddr + LMEM_OFFSET`
  at session setup (mainline discipline, proven on G12A); codec_hevc_restore_scratch
  (:573) re-writes it after SW_RESET3 recovery rungs. **H11 as written is REFUTED.**
- BUT the v19-era vendor-mode strobe wait (codec_hevc.c:3814 block) polls
  `RPM_CMD_REG != 0` and ACKS by writing 0. Saved board logs (testdata/
  p5-boot0399b820-roll5.txt) show exactly what happens:
  - FIRST parse event: `hevc-strb: f=2cea0100 left=50000` — non-zero immediately
    because it reads back OUR OWN LMEM_DUMP_ADR value (0x2cea0100 = wkaddr+
    LMEM_OFFSET; bit16 NOT set, so the :2028 FIFO drain correctly got=0).
    The ack then writes SCRATCH_F = 0.
  - EVERY later event: `hevc-strb: f=00000000 left=0` — full 50000-iteration
    dead spin (nothing ever pulses it), ~130-160 ms event intervals in the log
    consistent with a large dead-time component per event.
- Net deviation vs vendor: vendor steady state keeps the LMEM dump destination in
  SCRATCH_F for the whole session; ours zeroes it at the first event, and the mcu
  reads SCRATCH_F x4 in the done/ff handler region (§1 of R6) — after event 1 the
  mcu reads 0 there.

## 4. LMEM_DMA triple: read-only for BOTH sides
blob_12 + golden: LMEM_DMA_CTRL/ADR/COUNT (0xd40/44/48) have 14-20 mcu READ sites,
**0 mcu WRITE sites**; vendor vh265.c has zero host writes to them either (only
dma_sync_single of the lmem buffer at 7824/8102 to CPU-read the dump). The mcu's
done-region reads interleave SCRATCH_F with LMEM_DMA_ADR/COUNT + LI constants
(0x10/0x7e/0x1000/0x1020) — consistent with the HW auto-arming the dump DMA from
SCRATCH_F, or the triple being unused on this path. H5's "transfer the host never
programmed" framing is corrected: the VENDOR host never programs them either, so
the triple is not a host-vs-vendor delta; the park-time readback is still worth
taking (ADR == wkaddr+LMEM_OFFSET would confirm the auto-copy; 0 => dump never
triggered).

## 5. Queue consequences
- H11 REWRITTEN (was: add a SCRATCH_F write — refuted, we already write it):
  DELETE the vendor-mode strobe wait+ack block (:3814) and the RPM_CMD_REG FIFO
  drain (:2028 vendor branch) — they wait on a signal the mcu provably never
  sends, and the ack corrupts the LMEM dump destination the mcu reads at done.
  Expected observables on board-D-wifi: (a) `hevc-strb`/`hevc-rpmF` lines gone;
  (b) park-time SCRATCH_F readback == wkaddr+LMEM_OFFSET (nonzero) instead of 0;
  (c) per-event dead spin removed — event cadence may tighten; wall class may
  change (outputs > 43 or different park signature).
  CAVEAT for the board loop: ladder/settle timings (hevc_settle_ms=150, recheck
  cadences) were tuned WITH the ~150 ms/event dead spin present; a spin removal
  changes inter-kick timing — judge on 3-run medians per doctrine, and expect a
  settle re-tune follow-up if rolls regress.
