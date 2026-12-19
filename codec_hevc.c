// SPDX-License-Identifier: GPL-2.0+
/*
 * Copyright (C) 2018 Maxime Jourdan <mjourdan@baylibre.com>
 * Copyright (C) 2015 Amlogic, Inc. All rights reserved.
 */

#include <linux/firmware.h>

#include <media/v4l2-mem2mem.h>
#include <media/videobuf2-dma-contig.h>

#include "codec_hevc.h"
#include "dos_regs.h"
#include "esparser.h"
#include "hevc_regs.h"
#include "vdec_helpers.h"
#include "codec_hevc_common.h"

/* HEVC reg mapping */
#define HEVC_DEC_STATUS_REG	HEVC_ASSIST_SCRATCH_0

static int hevc_settle_ms = 150;
module_param(hevc_settle_ms, int, 0644);
MODULE_PARM_DESC(hevc_settle_ms, "min ms after 5-kick before silent decode-done fires");

#define HEVC_ACTION_DONE	0xff
#define HEVC_ACTION_DEC_CONT	0xfd	/* vendor vh265.c:604 */
#define HEVC_RPM_BUFFER		HEVC_ASSIST_SCRATCH_1
#define HEVC_SHORT_TERM_RPS	HEVC_ASSIST_SCRATCH_2
#define HEVC_VPS_BUFFER		HEVC_ASSIST_SCRATCH_3
#define HEVC_SPS_BUFFER		HEVC_ASSIST_SCRATCH_4
#define HEVC_PPS_BUFFER		HEVC_ASSIST_SCRATCH_5
#define HEVC_SAO_UP		HEVC_ASSIST_SCRATCH_6
#define HEVC_STREAM_SWAP_BUFFER HEVC_ASSIST_SCRATCH_7
#define H265_MMU_MAP_BUFFER	HEVC_ASSIST_SCRATCH_7
#define HEVC_STREAM_SWAP_BUFFER2 HEVC_ASSIST_SCRATCH_8
#define HEVC_sao_mem_unit	HEVC_ASSIST_SCRATCH_9
#define HEVC_SAO_ABV		HEVC_ASSIST_SCRATCH_A
#define HEVC_sao_vb_size	HEVC_ASSIST_SCRATCH_B
#define HEVC_SAO_VB		HEVC_ASSIST_SCRATCH_C
#define HEVC_SCALELUT		HEVC_ASSIST_SCRATCH_D
#define HEVC_WAIT_FLAG		HEVC_ASSIST_SCRATCH_E
#define RPM_CMD_REG		HEVC_ASSIST_SCRATCH_F
#define LMEM_DUMP_ADR		HEVC_ASSIST_SCRATCH_F
#define DEBUG_REG1		HEVC_ASSIST_SCRATCH_G
#define HEVC_DECODE_MODE2	HEVC_ASSIST_SCRATCH_H
#define NAL_SEARCH_CTL		HEVC_ASSIST_SCRATCH_I
#define HEVC_DECODE_MODE	HEVC_ASSIST_SCRATCH_J
	#define DECODE_MODE_SINGLE 0
#define DECODE_STOP_POS		HEVC_ASSIST_SCRATCH_K
#define HEVC_AUX_ADR		HEVC_ASSIST_SCRATCH_L
#define HEVC_AUX_DATA_SIZE	HEVC_ASSIST_SCRATCH_M
#define HEVC_DECODE_SIZE	HEVC_ASSIST_SCRATCH_N

#define AMRISC_MAIN_REQ		 0x04

bool hevc_vendor_mc;
module_param(hevc_vendor_mc, bool, 0644);

/* Parse-silence watchdog grace (P3a): after every vendor parse-next
 * 4-kick, wait this long for an ISR event; if silent, log the frozen
 * register state and re-kick (doorbell+4), max 5 times. 0 = disabled.
 */
static int hevc_pswd_ms = 100;
module_param(hevc_pswd_ms, int, 0644);
MODULE_PARM_DESC(hevc_pswd_ms, "parse-silence watchdog grace in ms (0 = off)");

/* P8a reactive decode-done (vendor_mc only): the vendor single-instance
 * driver NEVER sends a host 4-kick after decode-done — the MCU decodes
 * AND searches ahead autonomously, raising its own event. Wait this long
 * for that autonomous event after decode-done; on silence fall back to
 * the old host-driven parse-next kick (floor = pre-P8a behavior).
 * 0 = always kick immediately (A/B baseline with the same ko).
 */
static int hevc_p8a_swait_ms = 100;
module_param(hevc_p8a_swait_ms, int, 0644);
MODULE_PARM_DESC(hevc_p8a_swait_ms, "search-wait grace after decode-done (0 = old kick)");

/* B1 (Branch B1 pre-code, tick 92 — board-ready, gated on the P13 verdict):
 * event-driven parse-next at the P8a FALLBACK point. RE ticks 20-21 named the
 * wall spins at firmware level: the MCU hot-re-serves the CMD_FETCH parse
 * service (observed mpc 0x1dc..0x1df) and the STREAM_RD-ack handler
 * (0x3ef..0x3f1); the VLD shift-refill halt window [0x6e8,0x701] is the P4
 * lesson. A host 4-kick landing while the MCU is inside one of these windows
 * collides with the re-serve handshake (the a41f03e0 freeze class). When
 * enabled: defer the FALLBACK kick while mpc is inside a window; kick when
 * the MCU has left it (EXIT) or after hevc_b1_wait_ms of deferral (TIMEOUT =
 * current behavior, no regression). 0 = off, reduces EXACTLY to current.
 */
static int hevc_b1_mpcgate;
module_param(hevc_b1_mpcgate, int, 0644);
MODULE_PARM_DESC(hevc_b1_mpcgate, "B1: defer parse-next kick while mpc is inside the named re-serve spin windows (0=off=current)");
static int hevc_b1_wait_ms = 200;
module_param(hevc_b1_wait_ms, int, 0644);
MODULE_PARM_DESC(hevc_b1_wait_ms, "B1: max deferral past the swait deadline before the timeout kick");

/* B2: vendor BUFEMPTY GET_DATA top-up response (design §6 Branch B2).
 * Vendor stream-based mode answers 0x20/0x24 (vh265.c:9109-9145) with:
 * r = vdec_sync_input(); if (r >= 0x200) { DECODE_SIZE += r;
 * DEC_STATUS = (live==0x24 ? 0xff ACTION_DONE : 0xfd DEC_CONT); } — NO
 * decode re-command (0x5), NO AMRISC_MAIN_REQ kick (the MCU hot-polls
 * DEC_STATUS), NO WAIT_FLAG bit1 clear (that is the skip-path only).
 * Our current branch re-commands 0x5 + kick + bit1 clear — a different
 * dialect. Gate: 0 = current exactly. When on and lvl >= 0x200, respond
 * with the vendor dialect; below the vendor retry threshold fall through
 * to the old recipe (behavior floor). 0x22 SEARCH_BUFEMPTY keeps the old
 * path (vendor single-instance does not GET_DATA-answer it).
 * Deviation (documented): the ff/fd choice uses the ISR-latched st, not a
 * live re-read — our isr_body runs synchronously at the latch point, the
 * vendor re-reads asynchronously in work context.
 * Deviation (tick-95 review): our gate reads HEVC_STREAM_LEVEL (hardware
 * vififo level NOW) where the vendor gates on r = bytes vdec_sync_input
 * just moved from the ring buffer; correlated "enough data" checks, not
 * identical quantities — the below= counter measures fall-through rate.
 * Semantics (tick-95 review): the B2 branch arms NO fallback timer — the
 * ff/fd write presumes the MCU hot-polls DEC_STATUS (RE CFG model). If
 * blob_12 is instead parked awaiting a command, the answer goes
 * unconsumed and the session stalls until the harness kill: that is the
 * Branch-B2 premise FAILING LOUD (band collapse on the b2=1 arm), not a
 * hazard — do not mistake it for a new wall class. The below= counter is
 * only emitted on the next answer line, so a roll with zero answers
 * reads below=0 despite fall-throughs; the be>0/ans=0 ladder NOTE
 * covers the ambiguity.
 */
static int hevc_b2_getdata;
module_param(hevc_b2_getdata, int, 0644);
MODULE_PARM_DESC(hevc_b2_getdata, "B2: answer BUFEMPTY with vendor DECODE_SIZE top-up + ff/fd instead of decode re-command (0=off=current)");

/*
 * Branch A (design doc chunk-feed-port-design.md §6): reactive-model arms,
 * pre-coded while the P13 verdict is board-gated. Both default 0 and reduce
 * EXACTLY to the current behavior when off.
 *  hevc_a1_nokick: at the P8a FALLBACK deadline, grant up to N extra
 *      search-wait windows before falling back to the old host 4-kick
 *      (bounded version of "strip the kick entirely", behavior floor kept).
 *  hevc_a2_search: answer the vendor 0x9 NAL_SEARCH_DONE event with the
 *      parse_type selected from CUR_NAL_UNIT_TYPE = SCRATCH_J per
 *      vh265.c:7604-7778 (VPS->1 SPS->2 PPS->3 slice 0..21->4 else f0),
 *      and absorb param-set parse answers instead of running them through
 *      the slice decode tail. Without this, 0x9 falls into the vendor-NAL
 *      dialect remap and gets answered with a DECODE command on a stale
 *      RPM — the exact misroute A2 exists to fix.
 * ISR-path only: if the armed blob delivers 0x9 as a level without an
 * mbox1 pulse, no a2 line appears and the P13/A-ladder verdict says so.
 */
static int hevc_a1_nokick;
module_param(hevc_a1_nokick, int, 0644);
MODULE_PARM_DESC(hevc_a1_nokick, "A1: bounded no-kick search-wait extensions at P8a FALLBACK (0=off=current)");
static int hevc_a2_search;
module_param(hevc_a2_search, int, 0644);
MODULE_PARM_DESC(hevc_a2_search, "A2: vendor-style 0x9 SEARCH_DONE parse response via CUR_NAL_UNIT_TYPE (0=off=current)");

/* P9: parked-ack freshness via rd-advance. A level answer (no mbox pulse)
 * leaves ev_seq frozen, so parked_gen cannot tell a NEW answer to the
 * latest parse-next kick from the SAME stuck level still sitting there.
 * The discriminator is rd: a real new parse advanced it; the a41f03e0
 * stuck level did not. 0 = old ev_seq-only rule (A/B baseline).
 */
static int hevc_p9_rd;
module_param(hevc_p9_rd, int, 0644);
MODULE_PARM_DESC(hevc_p9_rd, "accept parked level ack when rd advanced since last ack (0=off)");

/* P7 experiment: at the parked HALT/STARVE re-arm point, replay the
 * vendor vh265_hw_ctx_restore SHIFT_BYTE_COUNT rebaseline (align the
 * shift-engine byte counter to the current rd position in the ring)
 * before the watermark top-up + decode command.  The pair
 * DECODE_SIZE + SHIFT_BYTE_COUNT is the vendor parse-start discipline;
 * mainline only ever tops up DECODE_SIZE.
 */
static bool hevc_p7_rebase;
module_param(hevc_p7_rebase, bool, 0644);
MODULE_PARM_DESC(hevc_p7_rebase, "P7: rebaseline SHIFT_BYTE_COUNT to rd at the parked STARVE re-arm");

/* P4/P5 bisect gates (tick 61): the live-vs-flash regression (deterministic
 * vdone=195 dpb=0 hollow storm on every 5dd42fea-era roll, healthy 31/150 on
 * the flash 9b80a8bc) points at the two UNGATED parked-side mechanisms.
 * P4's mpc window [0x6e8,0x701] is the VLD shift-refill loop the MCU
 * transits during HEALTHY bit consumption (tick-46 firmware map), so a pswd
 * timeout landing on a transit fires a false STARVE decode-cmd + pending
 * takeover mid-parse (confirmed tick 70: p4only arm storms, ctrl healthy).
 */
/* P4 default OFF (tick 70 bisect verdict): the pswd timeout (100 ms grace <
 * ~130 ms/frame) lands on the VLD shift-refill transit the MCU makes during
 * healthy bit consumption -> FALSE STARVE decode-cmd + pending takeover
 * mid-parse = the outputs=0/vdone=195/dpb=0 storm (p4only arm, boot
 * 532e860b, starve=278). The halt-window class it was written for (tick 27)
 * has not recurred since tick 27.
 */
static int hevc_p4_starve = 0;
module_param(hevc_p4_starve, int, 0644);
MODULE_PARM_DESC(hevc_p4_starve, "P4: STARVE recipe at parked HALT window (0=plain re-kick, default)");

static int hevc_p5_nib6 = 1;
module_param(hevc_p5_nib6, int, 0644);
MODULE_PARM_DESC(hevc_p5_nib6, "P5: accept nibble-6 in parked gate (0=nibble-4 only)");
/* H7 (RE-loop R3-G-A): reject the stale nibble-4 parse-ack at the
 * vendor-done gate and re-command the decode instead. Default 0 =
 * current behavior (A/B-safe).
 */
static int hevc_h7_nib4;
module_param(hevc_h7_nib4, int, 0644);
MODULE_PARM_DESC(hevc_h7_nib4, "H7: nibble-4+st=05 at vendor-done -> decode re-kick (max 5), not hollow done");

/* H8 (RE-loop R3-G-C): trace-only DEC_STATUS histogram at the three
 * event-consumption sites — hardirq ISR latch, parked-gate check, and
 * the decode-pending vendor-done poll gate. The mcu stages echoes
 * 0xa/0xe (NAL_DECODE_DONE, fw seg 0xc92 proof) which our paths
 * coerce into the parse route; the histogram shows whether those
 * values are PRESENT at the wall before any routing change is made.
 * Param = dump cadence (print after every N notes); 0 = off (default,
 * zero behavior change — pure observation).
 */
static int hevc_h8_hist;
module_param(hevc_h8_hist, int, 0644);
MODULE_PARM_DESC(hevc_h8_hist, "H8: trace-only st histogram, dump every N notes (0=off)");

#define HEVC_H8_SITES 3
static const char *const hevc_h8_names[HEVC_H8_SITES] = {"isr", "park", "vdone"};
static u32 hevc_h8_st[HEVC_H8_SITES][256];
static u32 hevc_h8_n[HEVC_H8_SITES];
static u32 hevc_h8_total;

static void hevc_h8_dump(struct device *dev)
{
	char buf[200];
	int s, i, len;

	for (s = 0; s < HEVC_H8_SITES; s++) {
		len = 0;
		for (i = 0; i < 256 && len < (int)sizeof(buf) - 8; i++) {
			if (!hevc_h8_st[s][i])
				continue;
			len += scnprintf(buf + len, sizeof(buf) - len,
					 " %02x:%u", i, hevc_h8_st[s][i]);
		}
		if (i < 256 && len < (int)sizeof(buf) - 8)
			scnprintf(buf + len, sizeof(buf) - len, " ...");
		dev_info(dev, "hevc-h8: %s n=%u st:%s\n",
			 hevc_h8_names[s], hevc_h8_n[s], len ? buf : " -");
	}
}

static void hevc_h8_note(struct device *dev, int site, u32 st)
{
	if (!hevc_h8_hist)
		return;
	hevc_h8_st[site][st & 0xff]++;
	hevc_h8_n[site]++;
	if (++hevc_h8_total % (u32)hevc_h8_hist == 0)
		hevc_h8_dump(dev);
}

/* P10: one-shot vendor hevc_recover()-style parser+MCU reset at parked
 * parse-silence exhaustion (vh265.c:7072). The vendor's own answer to a
 * stuck MCU (DEC_STATUS echo unchanged ~2 s): halt the MCU WITHOUT a
 * uCode reload (the vendor's loadmc call is commented out inside
 * hevc_recover), pulse DOS_SW_RESET3, re-init the parser engine, reseed
 * stream regs at the live rd, boot, re-kick. Distinct from the T12-T14
 * stop/loadmc/start regressions: no loadmc, and parked-side context
 * (after re-kicks are proven useless), not the recheck storm.
 * One-shot per session — the vendor guards repeats too.
 */
static int hevc_p10_recover;
module_param(hevc_p10_recover, int, 0644);
MODULE_PARM_DESC(hevc_p10_recover, "P10: one-shot vendor-style parser reset at parked pswd exhaustion (0=off)");
static int hevc_p11_fetch;
module_param(hevc_p11_fetch, int, 0644);
MODULE_PARM_DESC(hevc_p11_fetch, "P11: one-shot PARSER_CMD_FETCH OR-value pulse at parked pswd exhaustion (0=off; e.g. 1 or 32768)");

/*
 * H11 (RE-ROADMAP R7): the vendor mcu NEVER writes SCRATCH_F (0 write sites
 * in both blob disasms), so the vendor-mode strobe wait+ack and the RPM
 * FIFO drain are dead spins: every event burns the full 50000-iter strobe
 * poll (~150 ms) and each fetch_rpm up to 2x3000 FIFO timeouts.
 * 1 = skip both blocks (A/B against the same ko; read per event, so a
 * sysfs write retunes between jobs with no reload).
 */
static int hevc_h11_skip;
module_param(hevc_h11_skip, int, 0644);
MODULE_PARM_DESC(hevc_h11_skip, "H11: skip SCRATCH_F strobe wait + RPM FIFO drain in vendor mode (0=off=current)");
static int hevc_p12_pfifo;
module_param(hevc_p12_pfifo, int, 0644);
MODULE_PARM_DESC(hevc_p12_pfifo, "P12: one-shot esparser PFIFO reset+refetch at parked pswd exhaustion, no SW_RESET3 (0=off)");
/*
 * H10 (RE-ROADMAP R4/R6): vendor steady state is WAIT_FLAG(SCRATCH_E)=0x3
 * from the first accepted slice until EOS/recover — bit1 is cleared ONLY on
 * skip paths (zero-dims guard, bufmgr-skip, recover tail), never on the
 * parse-next or decode commands. Our port clears bit1 at every host-driven
 * parse-next, so the mcu (which snapshots SCRATCH_E during decode-service,
 * blob_12 fw sites 0x7c6/0xf2d per R6) samples 1 where vendor samples 3 —
 * i.e. we signal "skip" in the one phase the vendor never does.
 * 1 = keep bit1 sticky in vendor mode: drop the clear at
 * codec_hevc_parse_next_kick and at the ff-ladder 4-kick rung (recheck<20);
 * ACTION_DONE/skip/recover rungs keep clearing (vendor-faithful).
 * Read per site, so a sysfs write retunes between jobs (A/B-safe, 0=current).
 */
static int hevc_h10_sticky;
module_param(hevc_h10_sticky, int, 0644);
MODULE_PARM_DESC(hevc_h10_sticky, "H10: keep WAIT_FLAG bit1 sticky on vendor-mode parse-next rungs (0=off=current)");

/*
 * P13 (tick 85): vendor session-start & search-arm alignment.
 * The vendor arms the NAL search engine ONCE per session (DEC_STATUS=0xff
 * at run(), vh265.c:9555) with NAL_SEARCH_CTL=0xc (auto-parse + skip-until
 * first-I-slice, hevc_dos_init :7182), then DISARMS the skip engine with
 * 0x2 once the first full picture is validated (:7741). Our hybrid does
 * none of the three (preroll 5-kick, CTL stays 0x4) — so P8a's
 * AUTONOMOUS=0 verdict was measured on an engine that was never armed
 * vendor-style (docs/p13-session-start-delta.md).
 * Bitmask, read per site (A/B-safe, 0 = current behavior exactly):
 *  bit0 (P13a): session start vendor-style — NAL_SEARCH_CTL=0xc at start
 *               + preroll first-kick becomes 0xff search-arm.
 *  bit1 (P13b): disarm skip engine (CTL=0x2) once per session at the
 *               first accepted slice-type parse-done.
 *  bit2 (P13c): reserved — the reactive P8a wait is already live in the
 *               ladder config (p8a=100); AUTONOMOUS is the discriminator
 *               on any p13 arm without extra code.
 */
static int hevc_p13_search;
module_param(hevc_p13_search, int, 0644);
MODULE_PARM_DESC(hevc_p13_search, "P13: bit0=vendor search-arm (CTL 0xc + preroll 0xff), bit1=skip-engine disarm 0x2 at first slice (0=off=current)");
MODULE_PARM_DESC(hevc_vendor_mc, "Use the 2021 vendor gxl_hevc.bin uCode + its protocol (MBOX0 wake, DECODE_SIZE watermark)");

/*
 * hevc_vendor_sm: vendor DEC_STATUS state-machine discipline (skeleton).
 * When on, the per-picture command cycle is mirrored as an explicit
 * state machine with the vendor's wait discipline: every DEC_STATUS
 * command site is tracked (commands must PAIR with the AMRISC_MAIN_REQ
 * kick — vendor vh265.c discipline), and at the work-context arbiter
 * the host performs a BOUNDED wait for the MCU to consume the command
 * (DEC_STATUS echo changes; vendor stop-path pattern vh265.c:7813).
 * The wait is VERIFY-ONLY: it never gates or re-orders a kick (state-
 * aware kick gating always regressed — P8a swarm verdict); it measures
 * and logs stuck echoes so the port can be compared against the vendor
 * protocol step-for-step. Default off == current behavior, untouched.
 */
bool hevc_vendor_sm;
static int hevc_sm_recover_max = 5;
module_param(hevc_sm_recover_max, int, 0644);
MODULE_PARM_DESC(hevc_sm_recover_max, "SM full-recover budget per session (default 5; raise on boards with early deterministic walls)");
module_param(hevc_vendor_sm, bool, 0644);
MODULE_PARM_DESC(hevc_vendor_sm, "Vendor DEC_STATUS state-machine discipline: track per-picture command cycle + bounded wait-for-consume checkpoints (0=off=current behavior)");

static int hevc_sm_wait_ms = 50;
module_param(hevc_sm_wait_ms, int, 0644);
MODULE_PARM_DESC(hevc_sm_wait_ms, "vendor_sm: max ms a wait-for-consume checkpoint polls DEC_STATUS (work context only)");

static void codec_hevc_add_decode_size(struct amvdec_session *sess, u32 n);
static void codec_hevc_config_decode_size(struct amvdec_session *sess);

/*
 * The GXL uCode sometimes exits its VLD service by writing MPSR=0 (deep
 * halt at mpc~0x6ff/0x1eb). A halted core ignores MAIN_REQ entirely —
 * only MPSR=1 restarts it. Every command kick must therefore ensure the
 * core is running before ringing the mailbox request.
 */
static void hevc_mcu_kick(struct amvdec_core *core)
{
	if (!(amvdec_read_dos(core, HEVC_MPSR) & 1)) {
		pr_info_ratelimited("hevc: MPSR deep-halt wake\n");
		amvdec_write_dos(core, HEVC_MPSR, 1);
		udelay(100);
	}
	amvdec_write_dos(core, HEVC_MCPU_INTR_REQ, AMRISC_MAIN_REQ);
}


/* HEVC Constants */
#define MAX_REF_PIC_NUM		24
#define MAX_REF_ACTIVE		16
#define MAX_TILE_COL_NUM	10
#define MAX_TILE_ROW_NUM	20
#define MAX_SLICE_NUM		800
#define INVALID_POC		0x80000000

/* HEVC Workspace layout */
#define MPRED_MV_BUF_SIZE 0x120000

#define IPP_SIZE	0x4000
#define SAO_ABV_SIZE	0x30000
#define SAO_VB_SIZE	0x30000
#define SH_TM_RPS_SIZE	0x800
#define VPS_SIZE	0x800
#define SPS_SIZE	0x800
#define PPS_SIZE	0x2000
#define SAO_UP_SIZE	0x2800
#define SWAP_BUF_SIZE	0x800
#define SWAP_BUF2_SIZE	0x800
#define SCALELUT_SIZE	0x8000
#define DBLK_PARA_SIZE	0x20000
#define DBLK_DATA_SIZE	0x80000
#define DBLK_DATA2_SIZE	0x80000
#define MMU_VBH_SIZE	0x5000
#define MPRED_ABV_SIZE	0x8000
#define MPRED_MV_SIZE	(MPRED_MV_BUF_SIZE * MAX_REF_PIC_NUM)
#define RPM_BUF_SIZE	0x100
#define LMEM_SIZE	0xA00

#define IPP_OFFSET       0x00
#define SAO_ABV_OFFSET   (IPP_OFFSET + IPP_SIZE)
#define SAO_VB_OFFSET    (SAO_ABV_OFFSET + SAO_ABV_SIZE)
#define SH_TM_RPS_OFFSET (SAO_VB_OFFSET + SAO_VB_SIZE)
#define VPS_OFFSET       (SH_TM_RPS_OFFSET + SH_TM_RPS_SIZE)
#define SPS_OFFSET       (VPS_OFFSET + VPS_SIZE)
#define PPS_OFFSET       (SPS_OFFSET + SPS_SIZE)
#define SAO_UP_OFFSET    (PPS_OFFSET + PPS_SIZE)
#define SWAP_BUF_OFFSET  (SAO_UP_OFFSET + SAO_UP_SIZE)
#define SWAP_BUF2_OFFSET (SWAP_BUF_OFFSET + SWAP_BUF_SIZE)
#define SCALELUT_OFFSET  (SWAP_BUF2_OFFSET + SWAP_BUF2_SIZE)
#define DBLK_PARA_OFFSET (SCALELUT_OFFSET + SCALELUT_SIZE)
#define DBLK_DATA_OFFSET (DBLK_PARA_OFFSET + DBLK_PARA_SIZE)
#define DBLK_DATA2_OFFSET (DBLK_DATA_OFFSET + DBLK_DATA_SIZE)
#define MMU_VBH_OFFSET   (DBLK_DATA2_OFFSET + DBLK_DATA2_SIZE)
#define MPRED_ABV_OFFSET (MMU_VBH_OFFSET + MMU_VBH_SIZE)
#define MPRED_MV_OFFSET  (MPRED_ABV_OFFSET + MPRED_ABV_SIZE)
#define RPM_OFFSET       ALIGN(MPRED_MV_OFFSET + MPRED_MV_SIZE, 0x100)
#define LMEM_OFFSET      (RPM_OFFSET + RPM_BUF_SIZE)

/* ISR decode status */
#define HEVC_DEC_IDLE                        0x0
#define HEVC_NAL_UNIT_VPS                    0x1
#define HEVC_NAL_UNIT_SPS                    0x2
#define HEVC_NAL_UNIT_PPS                    0x3
#define HEVC_NAL_UNIT_CODED_SLICE_SEGMENT    0x4
#define HEVC_CODED_SLICE_SEGMENT_DAT         0x5
#define HEVC_SLICE_DECODING                  0x6
#define HEVC_NAL_UNIT_SEI                    0x7
#define HEVC_SLICE_SEGMENT_DONE              0x8
#define HEVC_NAL_SEARCH_DONE                 0x9
#define HEVC_DISCARD_NAL                     0xf0	/* vendor vh265.c:603 */
#define HEVC_DECPIC_DATA_DONE                0xa
#define HEVC_DECPIC_DATA_ERROR               0xb
#define HEVC_SEI_DAT                         0xc
#define HEVC_SEI_DAT_DONE                    0xd

/* RPM misc_flag0 */
#define PCM_LOOP_FILTER_DISABLED_FLAG_BIT		0
#define PCM_ENABLE_FLAG_BIT				1
#define LOOP_FILER_ACROSS_TILES_ENABLED_FLAG_BIT	2
#define PPS_LOOP_FILTER_ACROSS_SLICES_ENABLED_FLAG_BIT	3
#define DEBLOCKING_FILTER_OVERRIDE_ENABLED_FLAG_BIT	4
#define PPS_DEBLOCKING_FILTER_DISABLED_FLAG_BIT		5
#define DEBLOCKING_FILTER_OVERRIDE_FLAG_BIT		6
#define SLICE_DEBLOCKING_FILTER_DISABLED_FLAG_BIT	7
#define SLICE_SAO_LUMA_FLAG_BIT				8
#define SLICE_SAO_CHROMA_FLAG_BIT			9
#define SLICE_LOOP_FILTER_ACROSS_SLICES_ENABLED_FLAG_BIT 10

/* Constants for HEVC_MPRED_CTRL1 */
#define AMVP_MAX_NUM_CANDS_MEM	3
#define AMVP_MAX_NUM_CANDS	2
#define NUM_CHROMA_MODE		5
#define DM_CHROMA_IDX		36

/* Buffer sizes */
#define SIZE_WORKSPACE ALIGN(LMEM_OFFSET + LMEM_SIZE, 64 * SZ_1K)
#define SIZE_AUX (SZ_1K * 16)
#define SIZE_FRAME_MMU (0x1200 * 4)
#define RPM_SIZE 0x80
#define RPS_USED_BIT 14

/* Data received from the HW in this form, do not rearrange */
union rpm_param {
	struct {
		u16 data[RPM_SIZE];
	} l;
	struct {
		u16 CUR_RPS[MAX_REF_ACTIVE];
		u16 num_ref_idx_l0_active;
		u16 num_ref_idx_l1_active;
		u16 slice_type;
		u16 slice_temporal_mvp_enable_flag;
		u16 dependent_slice_segment_flag;
		u16 slice_segment_address;
		u16 num_title_rows_minus1;
		u16 pic_width_in_luma_samples;
		u16 pic_height_in_luma_samples;
		u16 log2_min_coding_block_size_minus3;
		u16 log2_diff_max_min_coding_block_size;
		u16 log2_max_pic_order_cnt_lsb_minus4;
		u16 POClsb;
		u16 collocated_from_l0_flag;
		u16 collocated_ref_idx;
		u16 log2_parallel_merge_level;
		u16 five_minus_max_num_merge_cand;
		u16 sps_num_reorder_pics_0;
		u16 modification_flag;
		u16 tiles_flags;
		u16 num_tile_columns_minus1;
		u16 num_tile_rows_minus1;
		u16 tile_width[8];
		u16 tile_height[8];
		u16 misc_flag0;
		u16 pps_beta_offset_div2;
		u16 pps_tc_offset_div2;
		u16 slice_beta_offset_div2;
		u16 slice_tc_offset_div2;
		u16 pps_cb_qp_offset;
		u16 pps_cr_qp_offset;
		u16 first_slice_segment_in_pic_flag;
		u16 m_temporalId;
		u16 m_nalUnitType;
		u16 vui_num_units_in_tick_hi;
		u16 vui_num_units_in_tick_lo;
		u16 vui_time_scale_hi;
		u16 vui_time_scale_lo;
		u16 bit_depth;
		u16 profile_etc;
		u16 sei_frame_field_info;
		u16 video_signal_type;
		u16 modification_list[0x20];
		u16 conformance_window_flag;
		u16 conf_win_left_offset;
		u16 conf_win_right_offset;
		u16 conf_win_top_offset;
		u16 conf_win_bottom_offset;
		u16 chroma_format_idc;
		u16 color_description;
		u16 aspect_ratio_idc;
		u16 sar_width;
		u16 sar_height;
	} p;
};

enum nal_unit_type {
	NAL_UNIT_CODED_SLICE_BLA	= 16,
	NAL_UNIT_CODED_SLICE_BLANT	= 17,
	NAL_UNIT_CODED_SLICE_BLA_N_LP	= 18,
	NAL_UNIT_CODED_SLICE_IDR	= 19,
	NAL_UNIT_CODED_SLICE_IDR_N_LP	= 20,
};

enum slice_type {
	B_SLICE = 0,
	P_SLICE = 1,
	I_SLICE = 2,
};

/* A frame being decoded */
struct hevc_frame {
	struct list_head list;
	struct vb2_v4l2_buffer *vbuf;
	u32 offset;
	u32 poc;
	u32 create_gen;		/* port13: pic_gen at creation (rollback marker) */

	int referenced;
	int show;
	int output_mark;	/* vendor PIC output_mark: set on prepare,
				 * cleared on real output or explicit drop.
				 * A frame may NEVER be freed while set,
				 * no matter what the RPS says — early-B
				 * pictures lose their refs before display
				 * otherwise (deterministic wall @24).
				 */
	int unrefer_gen;	/* pic_gen when update_referenced last cleared
				 * referenced; -1 while referenced. Freed only
				 * one full picture later (vendor frees lazily;
				 * eager free drops refs a later-decoded pic
				 * in the same GOP still needs).
				 */
	u32 num_reorder_pic;

	u32 cur_slice_idx;
	u32 cur_slice_type;

	/* 2 lists (L0/L1) ; 800 slices ; 16 refs */
	u32 ref_poc_list[2][MAX_SLICE_NUM][MAX_REF_ACTIVE];
	u32 ref_num[2];
};

/* ---------------------------------------------------------------------
 * hevc_vendor_sm: per-picture vendor DEC_STATUS state-machine skeleton.
 *
 * Mirrors the vendor mc command discipline (vh265.c):
 *   1. host writes DEC_STATUS=<command>  (0x4 parse-next, 0x5 decode,
 *      0xff ACTION_DONE, 0xfd DEC_CONT, parse_type answer to SEARCH_DONE)
 *   2. host PAIRS it with the AMRISC_MAIN_REQ kick (hevc_mcu_kick)
 *   3. MCU CONSUMES the command by overwriting DEC_STATUS with its
 *      response; the host may wait for that transition (bounded) —
 *      vendor stop-path pattern vh265.c:7813
 *   4. DECODE_SIZE watermark is topped up in lockstep with every
 *      decode command (codec_hevc_config_decode_size)
 *
 * The tracker NEVER gates a kick: state-aware gating always regressed
 * (P8a). It observes the proven reactive flow, counts wait-for-consume
 * outcomes, and audits unpaired DEC_STATUS writes (the B2 ff/fd answer
 * is deliberately unpaired — the vendor mc hot-polls DEC_STATUS there).
 * All hooks are no-ops when hevc_vendor_sm=0.
 * ---------------------------------------------------------------------
 */
enum hevc_sm_state {
	HEVC_SM_IDLE = 0,
	HEVC_SM_SEARCH_ARMED,	/* 0x4-kick out; awaiting NAL/search event */
	HEVC_SM_NAL_SEEN,	/* MCU raised a search/parse event */
	HEVC_SM_PARSE_ARMED,	/* parse_type command out; awaiting RPM */
	HEVC_SM_DECODE_ARMED,	/* 0x5-kick out; awaiting decode-done */
	HEVC_SM_WAIT_DATA,	/* BUFEMPTY: awaiting DECODE_SIZE top-up */
};

struct hevc_sm {
	enum hevc_sm_state state;
	u32 cmd;			/* last DEC_STATUS command written */
	unsigned long cmd_jiffies;	/* when it was issued */
	u32 commands;		/* paired DEC_STATUS+kick sites observed */
	u32 unpaired_writes;	/* DEC_STATUS writes with no MAIN_REQ (B2 ff/fd) */
	u32 waits_ok;		/* MCU consumed the command within the deadline */
	u32 waits_timeout;	/* echo stuck past hevc_sm_wait_ms */
	u32 events;		/* MCU events routed through the SM */

	/* L3 progress-gated stall detector (vendor vh265_check_timer_func
	 * discipline: decode_timeout_val=200ms, decode_timeout_count=2,
	 * restart on LCU progress — vendor-spec.md §2).
	 */
	u32 lcu_last;		/* HEVC_PARSER_LCU_START at last sample */
	u32 lcu_stuck;		/* consecutive samples with no LCU change */
	unsigned long lcu_since; /* jiffies the current LCU value was seen */
	u32 trig_ev;		/* ev_seq of the last trigger (once/picture) */
	u32 recovers;		/* hevc_sm_recover() calls this session */
	u32 last_rescue_rd;	/* port11: STREAM_RD at last 0e rescue */
	u32 same_rd_streak;	/* port11: consecutive rescues at same rd */
	u32 last_rescue_ev;	/* port15: ev_seq at last 0e rescue */
	u32 noprog_streak;	/* port15: rescues with no parse-event progress */
	u32 last_dpb_adds;	/* port16: real-progress tracking */
	u32 last_esc_rescues;
	u32 last_anchor_rd;	/* port17: previous recovery anchor */
	u32 anchor_ratchet;	/* port17: bytes past repeated anchor */
	u32 sw_last_ev;		/* port20: silence watchdog state */
	u32 sw_last_outs;
	u32 sw_silent_ticks;
	int resync;		/* drop-and-resync-at-IDR pending */
	/* Re-anchor point: rd captured at the last SUCCESSFUL parse-done
	 * (true AU boundary). The mid-stall rd the recovery otherwise
	 * rewinds to sits inside a pseudo-start-code run (+0x200 crawl,
	 * post-recovery.md) — anchoring to the last good boundary makes
	 * the post-recovery search start on a real NAL edge.
	 */
	u32 last_good_rd;
	u8 have_good_rd;

	/* Second-stall policy (vendor spec step 6): parse-side
	 * watchdog for the resync window. After hevc_sm_recover() the
	 * chain runs with decode_pending=false, so the LCU detector
	 * above never re-arms — the observed gap is a second parser
	 * stall ~2 NALs into the resync window ending in dead air.
	 * Track the parse-done heartbeat and escalate instead.
	 */
	u32 last_parse_ev;	/* ev_seq at the last parse-done */
	unsigned long last_parse_ts; /* jiffies of the last parse-done */
	u32 parse_stuck;	/* samples with no new parse event */
	u32 reskips;		/* re-skip escalations this stall episode */
};

/* Vendor decode-timeout watchdog constants (vh265.c:159 + line 95:
 * 200 ms window, count=2 re-checks => ~400 ms of zero LCU progress).
 */
static int hevc_sm_stall_ms = 600;
module_param(hevc_sm_stall_ms, int, 0644);
MODULE_PARM_DESC(hevc_sm_stall_ms, "LCU-static stall threshold ms (default 600; merged AU1 decode runs 300-465ms)");
#define HEVC_SM_STALL_MS	hevc_sm_stall_ms
#define HEVC_SM_STALL_COUNT	2
#define HEVC_SM_RECOVER_MAX	hevc_sm_recover_max
/* Second-stall policy: hard cap on cheap NAL-skip re-skips per parse
 * stall episode (an episode runs from one parse-done to the next; the
 * escalation ladder uses at most one re-skip before the full recover,
 * this cap is the rung's outer bound).
 */
#define HEVC_SM_RESKIP_MAX	4

struct codec_hevc {
	struct mutex lock;

	/* DEC_STATUS latched in hardirq context (vendor timing) */
	u32 isr_dec_status;
	u32 isr_mb1, isr_mb0, isr_intr;

	struct amvdec_session *sess;

	/* Vendor two-phase loop: true from the decode kick (5) until the
	 * MCU reports that slice decoded; events while set are decode-done,
	 * events while clear are slice-header parse-done.
	 */
	bool decode_pending;
	int rpm_dumped;
	int zeroe_rescues;	/* search-error (0x0e) rescues this session */
	unsigned long zeroe_next_jif; /* round-3: SM-mode 0e rescue rate limit */
	struct delayed_work decode_poll;
	u32 poll_plcu;
	u32 poll_shift;
	int poll_stable;
	int starve_n;
	int ff_n;
	int wait_keyframe;
	u32 pic_gen;
	int preroll;
	struct delayed_work preroll_poll;
	struct delayed_work silence_watch;	/* port20 */
	u32 recovered_pic;
	int tail_flushed;
	int out_hold;
	int fake_n;		/* consecutive poison-RPM events */
	unsigned long out_jiffies;
	u32 last_ev_seq;
	unsigned long ev_jiffies;
	u32 poll_pc;
	int pc_stable;
	unsigned long kick_jiffies;
	u32 lcu_progress;
	u32 pic_start_rd;
	int kick_poll;
	u32 outs_done;		/* port20: capture buffers completed */
	u32 ev_seq;
	int recheck_n;
	u32 recheck_ev;
	u32 poll_count;

	/* Parse-silence watchdog (P3a): armed at each vendor parse-next
	 * 4-kick. If ev_seq does not move within hevc_pswd_ms, log the
	 * freeze state BEFORE re-kicking (doorbell+4), count outcomes.
	 */
	int psilent_armed;
	int psilent_n;		/* re-kicks issued since arming */
	u32 psilent_ev;		/* ev_seq snapshot at arming/kick */
	u32 psilent_rescued;	/* events that arrived only after re-kicks */
	u32 psilent_silent;	/* arms that went silent and stayed dead */
	u32 parked_gen;		/* ev_seq of last consumed parked ack */
	u32 parked_rd;		/* P9: STREAM_RD at last consumed parked ack */
	u32 p9_acks;		/* P9: acks accepted by the rd rule alone */
	u32 h7_rekick;		/* H7: consecutive decode re-kicks on stale 0x504 */
	u32 p7_n;		/* P7 SHIFT_BYTE_COUNT rebaselines applied */
	u32 p10_n;		/* P10 vendor-style recoveries run (max 1) */
	u32 p11_n;		/* P11 CMD_FETCH pulses run (max 1) */
	u32 p12_n;		/* P12 PFIFO resets run (max 1) */
	int p13_disarmed;	/* P13b: skip-engine CTL=0x2 disarm applied */

	/* P8a search-wait: armed at vendor decode-done instead of the
	 * host parse-next 4-kick. ev_seq moving before the deadline =
	 * AUTONOMOUS (mc chains decode->search); deadline hit = FALLBACK
	 * (old kick). Counters decide the port verdict.
	 */
	int swait_armed;
	u32 swait_ev;
	unsigned long swait_deadline;
	u32 swait_autonomous;
	u32 swait_fallback;

	/* B1 mpc-gate deferral state (session-scoped) */
	unsigned long b1_deadline;	/* 0 = not deferring */
	u32 b1_defers;			/* deferrals taken */
	u32 b1_exit_kicks;		/* kicks landed with mpc OUTSIDE */
	u32 b1_timeout_kicks;		/* kicks landed still INSIDE after wait */

	/* B2 BUFEMPTY GET_DATA response state (session-scoped) */
	u32 b2_ff;			/* 0xff ACTION_DONE answers (st==0x24) */
	u32 b2_fd;			/* 0xfd DEC_CONT answers (st==0x20) */
	u32 b2_below;			/* lvl < 0x200: fell through to old recipe */

	/* Branch A reactive arms (session-scoped) */
	u32 a1_extends;			/* A1: no-kick extensions this swait window */
	u32 a2_search9;			/* A2: 0x9 SEARCH_DONE parse responses */
	u32 a2_hdr;			/* A2: param-set parse answers absorbed */
	u32 a2_discard;			/* A2: f0 DISCARD responses (EOS/other) */

	/* Common part of the HEVC decoder */
	struct codec_hevc_common common;

	/* Buffer for the HEVC Workspace */
	void      *workspace_vaddr;
	dma_addr_t workspace_paddr;

	/* AUX buffer */
	void      *aux_vaddr;
	dma_addr_t aux_paddr;

	/* Contains many information parsed from the bitstream */
	union rpm_param rpm_param;

	/* Information computed from the RPM */
	u32 lcu_size; // Largest Coding Unit
	u32 lcu_x_num;
	u32 lcu_y_num;
	u32 lcu_total;

	/* Current Frame being handled */
	struct hevc_frame *cur_frame;
	u32 curr_poc;
	/* Collocated Reference Picture */
	struct hevc_frame *col_frame;
	u32 col_poc;

	/* All ref frames used by the HW at a given time */
	struct list_head ref_frames_list;
	u32 frames_num;

	/* Coded resolution reported by the hardware */
	u32 width, height;
	/* Resolution minus the conformance window offsets */
	u32 dst_width, dst_height;

	u32 prev_tid0_poc;
	u32 slice_segment_addr;
	u32 slice_addr;
	u32 ldc_flag;

	/* Whether we detected the bitstream as 10-bit */
	int is_10bit;

	/* port13: per-picture checkpoint (vendor backup_decode_state) */
	u32 ck_pic_gen;
	u32 ck_curr_poc;
	u32 ck_col_poc;
	u32 ck_prev_tid0_poc;
	u32 ck_slice_addr;
	u32 ck_slice_segment_addr;
	u32 ck_frames_num;
	u32 ck_valid;
	u32 ck_retry_done;
	u32 dpb_adds;		/* port16: pictures actually created */

	/* hevc_vendor_sm: vendor DEC_STATUS discipline tracker */
	struct hevc_sm sm;
};

static const char *hevc_sm_state_name(enum hevc_sm_state s)
{
	switch (s) {
	case HEVC_SM_SEARCH_ARMED: return "SEARCH_ARMED";
	case HEVC_SM_NAL_SEEN:     return "NAL_SEEN";
	case HEVC_SM_PARSE_ARMED:  return "PARSE_ARMED";
	case HEVC_SM_DECODE_ARMED: return "DECODE_ARMED";
	case HEVC_SM_WAIT_DATA:    return "WAIT_DATA";
	default:                   return "IDLE";
	}
}

/* Record a DEC_STATUS command whose MAIN_REQ pair the CALLSITE already
 * issued. Tracking only — never re-orders or gates the pair. */
static void hevc_sm_note_command(struct codec_hevc *hevc, u32 cmd,
				 enum hevc_sm_state next)
{
	if (!hevc_vendor_sm)
		return;
	hevc->sm.cmd = cmd;
	hevc->sm.cmd_jiffies = jiffies;
	hevc->sm.state = next;
	hevc->sm.commands++;
}

/* Record a deliberately UNPAIRED DEC_STATUS write (B2 ff/fd answer:
 * the vendor mc hot-polls DEC_STATUS there, no MAIN_REQ — vh265.c
 * discipline comment at the top of this file). */
static void hevc_sm_note_unpaired(struct codec_hevc *hevc, u32 cmd)
{
	if (!hevc_vendor_sm)
		return;
	hevc->sm.cmd = cmd;
	hevc->sm.unpaired_writes++;
}

/* Record an MCU event (latched DEC_STATUS) advancing the SM. */
static void hevc_sm_note_event(struct codec_hevc *hevc,
			       enum hevc_sm_state next)
{
	if (!hevc_vendor_sm)
		return;
	hevc->sm.state = next;
	hevc->sm.events++;
	if (next == HEVC_SM_NAL_SEEN && hevc->sess && hevc->sess->core) {
		hevc->sm.last_good_rd =
			amvdec_read_dos(hevc->sess->core, HEVC_STREAM_RD_PTR);
		hevc->sm.have_good_rd = 1;
	}
}

/*
 * Vendor wait-for-consume checkpoint — WORK CONTEXT ONLY (it sleeps).
 * The MCU consumes a command by overwriting DEC_STATUS with its
 * response; a stuck echo past the deadline means the command was never
 * taken (vendor vh265.c:7813 stop-path pattern, 10x20ms there).
 * Verify-only: the caller continues with the proven reactive recipe
 * regardless of the outcome. NOTE: in our GXL vendor-mc dialect the
 * decode 0x5 completion keeps the echo (INTR 0x500 is the ack), so a
 * timeout at a DECODE_ARMED checkpoint is EXPECTED protocol variance,
 * not a fault — the counters separate the two cases by state.
 */
static bool hevc_sm_wait_consumed(struct codec_hevc *hevc)
{
	struct amvdec_core *core = hevc->sess->core;
	unsigned long deadline;

	if (!hevc_vendor_sm || !hevc->sm.commands)
		return true;
	deadline = jiffies + msecs_to_jiffies(hevc_sm_wait_ms);
	for (;;) {
		if (amvdec_read_dos(core, HEVC_DEC_STATUS_REG) != hevc->sm.cmd) {
			hevc->sm.waits_ok++;
			return true;
		}
		if (time_after(jiffies, deadline))
			break;
		usleep_range(500, 1000);
	}
	hevc->sm.waits_timeout++;
	dev_info(core->dev,
		 "hevc-sm: echo STUCK cmd=%02x held %dms state=%s (ok=%u to=%u ev=%u)\n",
		 hevc->sm.cmd, hevc_sm_wait_ms,
		 hevc_sm_state_name(hevc->sm.state),
		 hevc->sm.waits_ok, hevc->sm.waits_timeout,
		 hevc->sm.events);
	return false;
}

/* Re-program every workspace-derived SCRATCH pointer. SW_RESET3 in the
 * recovery rungs wipes ALL of them; restoring only RPM/LMEM/AUX (as the
 * rungs used to) leaves SPS/VPS/PPS/RPS/SAO/SCALELUT/DBLK at 0, so every
 * post-recovery parse yields garbage (nal=0 first=1 storm) and the
 * session can never resume real progress.
 */
static void codec_hevc_restore_scratch(struct codec_hevc *hevc)
{
	struct amvdec_session *sess = hevc->sess;
	struct amvdec_core *core = sess->core;
	dma_addr_t wkaddr = hevc->workspace_paddr;

	amvdec_write_dos(core, HEVCD_IPP_LINEBUFF_BASE, wkaddr + IPP_OFFSET);
	amvdec_write_dos(core, HEVC_RPM_BUFFER, wkaddr + RPM_OFFSET);
	amvdec_write_dos(core, HEVC_SHORT_TERM_RPS, wkaddr + SH_TM_RPS_OFFSET);
	amvdec_write_dos(core, HEVC_VPS_BUFFER, wkaddr + VPS_OFFSET);
	amvdec_write_dos(core, HEVC_SPS_BUFFER, wkaddr + SPS_OFFSET);
	amvdec_write_dos(core, HEVC_PPS_BUFFER, wkaddr + PPS_OFFSET);
	amvdec_write_dos(core, HEVC_SAO_UP, wkaddr + SAO_UP_OFFSET);
	if (codec_hevc_use_mmu(core->platform->revision, sess->pixfmt_cap,
			       hevc->is_10bit)) {
		amvdec_write_dos(core, HEVC_SAO_MMU_VH0_ADDR,
				 wkaddr + MMU_VBH_OFFSET);
		amvdec_write_dos(core, HEVC_SAO_MMU_VH1_ADDR,
				 wkaddr + MMU_VBH_OFFSET + (MMU_VBH_SIZE / 2));
		if (core->platform->revision >= VDEC_REVISION_G12A)
			amvdec_write_dos(core, HEVC_ASSIST_MMU_MAP_ADDR,
					 hevc->common.mmu_map_paddr);
		else
			amvdec_write_dos(core, H265_MMU_MAP_BUFFER,
					 hevc->common.mmu_map_paddr);
	} else if (core->platform->revision < VDEC_REVISION_G12A) {
		amvdec_write_dos(core, HEVC_STREAM_SWAP_BUFFER,
				 wkaddr + SWAP_BUF_OFFSET);
		amvdec_write_dos(core, HEVC_STREAM_SWAP_BUFFER2,
				 wkaddr + SWAP_BUF2_OFFSET);
	}
	amvdec_write_dos(core, HEVC_SCALELUT, wkaddr + SCALELUT_OFFSET);
	amvdec_write_dos(core, HEVC_DBLK_CFG4, wkaddr + DBLK_PARA_OFFSET);
	amvdec_write_dos(core, HEVC_DBLK_CFG5, wkaddr + DBLK_DATA_OFFSET);
	if (core->platform->revision >= VDEC_REVISION_G12A)
		amvdec_write_dos(core, HEVC_DBLK_CFGE,
				 wkaddr + DBLK_DATA2_OFFSET);
	amvdec_write_dos(core, LMEM_DUMP_ADR, wkaddr + LMEM_OFFSET);
}

/* Deep recovery: NAL-skip past the poison AU, full uCode reboot with
 * scratch restore, search re-arm. Caller must hold hevc->lock.
 */
static void codec_hevc_deep_recover(struct codec_hevc *hevc)
{
	struct amvdec_session *sess = hevc->sess;
	struct amvdec_core *core = sess->core;

			/* skip the poison NAL forward (vendor manual
			 * search): one manual parse consumes the wedged
			 * AU so the rebooted MCU starts on fresh data
			 */
			amvdec_write_dos(core, NAL_SEARCH_CTL, 0x1);
			amvdec_write_dos(core, NAL_SEARCH_CTL,
					 (1 << 4) | 0x1);
			udelay(500);
			amvdec_write_dos(core, NAL_SEARCH_CTL, 0x4);
			/* T8: full uCode reboot at the deep rung. The
			 * stuck-rd loop (MCU re-parses the same AU,
			 * RPM reads all-zero, rd frozen) is MCU-internal
			 * state; register-level re-kicks cannot clear
			 * it and the fake parse events kept resetting
			 * the ladder so nothing deep ever ran.
			 */
			amvdec_write_dos(core, HEVC_MPSR, 0);
			udelay(200);
			codec_hevc_restore_scratch(hevc);
			amvdec_write_dos(core, HEVC_MPSR, 1);
			udelay(200);
			amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
					 HEVC_ACTION_DONE);
			hevc_mcu_kick(core);
			dev_info(core->dev, "hevc-pol: rung25 mcu reboot\n");
}

static void codec_hevc_decode_poll(struct work_struct *w);
static void hevc_sm_silence_tick(struct work_struct *w);	/* port20 */
static void hevc_sm_recover(struct codec_hevc *hevc);
static void codec_hevc_isr_body(struct amvdec_session *sess);

static u32 codec_hevc_num_pending_bufs(struct amvdec_session *sess)
{
	struct codec_hevc *hevc;
	u32 ret;

	hevc = sess->priv;
	if (!hevc)
		return 0;

	mutex_lock(&hevc->lock);
	ret = hevc->frames_num;
	mutex_unlock(&hevc->lock);

	return ret;
}

/* Update the L0 and L1 reference lists for a given frame */
static void codec_hevc_update_frame_refs(struct amvdec_session *sess,
					 struct hevc_frame *frame)
{
	struct codec_hevc *hevc = sess->priv;
	union rpm_param *params = &hevc->rpm_param;
	int num_ref_idx_l0_active =
		(params->p.num_ref_idx_l0_active > MAX_REF_ACTIVE) ?
		MAX_REF_ACTIVE : params->p.num_ref_idx_l0_active;
	int num_ref_idx_l1_active =
		(params->p.num_ref_idx_l1_active > MAX_REF_ACTIVE) ?
		MAX_REF_ACTIVE : params->p.num_ref_idx_l1_active;
	int ref_picset0[MAX_REF_ACTIVE] = { 0 };
	int ref_picset1[MAX_REF_ACTIVE] = { 0 };
	u16 *mod_list = params->p.modification_list;
	int num_neg = 0;
	int num_pos = 0;
	int total_num;
	int i;

	for (i = 0; i < MAX_REF_ACTIVE; i++) {
		frame->ref_poc_list[0][frame->cur_slice_idx][i] = 0;
		frame->ref_poc_list[1][frame->cur_slice_idx][i] = 0;
	}

	for (i = 0; i < MAX_REF_ACTIVE; i++) {
		u16 cur_rps = params->p.CUR_RPS[i];
		int delt = cur_rps & ((1 << (RPS_USED_BIT - 1)) - 1);

		if (cur_rps & 0x8000)
			break;

		if (!((cur_rps >> RPS_USED_BIT) & 1))
			continue;

		if ((cur_rps >> (RPS_USED_BIT - 1)) & 1) {
			ref_picset0[num_neg] =
			       frame->poc - ((1 << (RPS_USED_BIT - 1)) - delt);
			num_neg++;
		} else {
			ref_picset1[num_pos] = frame->poc + delt;
			num_pos++;
		}
	}

	total_num = num_neg + num_pos;

	if (total_num <= 0)
		goto end;

	for (i = 0; i < num_ref_idx_l0_active; i++) {
		int cidx;
		if (params->p.modification_flag & 0x1)
			cidx = mod_list[i];
		else
			cidx = i % total_num;

		frame->ref_poc_list[0][frame->cur_slice_idx][i] =
			cidx >= num_neg ? ref_picset1[cidx - num_neg] :
			ref_picset0[cidx];
	}

	if (params->p.slice_type != B_SLICE)
		goto end;

	if (params->p.modification_flag & 0x2) {
		for (i = 0; i < num_ref_idx_l1_active; i++) {
			int cidx;
			if (params->p.modification_flag & 0x1)
				cidx = mod_list[num_ref_idx_l0_active + i];
			else
				cidx = mod_list[i];

			frame->ref_poc_list[1][frame->cur_slice_idx][i] =
				(cidx >= num_pos) ? ref_picset0[cidx - num_pos]
				: ref_picset1[cidx];
		}
	} else {
		for (i = 0; i < num_ref_idx_l1_active; i++) {
			int cidx = i % total_num;
			frame->ref_poc_list[1][frame->cur_slice_idx][i] =
				cidx >= num_pos ? ref_picset0[cidx - num_pos] :
				ref_picset1[cidx];
		}
	}

end:
	frame->ref_num[0] = num_ref_idx_l0_active;
	frame->ref_num[1] = num_ref_idx_l1_active;

	dev_dbg(sess->core->dev,
		"Frame %u; slice %u; slice_type %u; num_l0 %u; num_l1 %u\n",
		frame->poc, frame->cur_slice_idx, params->p.slice_type,
		frame->ref_num[0], frame->ref_num[1]);
}

static void codec_hevc_update_ldc_flag(struct codec_hevc *hevc)
{
	struct hevc_frame *frame = hevc->cur_frame;
	u32 slice_type = frame->cur_slice_type;
	u32 slice_idx = frame->cur_slice_idx;
	int i;

	hevc->ldc_flag = 0;

	if (slice_type == I_SLICE)
		return;

	hevc->ldc_flag = 1;
	for (i = 0; (i < frame->ref_num[0]) && hevc->ldc_flag; i++) {
		if (frame->ref_poc_list[0][slice_idx][i] > frame->poc) {
			hevc->ldc_flag = 0;
			break;
		}
	}

	if (slice_type == P_SLICE)
		return;

	for (i = 0; (i < frame->ref_num[1]) && hevc->ldc_flag; i++) {
		if (frame->ref_poc_list[1][slice_idx][i] > frame->poc) {
			hevc->ldc_flag = 0;
			break;
		}
	}
}

/* Tag "old" frames that are no longer referenced */
static void codec_hevc_update_referenced(struct codec_hevc *hevc)
{
	union rpm_param *param = &hevc->rpm_param;
	struct hevc_frame *frame;
	int i;
	u32 curr_poc = hevc->curr_poc;

	list_for_each_entry(frame, &hevc->ref_frames_list, list) {
		int is_referenced = 0;
		u32 poc_tmp;

		if (!frame->referenced)
			continue;

		for (i = 0; i < MAX_REF_ACTIVE; i++) {
			int delt;
			if (param->p.CUR_RPS[i] & 0x8000)
				break;

			delt = param->p.CUR_RPS[i] &
			       ((1 << (RPS_USED_BIT - 1)) - 1);
			if (param->p.CUR_RPS[i] & (1 << (RPS_USED_BIT - 1))) {
				poc_tmp = curr_poc -
				      ((1 << (RPS_USED_BIT - 1)) - delt);
			} else {
				poc_tmp = curr_poc + delt;
			}

			if (poc_tmp == frame->poc) {
				is_referenced = 1;
				break;
			}
		}

		if (is_referenced)
			frame->referenced = 1;
		else if (frame->referenced) {
			frame->referenced = 0;
			frame->unrefer_gen = hevc->pic_gen;
		}
	}
}

static struct hevc_frame *
codec_hevc_get_next_ready_frame(struct codec_hevc *hevc)
{
	struct hevc_frame *tmp, *ret = NULL;
	u32 poc = INT_MAX;

	list_for_each_entry(tmp, &hevc->ref_frames_list, list) {
		if ((tmp->poc < poc) && tmp->show) {
			ret = tmp;
			poc = tmp->poc;
		}
	}

	return ret;
}

/* Try to output as many frames as possible */
static void codec_hevc_show_frames(struct amvdec_session *sess)
{
	struct hevc_frame *tmp, *n;
	struct codec_hevc *hevc = sess->priv;

	while ((tmp = codec_hevc_get_next_ready_frame(hevc))) {
		if (hevc->curr_poc && !hevc_vendor_mc &&
		   (hevc->frames_num <= tmp->num_reorder_pic)) {
			if (!hevc->out_hold) {
				hevc->out_hold = 1;
				hevc->out_jiffies = jiffies;
			} else if (time_after(jiffies,
					    hevc->out_jiffies + msecs_to_jiffies(300))) {
				/* reorder gate stalled >300ms: stream
				 * end or gap — force-output (vendor
				 * flush_output semantics)
				 */
				dev_info(sess->core->dev,
					 "hevc-out: inactivity flush poc=%u n=%u\n",
					 tmp->poc, hevc->frames_num);
				hevc->out_hold = 0;
			} else {
				break;
			}
		}

		dev_dbg(sess->core->dev, "DONE frame poc %u; vbuf %u\n",
			tmp->poc, tmp->vbuf->vb2_buf.index);
		amvdec_dst_buf_done_offset(sess, tmp->vbuf, tmp->offset,
					   V4L2_FIELD_NONE, false);

		tmp->show = 0;
		tmp->output_mark = 0;
		hevc->frames_num--;
		hevc->out_hold = 0;
		hevc->out_jiffies = 0;
	}

	/* clean output frame buffer */
	list_for_each_entry_safe(tmp, n, &hevc->ref_frames_list, list) {
		if (tmp->referenced || tmp->show || tmp->output_mark)
			continue;
		/* grace: keep one extra picture; a later-decoded pic in
		 * decode order may still list this poc in its RPS
		 */
		if ((int)hevc->pic_gen - tmp->unrefer_gen <= 1)
			continue;

		dev_info(sess->core->dev, "DPB: -poc %u (n=%u)\n",
			 tmp->poc, hevc->frames_num);
		list_del(&tmp->list);
		kfree(tmp);
	}
}

static int
codec_hevc_setup_workspace(struct amvdec_session *sess,
			   struct codec_hevc *hevc)
{
	struct amvdec_core *core = sess->core;
	u32 revision = core->platform->revision;
	dma_addr_t wkaddr;

	/* Allocate some memory for the HEVC decoder's state */
	hevc->workspace_vaddr = dma_alloc_coherent(core->dev, SIZE_WORKSPACE,
						   &wkaddr, GFP_KERNEL);
	if (!hevc->workspace_vaddr)
		return -ENOMEM;

	hevc->workspace_paddr = wkaddr;

	amvdec_write_dos(core, HEVCD_IPP_LINEBUFF_BASE, wkaddr + IPP_OFFSET);
	amvdec_write_dos(core, HEVC_RPM_BUFFER, wkaddr + RPM_OFFSET);
	amvdec_write_dos(core, HEVC_SHORT_TERM_RPS, wkaddr + SH_TM_RPS_OFFSET);
	amvdec_write_dos(core, HEVC_VPS_BUFFER, wkaddr + VPS_OFFSET);
	amvdec_write_dos(core, HEVC_SPS_BUFFER, wkaddr + SPS_OFFSET);
	amvdec_write_dos(core, HEVC_PPS_BUFFER, wkaddr + PPS_OFFSET);
	amvdec_write_dos(core, HEVC_SAO_UP, wkaddr + SAO_UP_OFFSET);

	if (codec_hevc_use_mmu(revision, sess->pixfmt_cap, hevc->is_10bit)) {
		amvdec_write_dos(core, HEVC_SAO_MMU_VH0_ADDR,
				 wkaddr + MMU_VBH_OFFSET);
		amvdec_write_dos(core, HEVC_SAO_MMU_VH1_ADDR,
				 wkaddr + MMU_VBH_OFFSET + (MMU_VBH_SIZE / 2));

		if (revision >= VDEC_REVISION_G12A)
			amvdec_write_dos(core, HEVC_ASSIST_MMU_MAP_ADDR,
					 hevc->common.mmu_map_paddr);
		else
			amvdec_write_dos(core, H265_MMU_MAP_BUFFER,
					 hevc->common.mmu_map_paddr);
	} else if (revision < VDEC_REVISION_G12A) {
		amvdec_write_dos(core, HEVC_STREAM_SWAP_BUFFER,
				 wkaddr + SWAP_BUF_OFFSET);
		amvdec_write_dos(core, HEVC_STREAM_SWAP_BUFFER2,
				 wkaddr + SWAP_BUF2_OFFSET);
	}

	amvdec_write_dos(core, HEVC_SCALELUT, wkaddr + SCALELUT_OFFSET);
	amvdec_write_dos(core, HEVC_DBLK_CFG4, wkaddr + DBLK_PARA_OFFSET);
	amvdec_write_dos(core, HEVC_DBLK_CFG5, wkaddr + DBLK_DATA_OFFSET);
	if (revision >= VDEC_REVISION_G12A)
		amvdec_write_dos(core, HEVC_DBLK_CFGE,
				 wkaddr + DBLK_DATA2_OFFSET);

	amvdec_write_dos(core, LMEM_DUMP_ADR, wkaddr + LMEM_OFFSET);

	return 0;
}

/* Preroll watchdog: doorbell + parse-kick until the first MCU event.
 * Register-only (no locks beyond hevc->lock), safe with empty queues.
 */
static void codec_hevc_preroll_poll(struct work_struct *w)
{
	struct codec_hevc *hevc =
		container_of(w, struct codec_hevc, preroll_poll.work);
	struct amvdec_session *sess = hevc->sess;
	struct amvdec_core *core = sess->core;

	if (sess->codec_dead || !hevc->preroll)
		return;

	mutex_lock(&hevc->lock);
	if (hevc->ev_seq || sess->codec_dead) {
		hevc->preroll = 0;	/* first event arrived */
		mutex_unlock(&hevc->lock);
		return;
	}
	codec_hevc_config_decode_size(sess);
	/* P13a: vendor arms the search engine with DEC_STATUS=0xff
	 * (ACTION_DONE) at run(), not a segment-dat parse command; the
	 * first event then arrives as NAL_SEARCH_DONE(0x9). Same 200 ms
	 * re-arm loop, same first-event stop condition.
	 */
	amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
			 (hevc_vendor_mc && (hevc_p13_search & 1)) ?
			 HEVC_ACTION_DONE : HEVC_CODED_SLICE_SEGMENT_DAT);
	hevc_mcu_kick(core);
	amvdec_write_dos(core, HEVC_ASSIST_MBOX0_IRQ_REG, 1);
	dev_info(core->dev, "hevc-pre: preroll kick %s lvl=%08x\n",
		 (hevc_vendor_mc && (hevc_p13_search & 1)) ? "ff-arm" : "5-kick",
		 amvdec_read_dos(core, HEVC_STREAM_LEVEL));
	mutex_unlock(&hevc->lock);
	schedule_delayed_work(&hevc->preroll_poll, msecs_to_jiffies(200));
}

static int codec_hevc_start(struct amvdec_session *sess)
{
	struct amvdec_core *core = sess->core;
	struct codec_hevc *hevc;
	u32 val;

	/* Vendor mc feed watermark starts at zero (see codec_hevc_add_decode_size) */
	amvdec_write_dos(core, HEVC_DECODE_SIZE, 0);

	int i;
	int ret;

	hevc = kzalloc(sizeof(*hevc), GFP_KERNEL);
	if (!hevc)
		return -ENOMEM;

	INIT_LIST_HEAD(&hevc->ref_frames_list);
	hevc->curr_poc = INVALID_POC;

	ret = codec_hevc_setup_workspace(sess, hevc);
	if (ret)
		goto free_hevc;

	val = BIT(0); /* stream_fetch_enable */
	if (core->platform->revision >= VDEC_REVISION_G12A)
		val |= (0xf << 25); /* arwlen_axi_max */
	amvdec_write_dos_bits(core, HEVC_STREAM_CONTROL, val);

	val = amvdec_read_dos(core, HEVC_PARSER_INT_CONTROL) & 0x03ffffff;
	val |= (3 << 29) | BIT(27) | BIT(24) | BIT(22) | BIT(7) | BIT(4) |
	       BIT(0);
	amvdec_write_dos(core, HEVC_PARSER_INT_CONTROL, val);
	amvdec_write_dos_bits(core, HEVC_SHIFT_STATUS, BIT(1) | BIT(0));
	amvdec_write_dos(core, HEVC_SHIFT_CONTROL,
			 (3 << 6) | BIT(5) | BIT(2) | BIT(0));
	amvdec_write_dos(core, HEVC_CABAC_CONTROL, 1);
	amvdec_write_dos(core, HEVC_PARSER_CORE_CONTROL, 1);
	/* vendor hevc_dos_init: this write kicks the HEVC parser engine
	 * into life; mainline omits it and the parser dies mid-stream
	 */
	amvdec_write_dos(core, HEVC_PARSER_VERSION, 0x5a5a55aa);
	amvdec_write_dos(core, HEVC_DEC_STATUS_REG, 0);

	amvdec_write_dos(core, HEVC_IQIT_SCALELUT_WR_ADDR, 0);
	for (i = 0; i < 1024; ++i)
		amvdec_write_dos(core, HEVC_IQIT_SCALELUT_DATA, 0);

	amvdec_write_dos(core, HEVC_DECODE_SIZE, 0);

	amvdec_write_dos(core, HEVC_PARSER_CMD_WRITE, BIT(16));
	for (i = 0; i < ARRAY_SIZE(vdec_hevc_parser_cmd); ++i)
		amvdec_write_dos(core, HEVC_PARSER_CMD_WRITE,
				 vdec_hevc_parser_cmd[i]);

	amvdec_write_dos(core, HEVC_PARSER_CMD_SKIP_0, PARSER_CMD_SKIP_CFG_0);
	amvdec_write_dos(core, HEVC_PARSER_CMD_SKIP_1, PARSER_CMD_SKIP_CFG_1);
	amvdec_write_dos(core, HEVC_PARSER_CMD_SKIP_2, PARSER_CMD_SKIP_CFG_2);
	amvdec_write_dos(core, HEVC_PARSER_IF_CONTROL,
			 BIT(5) | BIT(2) | BIT(0));

	amvdec_write_dos(core, HEVCD_IPP_TOP_CNTL, BIT(0));
	amvdec_write_dos(core, HEVCD_IPP_TOP_CNTL, BIT(1));

	amvdec_write_dos(core, HEVC_WAIT_FLAG, 1);

	/* clear mailbox interrupt */
	amvdec_write_dos(core, HEVC_ASSIST_MBOX1_CLR_REG, 1);
	/* route mailbox to GIC IRQ, not FIQ */
	amvdec_write_dos(core, HEVC_ASSIST_MBOX1_FIQ_SEL, 0);
	/* enable mailbox interrupt */
	amvdec_write_dos(core, HEVC_ASSIST_MBOX1_MASK, 1);
	/* disable PSCALE for hardware sharing */
	amvdec_write_dos(core, HEVC_PSCALE_CTRL, 0);
	/* Let the uCode do all the parsing.
	 * P13a: vendor hevc_dos_init uses 0xc (auto-parse + skip-policy-3
	 * "auto skip before first I slice"); mainline/hybrid uses 0x4
	 * (skip-policy-1). Vendor-native value, timing-only change.
	 */
	amvdec_write_dos(core, NAL_SEARCH_CTL,
			 (hevc_vendor_mc && (hevc_p13_search & 1)) ? 0xc : 0x4);

	amvdec_write_dos(core, DECODE_STOP_POS, 0);
	amvdec_write_dos(core, HEVC_DECODE_MODE, DECODE_MODE_SINGLE);
	amvdec_write_dos(core, HEVC_DECODE_MODE2, 0);

	/* AUX buffers */
	hevc->aux_vaddr = dma_alloc_coherent(core->dev, SIZE_AUX,
					     &hevc->aux_paddr, GFP_KERNEL);
	if (!hevc->aux_vaddr) {
		dev_err(core->dev, "Failed to request HEVC AUX\n");
		ret = -ENOMEM;
		goto free_hevc;
	}

	amvdec_write_dos(core, HEVC_AUX_ADR, hevc->aux_paddr);
	amvdec_write_dos(core, HEVC_AUX_DATA_SIZE,
			 (((SIZE_AUX) >> 4) << 16) | 0);
	mutex_init(&hevc->lock);
	hevc->sess = sess;
	hevc->decode_pending = false;
	hevc->sm.state = HEVC_SM_IDLE;	/* hevc_vendor_sm tracker */
	INIT_DELAYED_WORK(&hevc->decode_poll, codec_hevc_decode_poll);
	INIT_DELAYED_WORK(&hevc->silence_watch, hevc_sm_silence_tick);
	sess->priv = hevc;
	/* Watchdog from t=0: the preroll 5-kick can be swallowed by the
	 * idle-loop MCU and nothing re-arms (observed: frames=0 runs).
	 * A dedicated poll watches DEC_STATUS until the first event;
	 * it only doorbells + re-kicks the parse (no force_feed: the
	 * vififo may be empty and blocking feeds under hevc->lock is
	 * the AB-BA/hang class we already fixed).
	 */
	hevc->preroll = 1;
	INIT_DELAYED_WORK(&hevc->preroll_poll, codec_hevc_preroll_poll);
	schedule_delayed_work(&hevc->preroll_poll, msecs_to_jiffies(100));

	

	/* vh265_prot_init() replica — exact write list decoded from the
	 * 2021 amvdec_h265.ko (value-tracking disassembly of c84c).
	 * The architectural core: PARSER_CONTROL left permanently armed
	 * (ES_PARSER_START|ES_SEARCH) with MBOX0 unmasked — a
	 * continuously-running parser, unlike mainline's per-buffer
	 * pulse model. Applied LAST so mainline's own init cannot
	 * overwrite these.
	 */
	if (hevc_vendor_mc) {
		amvdec_write_dos(core, HEVC_ASSIST_MBOX0_CLR_REG, 1);
		amvdec_write_dos(core, HEVC_ASSIST_MBOX0_MASK, 1);
		amvdec_write_dos(core, HEVC_ASSIST_SCRATCH_M, 1);
		amvdec_write_dos(core, HEVC_ASSIST_SCRATCH_N, 0);
		amvdec_write_dos(core, HEVC_PARSER_IF_CONTROL, 0x25);
		/* PARSER_CONTROL continuous-arm omitted: conflicts with
	 * mainline's per-buffer ES_WRITE pulses (wp stalls). Vendor's
	 * ring-feed model needs it; ours doesn't. */
	}

	if (hevc_vendor_sm)
		schedule_delayed_work(&hevc->silence_watch, 5 * HZ);

return 0;

free_hevc:
	kfree(hevc);
	return ret;
}

static void codec_hevc_flush_output(struct amvdec_session *sess)
{
	struct codec_hevc *hevc = sess->priv;
	struct hevc_frame *tmp, *n;

	while ((tmp = codec_hevc_get_next_ready_frame(hevc))) {
		amvdec_dst_buf_done(sess, tmp->vbuf, V4L2_FIELD_NONE);
		hevc->outs_done++;	/* port20 */
		tmp->show = 0;
		hevc->frames_num--;
	}

	list_for_each_entry_safe(tmp, n, &hevc->ref_frames_list, list) {
		list_del(&tmp->list);
		kfree(tmp);
	}
}

static int codec_hevc_stop(struct amvdec_session *sess)
{
	struct codec_hevc *hevc = sess->priv;
	struct amvdec_core *core = sess->core;
	unsigned long owner;

	/* Declare the session dead FIRST: the ISR-thread strobe spin and
	 * the decode ladder both test sess->codec_dead, so this makes a
	 * lock holder abandon its dead spin and release hevc->lock
	 * quickly instead of forcing us into the 30 s trylock bailout.
	 */
	sess->codec_dead = 1;
	smp_mb();

	hevc->preroll = 0;
	cancel_delayed_work_sync(&hevc->preroll_poll);
	cancel_delayed_work_sync(&hevc->decode_poll);
	cancel_delayed_work_sync(&hevc->silence_watch);
	{
		int tries = 0;

		while (!mutex_trylock(&hevc->lock)) {
			owner = (unsigned long)atomic_long_read(&hevc->lock.owner) & ~7UL;
			dev_warn(core->dev, "stop: hevc->lock held by %px (%s), waiting\n",
				 (void *)owner,
				 owner ? ((struct task_struct *)owner)->comm : "none");
			if (++tries >= 30) {
				/* The holder (ISR thread mid-storm) is not
				 * making progress we can wait on. Bail out
				 * with a bounded leak (~10MB workspace)
				 * rather than hanging vb2 teardown forever:
				 * freeing while the holder may still touch
				 * it would be a use-after-free.
				 * Detach priv so vdec_stop_streaming's
				 * kfree(sess->priv) cannot free the hevc
				 * struct the holder still locks on —
				 * that UAF wedges the vdec IRQ thread and
				 * kills preroll in every later session.
				 */
				dev_err(core->dev, "stop: bailout after 30s, leaking workspace\n");
				sess->priv = NULL;
				return 0;
			}
			ssleep(1);
		}
	}
	if (hevc_vendor_sm)
		dev_info(core->dev,
			 "hevc-sm: stop state=%s cmds=%u unpaired=%u events=%u ok=%u to=%u recovers=%u resync=%d\n",
			 hevc_sm_state_name(hevc->sm.state),
			 hevc->sm.commands, hevc->sm.unpaired_writes,
			 hevc->sm.events, hevc->sm.waits_ok,
			 hevc->sm.waits_timeout, hevc->sm.recovers,
			 hevc->sm.resync);
	codec_hevc_flush_output(sess);

	if (hevc->workspace_vaddr)
		dma_free_coherent(core->dev, SIZE_WORKSPACE,
				  hevc->workspace_vaddr,
				  hevc->workspace_paddr);

	if (hevc->aux_vaddr)
		dma_free_coherent(core->dev, SIZE_AUX,
				  hevc->aux_vaddr, hevc->aux_paddr);

	codec_hevc_free_fbc_buffers(sess, &hevc->common);
	mutex_unlock(&hevc->lock);
	/* The ISR (doorbell echoes, late slice events) can re-arm
	 * decode_poll at any moment; cancel it AFTER the final unlock so
	 * a re-arm between our first cancel and unlock is also caught.
	 * Without this the work runs on the soon-freed priv: freed-mutex
	 * deadlock that wedges ISR + poll with an "invisible" holder.
	 */
	cancel_delayed_work_sync(&hevc->decode_poll);
	sess->codec_dead = 1;
	smp_mb();
	mutex_destroy(&hevc->lock);

	return 0;
}

static struct hevc_frame *
codec_hevc_get_frame_by_poc(struct codec_hevc *hevc, u32 poc)
{
	struct hevc_frame *tmp;

	list_for_each_entry(tmp, &hevc->ref_frames_list, list) {
		if (tmp->poc == poc)
			return tmp;
	}

	return NULL;
}

static struct hevc_frame *
codec_hevc_prepare_new_frame(struct amvdec_session *sess)
{
	struct amvdec_core *core = sess->core;
	struct hevc_frame *new_frame = NULL;
	struct codec_hevc *hevc = sess->priv;
	struct vb2_v4l2_buffer *vbuf;
	union rpm_param *params = &hevc->rpm_param;

	new_frame = kzalloc(sizeof(*new_frame), GFP_KERNEL);
	if (!new_frame)
		return NULL;

	vbuf = v4l2_m2m_dst_buf_remove(sess->m2m_ctx);
	if (!vbuf) {
		dev_err(sess->core->dev, "No dst buffer available\n");
		return NULL;
	}

	new_frame->vbuf = vbuf;
	new_frame->referenced = 1;
	new_frame->output_mark = 1;
	new_frame->unrefer_gen = -1;
	new_frame->show = 1;
	hevc->pic_gen++;
	new_frame->create_gen = hevc->pic_gen;
	new_frame->poc = hevc->curr_poc;
	new_frame->cur_slice_type = params->p.slice_type;
	new_frame->num_reorder_pic = params->p.sps_num_reorder_pics_0;
	new_frame->offset = amvdec_read_dos(core, HEVC_SHIFT_BYTE_COUNT);

	list_add_tail(&new_frame->list, &hevc->ref_frames_list);
	hevc->frames_num++;
	hevc->dpb_adds++;	/* port16: real-picture progress counter */
	dev_info(core->dev, "DPB: +poc %u vbuf %u reorder %u (n=%u)\n",
		 new_frame->poc, new_frame->vbuf->vb2_buf.index,
		 new_frame->num_reorder_pic, hevc->frames_num);

	return new_frame;
}

static void
codec_hevc_set_sao(struct amvdec_session *sess, struct hevc_frame *frame)
{
	struct amvdec_core *core = sess->core;
	struct codec_hevc *hevc = sess->priv;
	struct vb2_buffer *vb = &frame->vbuf->vb2_buf;
	union rpm_param *param = &hevc->rpm_param;
	u32 pic_height_cu =
		(hevc->height + hevc->lcu_size - 1) / hevc->lcu_size;
	u32 sao_mem_unit = (hevc->lcu_size == 16 ? 9 :
			   hevc->lcu_size == 32 ? 14 : 24) << 4;
	u32 sao_vb_size = (sao_mem_unit + (2 << 4)) * pic_height_cu;
	u32 misc_flag0 = param->p.misc_flag0;
	dma_addr_t buf_y_paddr;
	dma_addr_t buf_u_v_paddr;
	u32 slice_deblocking_filter_disabled_flag;
	u32 val, val_2;

	val = (amvdec_read_dos(core, HEVC_SAO_CTRL0) & ~0xf) |
	      ilog2(hevc->lcu_size);
	amvdec_write_dos(core, HEVC_SAO_CTRL0, val);

	amvdec_write_dos(core, HEVC_SAO_PIC_SIZE,
			 hevc->width | (hevc->height << 16));
	amvdec_write_dos(core, HEVC_SAO_PIC_SIZE_LCU,
			 (hevc->lcu_x_num - 1) | ((hevc->lcu_y_num - 1) << 16));

	if (codec_hevc_use_downsample(sess->pixfmt_cap, hevc->is_10bit) ||
	    codec_hevc_use_mmu(core->platform->revision, sess->pixfmt_cap,
			       hevc->is_10bit))
		buf_y_paddr =
		     hevc->common.fbc_buffer_paddr[vb->index];
	else
		buf_y_paddr =
		       vb2_dma_contig_plane_dma_addr(vb, 0);

	if (codec_hevc_use_fbc(sess->pixfmt_cap, hevc->is_10bit)) {
		val = amvdec_read_dos(core, HEVC_SAO_CTRL5) & ~0xff0000;
		amvdec_write_dos(core, HEVC_SAO_CTRL5, val);
		amvdec_write_dos(core, HEVC_CM_BODY_START_ADDR, buf_y_paddr);
	}

	if (sess->pixfmt_cap == V4L2_PIX_FMT_NV12M) {
		buf_y_paddr =
		       vb2_dma_contig_plane_dma_addr(vb, 0);
		buf_u_v_paddr =
		       vb2_dma_contig_plane_dma_addr(vb, 1);
		amvdec_write_dos(core, HEVC_SAO_Y_START_ADDR, buf_y_paddr);
		amvdec_write_dos(core, HEVC_SAO_C_START_ADDR, buf_u_v_paddr);
		amvdec_write_dos(core, HEVC_SAO_Y_WPTR, buf_y_paddr);
		amvdec_write_dos(core, HEVC_SAO_C_WPTR, buf_u_v_paddr);

		/* Vendor config_sao_hw(): per-picture SAO buffer
		 * lengths. Mainline never wrote SAO_Y/C_LENGTH, leaving
		 * the SAO engine's wrap boundary undefined -> plane
		 * overrun, AXI backpressure, probabilistic
		 * parser-core freeze (the wall).
		 */
		{
			u32 mc_uv = hevc->lcu_x_num * hevc->lcu_y_num *
				    hevc->lcu_size * hevc->lcu_size / 2;
			u32 mc_h = (mc_uv + 0xffff) >> 16;

			amvdec_write_dos(core, HEVC_SAO_Y_LENGTH,
					 (mc_h << 16) << 1);
			amvdec_write_dos(core, HEVC_SAO_C_LENGTH,
					 mc_h << 16);
		}
	}

	if (codec_hevc_use_mmu(core->platform->revision, sess->pixfmt_cap,
			       hevc->is_10bit)) {
		dma_addr_t header_adr = vb2_dma_contig_plane_dma_addr(vb, 0);
		if (codec_hevc_use_downsample(sess->pixfmt_cap, hevc->is_10bit))
			header_adr = hevc->common.mmu_header_paddr[vb->index];
		amvdec_write_dos(core, HEVC_CM_HEADER_START_ADDR, header_adr);
		/* use HEVC_CM_HEADER_START_ADDR */
		amvdec_write_dos_bits(core, HEVC_SAO_CTRL5, BIT(10));
		amvdec_write_dos_bits(core, HEVC_SAO_CTRL9, BIT(0));
	}

	amvdec_write_dos(core, HEVC_SAO_Y_LENGTH,
			 amvdec_get_output_size(sess));
	amvdec_write_dos(core, HEVC_SAO_C_LENGTH,
			 (amvdec_get_output_size(sess) / 2));

	if (frame->cur_slice_idx == 0) {
		if (core->platform->revision >= VDEC_REVISION_G12A) {
			if (core->platform->revision >= VDEC_REVISION_SM1)
				val = 0xfc << 8;
			else
				val = 0x54 << 8;

			/* enable first, compressed write */
			if (codec_hevc_use_fbc(sess->pixfmt_cap,
					       hevc->is_10bit))
				val |= BIT(8);

			/* enable second, uncompressed write */
			if (sess->pixfmt_cap == V4L2_PIX_FMT_NV12M)
				val |= BIT(9);

			/* dblk pipeline mode=1 for performance */
			if (hevc->width >= 1280)
				val |= BIT(4);

			amvdec_write_dos(core, HEVC_DBLK_CFGB, val);
			amvdec_write_dos(core, HEVC_DBLK_STS1 + 16, BIT(28));
		}

		amvdec_write_dos(core, HEVC_DBLK_CFG2,
				 hevc->width | (hevc->height << 16));

		val = 0;
		if ((misc_flag0 >> PCM_ENABLE_FLAG_BIT) & 0x1)
			val |= ((misc_flag0 >>
				 PCM_LOOP_FILTER_DISABLED_FLAG_BIT) & 0x1) << 3;

		val |= (param->p.pps_cb_qp_offset & 0x1f) << 4;
		val |= (param->p.pps_cr_qp_offset & 0x1f) << 9;
		val |= (hevc->lcu_size == 64) ? 0 :
		       ((hevc->lcu_size == 32) ? 1 : 2);
		amvdec_write_dos(core, HEVC_DBLK_CFG1, val);
	}

	val = amvdec_read_dos(core, HEVC_SAO_CTRL1) & ~0x3ff3;
	val |= 0xff0; /* Set endianness for 2-bytes swaps (nv12) */
	if (core->platform->revision < VDEC_REVISION_G12A) {
		/* vendor GXL path: disable double-write (bit1), keep cm
		 * write path enabled (bit0 clear) — mainline had these
		 * swapped, which truncates the destination writes
		 */
		if (!codec_hevc_use_fbc(sess->pixfmt_cap, hevc->is_10bit))
			val |= BIT(0); /* disable cm compression */
		/* TOFIX: Handle Amlogic Framebuffer compression */
	}

	amvdec_write_dos(core, HEVC_SAO_CTRL1, val);

	if (!codec_hevc_use_fbc(sess->pixfmt_cap, hevc->is_10bit)) {
		/* no downscale for NV12 */
		val = amvdec_read_dos(core, HEVC_SAO_CTRL5) & ~0xff0000;
		amvdec_write_dos(core, HEVC_SAO_CTRL5, val);
	}

	val = amvdec_read_dos(core, HEVCD_IPP_AXIIF_CONFIG) & ~0x30;
	val |= 0xf;
	amvdec_write_dos(core, HEVCD_IPP_AXIIF_CONFIG, val);

	val = 0;
	val_2 = amvdec_read_dos(core, HEVC_SAO_CTRL0);
	val_2 &= (~0x300);

	slice_deblocking_filter_disabled_flag = (misc_flag0 >>
			SLICE_DEBLOCKING_FILTER_DISABLED_FLAG_BIT) & 0x1;
	if ((misc_flag0 & (1 << DEBLOCKING_FILTER_OVERRIDE_ENABLED_FLAG_BIT))
		&& (misc_flag0 & (1 << DEBLOCKING_FILTER_OVERRIDE_FLAG_BIT))) {
		val |= slice_deblocking_filter_disabled_flag << 2;

		if (!slice_deblocking_filter_disabled_flag) {
			val |= (param->p.slice_beta_offset_div2 & 0xf) << 3;
			val |= (param->p.slice_tc_offset_div2 & 0xf) << 7;
		}
	} else {
		val |=
			((misc_flag0 >>
			  PPS_DEBLOCKING_FILTER_DISABLED_FLAG_BIT) & 0x1) << 2;

		if (((misc_flag0 >> PPS_DEBLOCKING_FILTER_DISABLED_FLAG_BIT) &
			 0x1) == 0) {
			val |= (param->p.pps_beta_offset_div2 & 0xf) << 3;
			val |= (param->p.pps_tc_offset_div2 & 0xf) << 7;
		}
	}
	if ((misc_flag0 & (1 << PPS_LOOP_FILTER_ACROSS_SLICES_ENABLED_FLAG_BIT))
		&& ((misc_flag0 & (1 << SLICE_SAO_LUMA_FLAG_BIT))
			|| (misc_flag0 & (1 << SLICE_SAO_CHROMA_FLAG_BIT))
			|| (!slice_deblocking_filter_disabled_flag))) {
		val |=
			((misc_flag0 >>
			  SLICE_LOOP_FILTER_ACROSS_SLICES_ENABLED_FLAG_BIT)
			 & 0x1)	<< 1;
		val_2 |=
			((misc_flag0 >>
			  SLICE_LOOP_FILTER_ACROSS_SLICES_ENABLED_FLAG_BIT)
			& 0x1) << 9;
	} else {
		val |=
			((misc_flag0 >>
			  PPS_LOOP_FILTER_ACROSS_SLICES_ENABLED_FLAG_BIT)
			 & 0x1) << 1;
		val_2 |=
			((misc_flag0 >>
			  PPS_LOOP_FILTER_ACROSS_SLICES_ENABLED_FLAG_BIT)
			 & 0x1) << 9;
	}

	amvdec_write_dos(core, HEVC_DBLK_CFG9, val);
	amvdec_write_dos(core, HEVC_SAO_CTRL0, val_2);

	amvdec_write_dos(core, HEVC_sao_mem_unit, sao_mem_unit);
	amvdec_write_dos(core, HEVC_SAO_ABV,
			 hevc->workspace_paddr + SAO_ABV_OFFSET);
	amvdec_write_dos(core, HEVC_sao_vb_size, sao_vb_size);
	amvdec_write_dos(core, HEVC_SAO_VB,
			 hevc->workspace_paddr + SAO_VB_OFFSET);
}

static dma_addr_t codec_hevc_get_frame_mv_paddr(struct codec_hevc *hevc,
						struct hevc_frame *frame)
{
	return hevc->workspace_paddr + MPRED_MV_OFFSET +
		(frame->vbuf->vb2_buf.index * MPRED_MV_BUF_SIZE);
}

static void
codec_hevc_set_mpred_ctrl(struct amvdec_core *core, struct codec_hevc *hevc)
{
	union rpm_param *param = &hevc->rpm_param;
	u32 slice_type = param->p.slice_type;
	u32 lcu_size_log2 = ilog2(hevc->lcu_size);
	u32 val;

	val = slice_type |
	      MPRED_CTRL0_ABOVE_EN |
	      MPRED_CTRL0_MV_WR_EN |
	      MPRED_CTRL0_BUF_LINEAR |
	      (lcu_size_log2 << 16) |
	      (3 << 20) | /* cu_size_log2 */
	      (param->p.log2_parallel_merge_level << 24);

	if (slice_type != I_SLICE)
		val |= MPRED_CTRL0_MV_RD_EN;

	if (param->p.collocated_from_l0_flag)
		val |= MPRED_CTRL0_COL_FROM_L0;

	if (param->p.slice_temporal_mvp_enable_flag)
		val |= MPRED_CTRL0_TMVP;

	if (hevc->ldc_flag)
		val |= MPRED_CTRL0_LDC;

	if (param->p.dependent_slice_segment_flag)
		val |= MPRED_CTRL0_NEW_SLI_SEG;

	if (param->p.slice_segment_address == 0)
		val |= MPRED_CTRL0_NEW_PIC |
		       MPRED_CTRL0_NEW_TILE;

	amvdec_write_dos(core, HEVC_MPRED_CTRL0, val);

	val = (5 - param->p.five_minus_max_num_merge_cand) |
	      (AMVP_MAX_NUM_CANDS << 4) |
	      (AMVP_MAX_NUM_CANDS_MEM << 8) |
	      (NUM_CHROMA_MODE << 12) |
	      (DM_CHROMA_IDX << 16);
	amvdec_write_dos(core, HEVC_MPRED_CTRL1, val);
}

static void codec_hevc_set_mpred_mv(struct amvdec_core *core,
				    struct codec_hevc *hevc,
				    struct hevc_frame *frame,
				    struct hevc_frame *col_frame)
{
	union rpm_param *param = &hevc->rpm_param;
	u32 lcu_size_log2 = ilog2(hevc->lcu_size);
	u32 mv_mem_unit = lcu_size_log2 == 6 ? 0x200 :
			  lcu_size_log2 == 5 ? 0x80 : 0x20;
	dma_addr_t col_mv_rd_start_addr, col_mv_rd_ptr, col_mv_rd_end_addr;
	dma_addr_t mpred_mv_wr_ptr;
	u32 val;

	val = amvdec_read_dos(core, HEVC_MPRED_CURR_LCU);

	col_mv_rd_start_addr = codec_hevc_get_frame_mv_paddr(hevc, col_frame);
	mpred_mv_wr_ptr = codec_hevc_get_frame_mv_paddr(hevc, frame) +
			  (hevc->slice_addr * mv_mem_unit);
	col_mv_rd_ptr = col_mv_rd_start_addr +
			(hevc->slice_addr * mv_mem_unit);
	col_mv_rd_end_addr = col_mv_rd_start_addr +
			     (hevc->lcu_total * mv_mem_unit);

	amvdec_write_dos(core, HEVC_MPRED_MV_WR_START_ADDR,
			 codec_hevc_get_frame_mv_paddr(hevc, frame));
	amvdec_write_dos(core, HEVC_MPRED_MV_RD_START_ADDR,
			 col_mv_rd_start_addr);

	if (param->p.slice_segment_address == 0) {
		amvdec_write_dos(core, HEVC_MPRED_ABV_START_ADDR,
				 hevc->workspace_paddr + MPRED_ABV_OFFSET);
		amvdec_write_dos(core, HEVC_MPRED_MV_WPTR, mpred_mv_wr_ptr);
		amvdec_write_dos(core, HEVC_MPRED_MV_RPTR,
				 col_mv_rd_start_addr);
	} else {
		amvdec_write_dos(core, HEVC_MPRED_MV_RPTR, col_mv_rd_ptr);
	}

	amvdec_write_dos(core, HEVC_MPRED_MV_RD_END_ADDR, col_mv_rd_end_addr);
}

/* Update motion prediction with the current slice */
static void codec_hevc_set_mpred(struct amvdec_session *sess,
				 struct hevc_frame *frame,
				 struct hevc_frame *col_frame)
{
	struct amvdec_core *core = sess->core;
	struct codec_hevc *hevc = sess->priv;
	u32 *ref_num = frame->ref_num;
	u32 *ref_poc_l0 = frame->ref_poc_list[0][frame->cur_slice_idx];
	u32 *ref_poc_l1 = frame->ref_poc_list[1][frame->cur_slice_idx];
	u32 val;
	int i;

	codec_hevc_set_mpred_ctrl(core, hevc);
	codec_hevc_set_mpred_mv(core, hevc, frame, col_frame);

	amvdec_write_dos(core, HEVC_MPRED_PIC_SIZE,
			 hevc->width | (hevc->height << 16));

	val = ((hevc->lcu_x_num - 1) | (hevc->lcu_y_num - 1) << 16);
	amvdec_write_dos(core, HEVC_MPRED_PIC_SIZE_LCU, val);

	amvdec_write_dos(core, HEVC_MPRED_REF_NUM,
			 (ref_num[1] << 8) | ref_num[0]);
	amvdec_write_dos(core, HEVC_MPRED_REF_EN_L0, (1 << ref_num[0]) - 1);
	amvdec_write_dos(core, HEVC_MPRED_REF_EN_L1, (1 << ref_num[1]) - 1);

	amvdec_write_dos(core, HEVC_MPRED_CUR_POC, hevc->curr_poc);
	amvdec_write_dos(core, HEVC_MPRED_COL_POC, hevc->col_poc);

	for (i = 0; i < MAX_REF_ACTIVE; ++i) {
		amvdec_write_dos(core, HEVC_MPRED_L0_REF00_POC + i * 4,
				 ref_poc_l0[i]);
		amvdec_write_dos(core, HEVC_MPRED_L1_REF00_POC + i * 4,
				 ref_poc_l1[i]);
	}
}

/*  motion compensation reference cache controller */
static void codec_hevc_set_mcrcc(struct amvdec_session *sess)
{
	struct amvdec_core *core = sess->core;
	struct codec_hevc *hevc = sess->priv;
	u32 val, val_2;
	int l0_cnt = 0;
	int l1_cnt = 0x7fff;

	if (!codec_hevc_use_fbc(sess->pixfmt_cap, hevc->is_10bit)) {
		l0_cnt = hevc->cur_frame->ref_num[0];
		l1_cnt = hevc->cur_frame->ref_num[1];
	}

	if (hevc->cur_frame->cur_slice_type == I_SLICE) {
		amvdec_write_dos(core, HEVCD_MCRCC_CTL1, 0);
		return;
	}

	if (hevc->cur_frame->cur_slice_type == P_SLICE) {
		amvdec_write_dos(core, HEVCD_MPP_ANC_CANVAS_ACCCONFIG_ADDR,
				 BIT(1));
		val = amvdec_read_dos(core, HEVCD_MPP_ANC_CANVAS_DATA_ADDR);
		val &= 0xffff;
		val |= (val << 16);
		amvdec_write_dos(core, HEVCD_MCRCC_CTL2, val);

		if (l0_cnt == 1) {
			amvdec_write_dos(core, HEVCD_MCRCC_CTL3, val);
		} else {
			val = amvdec_read_dos(core,
					      HEVCD_MPP_ANC_CANVAS_DATA_ADDR);
			val &= 0xffff;
			val |= (val << 16);
			amvdec_write_dos(core, HEVCD_MCRCC_CTL3, val);
		}
	} else { /* B_SLICE */
		amvdec_write_dos(core, HEVCD_MPP_ANC_CANVAS_ACCCONFIG_ADDR, 0);
		val = amvdec_read_dos(core, HEVCD_MPP_ANC_CANVAS_DATA_ADDR);
		val &= 0xffff;
		val |= (val << 16);
		amvdec_write_dos(core, HEVCD_MCRCC_CTL2, val);

		amvdec_write_dos(core, HEVCD_MPP_ANC_CANVAS_ACCCONFIG_ADDR,
				 BIT(12) | BIT(1));
		val_2 = amvdec_read_dos(core, HEVCD_MPP_ANC_CANVAS_DATA_ADDR);
		val_2 &= 0xffff;
		val_2 |= (val_2 << 16);
		if (val == val_2 && l1_cnt > 1) {
			val_2 = amvdec_read_dos(core,
						HEVCD_MPP_ANC_CANVAS_DATA_ADDR);
			val_2 &= 0xffff;
			val_2 |= (val_2 << 16);
		}
		amvdec_write_dos(core, HEVCD_MCRCC_CTL3, val);
	}

	/* enable mcrcc progressive-mode */
	amvdec_write_dos(core, HEVCD_MCRCC_CTL1, 0xff0);
}

static void codec_hevc_set_ref_list(struct amvdec_session *sess,
				u32 ref_num, u32 *ref_poc_list)
{
	struct codec_hevc *hevc = sess->priv;
	struct hevc_frame *ref_frame;
	struct amvdec_core *core = sess->core;
	int i;
	u32 buf_id_y;
	u32 buf_id_uv;
	{
		char rb[64];
		int rn = 0, i2;

		for (i2 = 0; i2 < ref_num && rn < 60; i2++)
			rn += scnprintf(rb + rn, sizeof(rb) - rn, "%u ",
					ref_poc_list[i2]);
		dev_info(core->dev, "hevc-ref: pic=%u type=%u refs: %s rps=%04x %04x %04x %04x nref=%u l0=%u l1=%u modf=%u ml=%u,%u,%u,%u off_ml=%lu\n",
			 hevc->curr_poc,
			 hevc->rpm_param.p.slice_type, rb,
			 hevc->rpm_param.p.CUR_RPS[0], hevc->rpm_param.p.CUR_RPS[1],
			 hevc->rpm_param.p.CUR_RPS[2], hevc->rpm_param.p.CUR_RPS[3],
			 ref_num,
			 hevc->rpm_param.p.num_ref_idx_l0_active,
			 hevc->rpm_param.p.num_ref_idx_l1_active,
			 hevc->rpm_param.p.modification_flag,
			 hevc->rpm_param.p.modification_list[0],
			 hevc->rpm_param.p.modification_list[1],
			 hevc->rpm_param.p.modification_list[2],
			 hevc->rpm_param.p.modification_list[3],
			 (unsigned long)((char *)&hevc->rpm_param.p.modification_list -
					  (char *)&hevc->rpm_param.p.CUR_RPS));
	}

	for (i = 0; i < ref_num; i++) {
		ref_frame = codec_hevc_get_frame_by_poc(hevc, ref_poc_list[i]);

		if (!ref_frame) {
			struct hevc_frame *d;
			dev_warn(core->dev, "Couldn't find ref. frame %u — DPB:",
				 ref_poc_list[i]);
			list_for_each_entry(d, &hevc->ref_frames_list, list)
				dev_warn(core->dev, "  poc=%u ref=%u show=%u",
					 d->poc, d->referenced, d->show);
			continue;
		}

		if (codec_hevc_use_fbc(sess->pixfmt_cap, hevc->is_10bit)) {
			buf_id_y = buf_id_uv = ref_frame->vbuf->vb2_buf.index;
		} else {
			buf_id_y = ref_frame->vbuf->vb2_buf.index * 2;
			buf_id_uv = buf_id_y + 1;
		}

		amvdec_write_dos(core, HEVCD_MPP_ANC_CANVAS_DATA_ADDR,
				 (buf_id_uv << 16) |
				 (buf_id_uv << 8) |
				 buf_id_y);
	}
}

static void codec_hevc_set_mc(struct amvdec_session *sess,
			      struct hevc_frame *frame)
{
	struct amvdec_core *core = sess->core;

	if (frame->cur_slice_type == I_SLICE)
		return;

	amvdec_write_dos(core, HEVCD_MPP_ANC_CANVAS_ACCCONFIG_ADDR, 1);
	codec_hevc_set_ref_list(sess, frame->ref_num[0],
		frame->ref_poc_list[0][frame->cur_slice_idx]);

	if (frame->cur_slice_type == P_SLICE)
		return;

	amvdec_write_dos(core, HEVCD_MPP_ANC_CANVAS_ACCCONFIG_ADDR,
			 BIT(12) | BIT(0));
	codec_hevc_set_ref_list(sess, frame->ref_num[1],
		frame->ref_poc_list[1][frame->cur_slice_idx]);
}

static void codec_hevc_update_col_frame(struct codec_hevc *hevc)
{
	struct hevc_frame *cur_frame = hevc->cur_frame;
	union rpm_param *param = &hevc->rpm_param;
	u32 list_no = 0;
	u32 col_ref = param->p.collocated_ref_idx;
	u32 col_from_l0 = param->p.collocated_from_l0_flag;
	u32 cur_slice_idx = cur_frame->cur_slice_idx;

	if (cur_frame->cur_slice_type == B_SLICE)
		list_no = 1 - col_from_l0;

	if (col_ref >= cur_frame->ref_num[list_no])
		hevc->col_poc = INVALID_POC;
	else
		hevc->col_poc = cur_frame->ref_poc_list[list_no]
						       [cur_slice_idx]
						       [col_ref];

	if (cur_frame->cur_slice_type == I_SLICE)
		goto end;

	if (hevc->col_poc != INVALID_POC)
		hevc->col_frame = codec_hevc_get_frame_by_poc(hevc,
							      hevc->col_poc);
	else
		hevc->col_frame = hevc->cur_frame;

end:
	if (!hevc->col_frame)
		hevc->col_frame = hevc->cur_frame;
}

static void codec_hevc_update_pocs(struct amvdec_session *sess)
{
	struct codec_hevc *hevc = sess->priv;
	union rpm_param *param = &hevc->rpm_param;
	u32 nal_unit_type = param->p.m_nalUnitType;
	u32 temporal_id = param->p.m_temporalId & 0x7;
	int max_poc_lsb =
		1 << (param->p.log2_max_pic_order_cnt_lsb_minus4 + 4);
	int prev_poc_lsb;
	int prev_poc_msb;
	int poc_msb;
	int poc_lsb = param->p.POClsb;

	if (nal_unit_type == NAL_UNIT_CODED_SLICE_IDR ||
	    nal_unit_type == NAL_UNIT_CODED_SLICE_IDR_N_LP) {
		hevc->curr_poc = 0;
		if ((temporal_id - 1) == 0)
			hevc->prev_tid0_poc = hevc->curr_poc;

		return;
	}

	prev_poc_lsb = hevc->prev_tid0_poc % max_poc_lsb;
	prev_poc_msb = hevc->prev_tid0_poc - prev_poc_lsb;

	if ((poc_lsb < prev_poc_lsb) &&
	    ((prev_poc_lsb - poc_lsb) >= (max_poc_lsb / 2)))
		poc_msb = prev_poc_msb + max_poc_lsb;
	else if ((poc_lsb > prev_poc_lsb) &&
		 ((poc_lsb - prev_poc_lsb) > (max_poc_lsb / 2)))
		poc_msb = prev_poc_msb - max_poc_lsb;
	else
		poc_msb = prev_poc_msb;

	if (nal_unit_type == NAL_UNIT_CODED_SLICE_BLA   ||
	    nal_unit_type == NAL_UNIT_CODED_SLICE_BLANT ||
	    nal_unit_type == NAL_UNIT_CODED_SLICE_BLA_N_LP)
		poc_msb = 0;

	hevc->curr_poc = (poc_msb + poc_lsb);
	/* port14: POC underflow rebase. Mid-GOP entry after a park can
	 * drive the msb correction negative (u32 wrap: poc=4294967178
	 * observed in the port13 trace, poisoning checkpoint + refs).
	 * Continuity is already broken there; rebase to raw lsb.
	 */
	if (hevc->curr_poc >= 0x80000000) {
		hevc->curr_poc = poc_lsb;
		hevc->prev_tid0_poc = poc_lsb;
		pr_info_ratelimited("hevc: POC underflow rebased to %u\n",
				    poc_lsb);
	}
	if ((temporal_id - 1) == 0)
		hevc->prev_tid0_poc = hevc->curr_poc;
}

static void codec_hevc_process_segment_header(struct amvdec_session *sess)
{
	struct codec_hevc *hevc = sess->priv;
	union rpm_param *param = &hevc->rpm_param;

	if (param->p.first_slice_segment_in_pic_flag == 0) {
		hevc->slice_segment_addr = param->p.slice_segment_address;
		if (!param->p.dependent_slice_segment_flag)
			hevc->slice_addr = hevc->slice_segment_addr;
	} else {
		hevc->slice_segment_addr = 0;
		hevc->slice_addr = 0;
	}

	codec_hevc_update_pocs(sess);
}

/* Vendor mc (gxl_hevc.bin v0.2 2021) gates the parser on a byte
 * watermark in SCRATCH_N (HEVC_DECODE_SIZE): reset at start, incremented
 * by every fed byte, plus the AU size + vififo misalignment at config
 * time. The mainline mc never reads it; the vendor mc parses nothing
 * beyond it -- the architecturally safe feed model that mainline lacks.
 */
static void codec_hevc_add_decode_size(struct amvdec_session *sess, u32 n)
{
	struct amvdec_core *core = sess->core;

	amvdec_write_dos(core, HEVC_DECODE_SIZE,
			 amvdec_read_dos(core, HEVC_DECODE_SIZE) + n);
}

static void codec_hevc_add_decode_size_ops(struct amvdec_session *sess, u32 n)
{
	codec_hevc_add_decode_size(sess, n);
}

static void codec_hevc_config_decode_size(struct amvdec_session *sess)
{
	struct amvdec_timestamp *t;
	unsigned long flags;
	u32 n = 0;

	spin_lock_irqsave(&sess->ts_spinlock, flags);
	t = list_first_entry_or_null(&sess->timestamps,
				     struct amvdec_timestamp, list);
	if (t && t->size)
		n = t->size + (t->offset & 127);
	spin_unlock_irqrestore(&sess->ts_spinlock, flags);
	codec_hevc_add_decode_size(sess, n);
}

static int codec_hevc_process_segment(struct amvdec_session *sess)
{
	struct codec_hevc *hevc = sess->priv;
	struct amvdec_core *core = sess->core;
	union rpm_param *param = &hevc->rpm_param;
	u32 slice_segment_address = param->p.slice_segment_address;

	/* New picture on first-slice flag (WPP: segments may arrive
	 * out of order, so the flag — not the address — is the boundary)
	 */
	if (param->p.first_slice_segment_in_pic_flag || !hevc->cur_frame) {
		codec_hevc_update_referenced(hevc);
		codec_hevc_show_frames(sess);

		hevc->cur_frame = codec_hevc_prepare_new_frame(sess);
		if (!hevc->cur_frame)
			return -1;
		if (hevc_vendor_mc)
			dev_info(core->dev, "hevc-vf: new frame created\n");
		/* vendor decode_idx_bak equivalent: remember where this
		 * picture's data begins so recovery can rewind to it
		 */
		hevc->pic_start_rd = amvdec_read_dos(core, HEVC_STREAM_RD_PTR);
	} else {
		hevc->cur_frame->cur_slice_idx++;
	}

	if (hevc->cur_frame->cur_slice_idx > 0 &&
	    (param->p.CUR_RPS[0] & 0x8000)) {
		/* GXL firmware leaves the RPS empty on continuation
		 * slices; reuse the previous slice's reference lists so
		 * the hardware keeps valid references.
		 */
		struct hevc_frame *f = hevc->cur_frame;
		int li, si = f->cur_slice_idx;

		for (li = 0; li < 2; li++)
			memcpy(f->ref_poc_list[li][si],
			       f->ref_poc_list[li][si - 1],
			       sizeof(f->ref_poc_list[0][0]));
	} else {
		codec_hevc_update_frame_refs(sess, hevc->cur_frame);
	}
	codec_hevc_update_col_frame(hevc);
	codec_hevc_update_ldc_flag(hevc);
	if (codec_hevc_use_mmu(core->platform->revision, sess->pixfmt_cap,
			       hevc->is_10bit))
		codec_hevc_fill_mmu_map(sess, &hevc->common,
					&hevc->cur_frame->vbuf->vb2_buf,
					hevc->is_10bit);
	codec_hevc_set_mc(sess, hevc->cur_frame);
	codec_hevc_set_mcrcc(sess);
	codec_hevc_set_mpred(sess, hevc->cur_frame, hevc->col_frame);
	codec_hevc_set_sao(sess, hevc->cur_frame);

	/* vendor config_aux_buf is per-picture: the hardware decrements
	 * AUX_DATA_SIZE as aux entries are consumed and a stale value
	 * stalls the parser after the first picture. Re-arm it with the
	 * freshly written aux size for this slice (prefix in high half,
	 * suffix in low half, both >>4).
	 */
	{
		u32 aux_used = amvdec_read_dos(core, HEVC_AUX_DATA_SIZE);

		if (aux_used != (((SIZE_AUX) >> 4) << 16)) {
			amvdec_write_dos(core, HEVC_AUX_ADR, hevc->aux_paddr);
			amvdec_write_dos(core, HEVC_AUX_DATA_SIZE,
					 (((SIZE_AUX) >> 4) << 16) | 0);
		}
	}

	/* T2: the parser command table lives in RAM inside the HEVC
	 * block and can be corrupted by aborted AXI traffic mid-run.
	 * Rewrite it before every decode command (cheap: ~20 regs) so
	 * a corrupted entry self-heals at the next picture boundary
	 * instead of freezing the core mid-command.
	 */
	amvdec_write_dos(core, HEVC_PARSER_CMD_WRITE, BIT(16));
	{
		int ci;

		for (ci = 0; ci < ARRAY_SIZE(vdec_hevc_parser_cmd); ++ci)
			amvdec_write_dos(core, HEVC_PARSER_CMD_WRITE,
					 vdec_hevc_parser_cmd[ci]);
	}
	amvdec_write_dos(core, HEVC_PARSER_CMD_SKIP_0, PARSER_CMD_SKIP_CFG_0);
	amvdec_write_dos(core, HEVC_PARSER_CMD_SKIP_1, PARSER_CMD_SKIP_CFG_1);
	amvdec_write_dos(core, HEVC_PARSER_CMD_SKIP_2, PARSER_CMD_SKIP_CFG_2);

	amvdec_write_dos_bits(core, HEVC_WAIT_FLAG, BIT(1));
	dev_info(core->dev, "hevc-kick: intr=%02x st=%02x lvl=%08x q=%d\n",
		 amvdec_read_dos(core, HEVC_MCPU_INTR_REQ),
		 amvdec_read_dos(core, HEVC_DEC_STATUS_REG),
		 amvdec_read_dos(core, HEVC_STREAM_LEVEL),
		 atomic_read(&sess->esparser_queued_bufs));
	codec_hevc_config_decode_size(sess);
	amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
			 HEVC_CODED_SLICE_SEGMENT_DAT);

	/* Interrupt the firmware's processor */
	hevc_mcu_kick(core);
	/* hevc_vendor_sm: the write+kick pair above is the vendor
	 * decode-command rung (DEC_STATUS=0x5 PAIRED with MAIN_REQ).
	 */
	hevc_sm_note_command(hevc, HEVC_CODED_SLICE_SEGMENT_DAT,
			     HEVC_SM_DECODE_ARMED);

	/* port13: per-picture checkpoint at the decode-command site
	 * (vendor vh265_start:13896 backup_decode_state equivalent).
	 */
	if (hevc_vendor_sm) {
		hevc->ck_pic_gen = hevc->pic_gen;
		hevc->ck_curr_poc = hevc->curr_poc;
		hevc->ck_col_poc = hevc->col_poc;
		hevc->ck_prev_tid0_poc = hevc->prev_tid0_poc;
		hevc->ck_slice_addr = hevc->slice_addr;
		hevc->ck_slice_segment_addr = hevc->slice_segment_addr;
		hevc->ck_frames_num = hevc->frames_num;
		/* port14: never checkpoint garbage POC state */
		hevc->ck_valid = (hevc->curr_poc < 0x80000000) ? 1 : 0;
		hevc->ck_retry_done = 0;
	}

	/* two-phase tracking: the next event is this slice's decode-done */
	hevc->decode_pending = true;
	hevc->poll_stable = 0;
	hevc->starve_n = 0;
	hevc->lcu_progress = 0;
	hevc->kick_jiffies = jiffies;
	hevc->kick_poll = hevc->poll_count;
	schedule_delayed_work(&hevc->decode_poll, msecs_to_jiffies(2));

	return 0;
}

static int codec_hevc_process_rpm(struct codec_hevc *hevc)
{
	union rpm_param *param = &hevc->rpm_param;
	int src_changed = 0;
	u32 dst_width, dst_height;
	u32 lcu_size;
	u32 is_10bit = 0;

	dev_info(hevc->sess->core->dev,
		 "hevc-rpm2: nal=%u type=%u addr=%u first=%u POClsb=%u lsb4=%u rps=%04x %04x %04x l0=%u l1=%u\n",
		 param->p.m_nalUnitType, param->p.slice_type,
		 param->p.slice_segment_address,
		 param->p.first_slice_segment_in_pic_flag,
		 param->p.POClsb, param->p.log2_max_pic_order_cnt_lsb_minus4,
		 param->p.CUR_RPS[0], param->p.CUR_RPS[1], param->p.CUR_RPS[2],
		 param->p.num_ref_idx_l0_active, param->p.num_ref_idx_l1_active);

	if (param->p.slice_segment_address	||
	    !param->p.pic_width_in_luma_samples	||
	    !param->p.pic_height_in_luma_samples)
		return 0;

	if (param->p.bit_depth)
		is_10bit = 1;

	hevc->width = param->p.pic_width_in_luma_samples;
	hevc->height = param->p.pic_height_in_luma_samples;
	dst_width = hevc->width;
	dst_height = hevc->height;

	lcu_size = 1 << (param->p.log2_min_coding_block_size_minus3 +
		   3 + param->p.log2_diff_max_min_coding_block_size);

	hevc->lcu_x_num = (hevc->width + lcu_size - 1) / lcu_size;
	hevc->lcu_y_num = (hevc->height + lcu_size - 1) / lcu_size;
	hevc->lcu_total = hevc->lcu_x_num * hevc->lcu_y_num;

	if (param->p.conformance_window_flag) {
		u32 sub_width = 1, sub_height = 1;

		switch (param->p.chroma_format_idc) {
		case 1:
			sub_height = 2; /* fallthrough */
		case 2:
			sub_width = 2;
			break;
		}

		dst_width -= sub_width *
			     (param->p.conf_win_left_offset +
			      param->p.conf_win_right_offset);
		dst_height -= sub_height *
			      (param->p.conf_win_top_offset +
			       param->p.conf_win_bottom_offset);
	}

	if (dst_width != hevc->dst_width ||
	    dst_height != hevc->dst_height ||
	    lcu_size != hevc->lcu_size ||
	    is_10bit != hevc->is_10bit)
		src_changed = 1;

	hevc->dst_width = dst_width;
	hevc->dst_height = dst_height;
	hevc->lcu_size = lcu_size;
	hevc->is_10bit = is_10bit;

	return src_changed;
}

/*
 * The RPM section within the workspace contains
 * many information regarding the parsed bitstream
 */
static void codec_hevc_fetch_rpm(struct amvdec_session *sess)
{
	struct codec_hevc *hevc = sess->priv;
	u16 *rpm_vaddr = hevc->workspace_vaddr + RPM_OFFSET;
	int i, j;

	if (hevc_vendor_mc && !hevc_h11_skip) {
		/* Vendor mc dialect: the bulk of the RPM lands in the
		 * DRAM block (read below); a sparse set of per-event
		 * words arrives through RPM_CMD_REG (SCRATCH_F) with
		 * bit16 = ready strobe and is drained+acked here
		 * (short timeout: absent words are simply not re-sent).
		 * NOTE (tick-90 review): the DRAM read below overwrites
		 * the whole rpm_param array, so the FIFO words stored
		 * here never survive to the parse path — the only
		 * lasting effect of this block is the drain/ack side
		 * effect. H11 same-boot A/B (tick-88: skip => 2 vs 70
		 * outputs) proves that drain is load-bearing for the
		 * mc; the validated 70-band was measured with
		 * DRAM-only data. Do NOT "fix" the order without a
		 * fresh A/B — overlaying after the DRAM read changes
		 * the known-best data path.
		 */
		struct amvdec_core *core = sess->core;
		int got = 0, misses = 0;

		for (i = 0; i < RPM_SIZE; i++) {
			u32 data32, timeout = 3000;

			do {
				data32 = amvdec_read_dos(core, RPM_CMD_REG);
			} while (!(data32 & 0x10000) && --timeout);
			if (!(data32 & 0x10000)) {
				if (++misses >= 2)
					break;
				i--;
				continue;
			}
			misses = 0;
			amvdec_write_dos(core, RPM_CMD_REG, 0);
			hevc->rpm_param.l.data[i] = data32 & 0xffff;
			got++;
		}
		if (got)
			dev_info(core->dev, "hevc-rpmF: %d fifo words\n", got);
	}

	/*
	 * The GXL HEVC uCode writes its parameter block at a 0x100-aligned
	 * address; RPM_OFFSET is ALIGN()ed to 0x100 in the workspace layout
	 * so the register and this read agree (verified by live workspace
	 * dump: pic_width/height/LCU counts appear at the aligned base).
	 */
	for (i = 0; i < RPM_SIZE; i += 4) {
		for (j = 0; j < 4; j++)
			hevc->rpm_param.l.data[i + j] =
				rpm_vaddr[i + 3 - j];
	}

	/*
	 * GXL CUR_RPS encoding: terminator = 0x8000; valid entries carry a
	 * 13-bit signed delta in bits 12..0 (bit 13 set). The driver's RPS
	 * decode expects bit14=used, bit13=negative, bits12..0=|delta|;
	 * translate so reference tracking works.
	 */
	for (i = 0; i < MAX_REF_ACTIVE; i++) {
		u16 v = hevc->rpm_param.p.CUR_RPS[i];
		int d;

		if (v & 0x8000) {
			hevc->rpm_param.p.CUR_RPS[i] = v;
			continue;
		}
		if (!(v & 0x2000)) {
			hevc->rpm_param.p.CUR_RPS[i] = 0x8000;
			continue;
		}
		d = (v & 0x1fff) | ((v & 0x1000) ? 0xe000 : 0);
		d = (short)d;
		if (d < 0)
			hevc->rpm_param.p.CUR_RPS[i] =
				BIT(14) | BIT(13) | ((0x2000 + d) & 0x1fff);
		else
			hevc->rpm_param.p.CUR_RPS[i] = BIT(14) | d;
	}
}

static void codec_hevc_resume(struct amvdec_session *sess)
{
	struct codec_hevc *hevc = sess->priv;

	/* Runs WITHOUT hevc->lock: called from buf_queue (vdec context)
	 * and from amvdec_src_change's direct-fit branch. Do not add a
	 * lock/unlock pair here without auditing callers — an earlier
	 * orphan unlock from exactly that corrupted the mutex and
	 * deadlocked every teardown.
	 */
	if (codec_hevc_setup_buffers(sess, &hevc->common, hevc->is_10bit)) {
		amvdec_abort(sess);
		return;
	}

	codec_hevc_setup_decode_head(sess, hevc->is_10bit);
	codec_hevc_process_segment_header(sess);
	if (codec_hevc_process_segment(sess)) {
		/* still no dst buffer: stay parked, next QBUF retries */
		sess->status = STATUS_NEEDS_RESUME;
		sess->changed_format = 1;
	}
}

/* Arm the parse-silence watchdog after a vendor parse-next 4-kick.
 * Accounts for the previous arm's outcome first: an event that only
 * arrived after re-kicks is a RESCUE (the number the RFC needs).
 */
static void codec_hevc_pswd_arm(struct codec_hevc *hevc)
{
	struct amvdec_core *core = hevc->sess->core;

	if (hevc->psilent_armed && hevc->psilent_n) {
		if (hevc->ev_seq != hevc->psilent_ev) {
			hevc->psilent_rescued++;
			dev_info(core->dev,
				 "hevc-pswd: RESCUE ev=%d after %d re-kicks (rescued=%u)\n",
				 hevc->ev_seq, hevc->psilent_n,
				 hevc->psilent_rescued);
		} else {
			hevc->psilent_silent++;
			dev_info(core->dev,
				 "hevc-pswd: %d re-kicks unanswered (silent=%u)\n",
				 hevc->psilent_n, hevc->psilent_silent);
		}
	}
	hevc->psilent_armed = 1;
	hevc->psilent_n = 0;
	hevc->psilent_ev = hevc->ev_seq;
	schedule_delayed_work(&hevc->decode_poll,
			      msecs_to_jiffies(hevc_pswd_ms));
}

/*
 * P10: vendor hevc_recover() (vh265.c:7072) ported to the parked side.
 * Faithful order: halt MCU (amhevc_stop equiv, NO uCode reload) ->
 * PARSER_VIDEO_RP = rd -> DOS_SW_RESET3 pulse (vendor bit set) ->
 * parser-engine re-init -> stream-reg reseed at the live rd ->
 * esparser PFIFO reset + refetch (proven rung25 recipe) -> scratch +
 * workspace restore -> INT/SHIFT re-init -> NAL_SEARCH auto -> WAIT_FLAG
 * + mbox clear/mask -> MPSR boot -> command re-kick. Runs from the
 * decode_poll work context (no atomicity; msleep OK).
 */
static void codec_hevc_p10_recover(struct codec_hevc *hevc)
{
	struct amvdec_session *sess = hevc->sess;
	struct amvdec_core *core = sess->core;
	u32 s0 = amvdec_read_dos(core, HEVC_STREAM_START_ADDR);
	u32 s1 = amvdec_read_dos(core, HEVC_STREAM_END_ADDR);
	u32 rd = amvdec_read_dos(core, HEVC_STREAM_RD_PTR);
	u32 wr = amvdec_read_dos(core, HEVC_STREAM_WR_PTR);
	u32 buf = s1 - s0;
	u32 sbc = amvdec_read_dos(core, HEVC_SHIFT_BYTE_COUNT);
	u32 dsz = amvdec_read_dos(core, HEVC_DECODE_SIZE);
	u32 rem = buf ? sbc % buf : 0;
	u32 rdoff = rd - s0;
	u32 nb = sbc - rem + rdoff;
	int i;

	if (buf && rem > rdoff)
		nb += buf;
	dev_info(core->dev,
		 "hevc-p10: RECOVER rd=%08x wr=%08x lvl=%08x sbc=%08x->%08x dsz=%08x\n",
		 rd, wr, amvdec_read_dos(core, HEVC_STREAM_LEVEL),
		 sbc, nb, dsz);

	/* vendor: amhevc_stop() + msleep(20) — halt the MCU, uCode stays
	 * resident (hevc_recover's amhevc_loadmc call is commented out).
	 * Vendor stop = MPSR=0 + CPSR(0xcc84)=0 (amvdec.c).
	 */
	amvdec_write_dos(core, HEVC_MPSR, 0);
	amvdec_write_dos(core, 0xcc84, 0);
	msleep(20);

	/* vendor: PARSER_VIDEO_RP = rd (parser reg 0x8c) */
	amvdec_write_parser(core, 0x8c, rd);

	/* vendor DOS_SW_RESET3 pulse (vh265.c:7131) */
amvdec_write_dos(core, DOS_SW_RESET3,
			 BIT(3) | BIT(4) | BIT(8) | BIT(11) | BIT(12) |
			 BIT(14) | BIT(15) | BIT(17) | BIT(18) | BIT(19));
	udelay(200);
	amvdec_write_dos(core, DOS_SW_RESET3, 0);

	/* parser-engine re-init (same block as the proven rung25) */
	amvdec_write_dos(core, HEVC_SHIFT_CONTROL,
			 (3 << 6) | BIT(5) | BIT(2) | BIT(0));
	amvdec_write_dos(core, HEVC_CABAC_CONTROL, 1);
	amvdec_write_dos(core, HEVC_PARSER_CORE_CONTROL, 1);
	amvdec_write_dos(core, HEVC_PARSER_VERSION, 0x5a5a55aa);
	amvdec_write_dos(core, HEVC_PARSER_CMD_WRITE, BIT(16));
	for (i = 0; i < ARRAY_SIZE(vdec_hevc_parser_cmd); ++i)
		amvdec_write_dos(core, HEVC_PARSER_CMD_WRITE,
				 vdec_hevc_parser_cmd[i]);
	amvdec_write_dos(core, HEVC_PARSER_CMD_SKIP_0, PARSER_CMD_SKIP_CFG_0);
	amvdec_write_dos(core, HEVC_PARSER_CMD_SKIP_1, PARSER_CMD_SKIP_CFG_1);
	amvdec_write_dos(core, HEVC_PARSER_CMD_SKIP_2, PARSER_CMD_SKIP_CFG_2);
	amvdec_write_dos(core, HEVC_PARSER_IF_CONTROL,
			 BIT(5) | BIT(2) | BIT(0));

	/* stream regs reseed at the live position (vendor order) */
	amvdec_write_dos(core, HEVC_STREAM_START_ADDR, s0);
	amvdec_write_dos(core, HEVC_STREAM_END_ADDR, s1);
	amvdec_write_dos(core, HEVC_STREAM_RD_PTR, rd);
	amvdec_write_dos(core, HEVC_STREAM_WR_PTR, wr);
	amvdec_write_dos(core, HEVC_STREAM_CONTROL,
			 amvdec_read_dos(core, HEVC_STREAM_CONTROL) |
			 BIT(3) | BIT(0));
	amvdec_write_dos(core, HEVC_STREAM_FIFO_CTL,
			 amvdec_read_dos(core, HEVC_STREAM_FIFO_CTL) |
			 BIT(29));
	amvdec_write_dos(core, HEVC_SHIFT_BYTE_COUNT, nb);

	/* The vendor does NOT reprogram DECODE_SIZE in recover — the
	 * assist scratch survives the pulse. Read back; only reseed if
	 * the pulse cleared it, preserving the available-bytes delta.
	 */
	if (amvdec_read_dos(core, HEVC_DECODE_SIZE) == 0) {
		amvdec_write_dos(core, HEVC_DECODE_SIZE, (dsz - sbc) + nb);
		dev_info(core->dev,
			 "hevc-p10: dsz cleared by reset -> %08x\n",
			 (dsz - sbc) + nb);
	}

	/* esparser PFIFO reset + refetch (proven rung25 recipe) */
	amvdec_write_parser(core, 0x00,
			    amvdec_read_parser(core, 0x00) | BIT(15));
	udelay(50);
	amvdec_write_parser(core, 0x00, 0);
	amvdec_write_parser(core, 0x18, 0);
	amvdec_write_parser(core, 0x1c, 0);
	amvdec_write_parser(core, 0x30, 0xffff);
	amvdec_write_parser(core, 0x8c, rd);
	if (wr > rd)
		esparser_refetch_region(sess, rd,
					min_t(u32, wr - rd, 128 * SZ_1K));

	codec_hevc_restore_scratch(hevc);
	amvdec_write_dos(core, HEVC_AUX_ADR, hevc->aux_paddr);
	amvdec_write_dos(core, HEVC_AUX_DATA_SIZE,
			 (((SIZE_AUX) >> 4) << 16) | 0);

	amvdec_write_dos(core, HEVC_PARSER_INT_CONTROL,
			 amvdec_read_dos(core, HEVC_PARSER_INT_CONTROL) &
			 0x03ffffff);
	amvdec_write_dos(core, HEVC_PARSER_INT_CONTROL,
			 amvdec_read_dos(core, HEVC_PARSER_INT_CONTROL) |
			 (3 << 29) | BIT(27) | BIT(24) | BIT(22) |
			 BIT(7) | BIT(4) | BIT(0));
	amvdec_write_dos(core, HEVC_SHIFT_STATUS,
			 amvdec_read_dos(core, HEVC_SHIFT_STATUS) |
			 BIT(1) | BIT(0));
	amvdec_write_dos(core, HEVC_DEC_STATUS_REG, 0);

	/* vendor: NAL_SEARCH_CTL auto mode; our proven auto value is 0x4 */
	amvdec_write_dos(core, NAL_SEARCH_CTL, 0x4);

	/* vendor tail: WAIT_FLAG=1, mbox1 clear+mask, then amhevc_start */
	amvdec_write_dos(core, HEVC_WAIT_FLAG, 1);
	amvdec_write_dos(core, HEVC_ASSIST_MBOX1_CLR_REG, 1);
	amvdec_write_dos(core, HEVC_ASSIST_MBOX1_FIQ_SEL, 0);
	amvdec_write_dos(core, HEVC_ASSIST_MBOX1_MASK, 1);
	amvdec_write_dos(core, HEVC_ASSIST_MBOX0_CLR_REG, 1);
	amvdec_write_dos(core, HEVC_ASSIST_MBOX0_FIQ_SEL, 0);
	amvdec_write_dos(core, HEVC_ASSIST_MBOX0_MASK, 1);
	amvdec_write_dos(core, HEVC_MPSR, 1);
	udelay(200);

	/* vendor tail: DEC_STATUS=ACTION_DONE + MAIN_REQ — the rebooted
	 * MCU runs its boot sequence and auto-search resumes. If it stays
	 * silent, the fresh pswd budget re-kicks 0x4 through the proven
	 * host-driven path (hook resets psilent_n).
	 */
	amvdec_write_dos(core, HEVC_DEC_STATUS_REG, HEVC_ACTION_DONE);
	hevc_mcu_kick(core);
	amvdec_write_dos(core, HEVC_ASSIST_MBOX0_IRQ_REG, 1);
	dev_info(core->dev, "hevc-p10: recovery done, ACTION_DONE kicked\n");
}

/*
 * hevc_vendor_sm: uCode reload (loadmc). The MEM power-cycle below wipes
 * the MCU instruction memory along with every register-derived state,
 * so — unlike the vendor hevc_recover (whose amhevc_loadmc call is
 * commented out because it never power-cycles the memories) — the SM
 * rung MUST reload the uCode after the cycle. Mirrors
 * vdec_hevc_load_firmware() (vdec_hevc.c:33) exactly: halt the MCU,
 * DMA the IMEM image in, poll the DMA-done bit. Clocks are ON at this
 * point (UIBK rule: writing ucode into a clock-gated core hangs the
 * board — hevc_sm_recover re-asserts DOS_GCLK_EN3 before calling).
 */
static int hevc_sm_loadmc(struct codec_hevc *hevc)
{
	struct amvdec_session *sess = hevc->sess;
	struct amvdec_core *core = sess->core;
	const struct firmware *fw;
	void *mc_addr;
	dma_addr_t mc_addr_map;
	size_t mc_size, imem_size;
	const char *fwname = sess->fmt_out->firmware_path;
	int ret, i = 400;

	ret = request_firmware(&fw, fwname, core->dev_dec);
	if (ret < 0) {
		dev_err(core->dev_dec, "hevc-sm: loadmc fw %s fail %d\n",
			fwname, ret);
		return ret;
	}

	mc_size = round_up(fw->size, 4);
	imem_size = min_t(size_t, fw->size, 4096 * 4);

	mc_addr = dma_alloc_coherent(core->dev, mc_size, &mc_addr_map,
				     GFP_KERNEL);
	if (!mc_addr) {
		release_firmware(fw);
		return -ENOMEM;
	}
	memcpy(mc_addr, fw->data, fw->size);

	amvdec_write_dos(core, HEVC_MPSR, 0);
	amvdec_write_dos(core, HEVC_CPSR, 0);
	amvdec_write_dos(core, HEVC_IMEM_DMA_ADR, mc_addr_map);
	amvdec_write_dos(core, HEVC_IMEM_DMA_COUNT, imem_size / 4);
	amvdec_write_dos(core, HEVC_IMEM_DMA_CTRL, (0x8000 | (7 << 16)));
	while (i && (readl(core->dos_base + HEVC_IMEM_DMA_CTRL) & 0x8000)) {
		i--;
		usleep_range(100, 200);
	}
	ret = i ? 0 : -ENODEV;

	dma_free_coherent(core->dev, mc_size, mc_addr, mc_addr_map);
	release_firmware(fw);
	dev_info(core->dev, "hevc-sm: loadmc %zu bytes %s %s\n",
		 imem_size, fwname, ret ? "FAIL" : "ok");
	return ret;
}

/*
 * Wall-class discriminator at the trigger (freeze-re.md §6 pre-discriminator,
 * reads only): STREAM_CONTROL(0xc404) bit1 = parser stream fetch busy;
 * SHIFT_STATUS(0xc42c) bit2 = startcode searching; PARSER_VIDEO_LEVEL
 * (parser +0x90) + PFIFO fetch level (parser +0x10) + STREAM_RD.
 * busy=1 => S1 (parser-core fetch wedged — only the full reset clears it);
 * otherwise S2 (search/shift starvation — a re-anchor could in theory win,
 * but the abandon-and-resync rung covers both classes).
 * Single pr_info: safe from the decode_poll work context.
 */
static void hevc_sm_wall_class(struct codec_hevc *hevc, u32 plcu)
{
	struct amvdec_core *core = hevc->sess->core;
	u32 sc = amvdec_read_dos(core, HEVC_STREAM_CONTROL);
	u32 ss = amvdec_read_dos(core, HEVC_SHIFT_STATUS);
	u32 vl = amvdec_read_parser(core, 0x90);
	u32 fl = amvdec_read_parser(core, 0x10);
	u32 rd = amvdec_read_dos(core, HEVC_STREAM_RD_PTR);
	u32 lvl = amvdec_read_dos(core, HEVC_STREAM_LEVEL);

	if (sc & BIT(1))
		pr_info("hevc-sm: wall S1(busy) sc=%08x ss=%08x vl=%08x fl=%08x lvl=%08x rd=%08x plcu=%08x\n",
			sc, ss, vl, fl, lvl, rd, plcu);
	else
		pr_info("hevc-sm: wall S2(search-starved) sc=%08x ss=%08x vl=%08x fl=%08x lvl=%08x rd=%08x plcu=%08x\n",
			sc, ss, vl, fl, lvl, rd, plcu);
}

/*
 * port13: vendor restore_decode_state equivalent (docs/vendor-rollback.md).
 * On a stall, roll BACKWARD to the last decode-command checkpoint and
 * re-command the same AU: the one maneuver that never asks the search
 * engine (dead on .136 post-park) for help. One retry per picture;
 * escalation to the HW recover ladder is unchanged after that.
 */
static bool hevc_p13_try_rollback(struct codec_hevc *hevc)
{
	struct amvdec_session *sess = hevc->sess;
	struct amvdec_core *core = sess->core;
	struct hevc_frame *tmp, *n;

	if (!hevc->ck_valid || hevc->ck_retry_done)
		return false;
	hevc->ck_retry_done = 1;

	dev_info(core->dev, "hevc-p13: rollback gen=%u->%u poc=%u->%u\n",
		 hevc->pic_gen, hevc->ck_pic_gen, hevc->curr_poc,
		 hevc->ck_curr_poc);

	/* release post-checkpoint garbage frames (vendor "release error
	 * buffer" sweep); keep cur_frame: the retry decodes into it.
	 */
	list_for_each_entry_safe(tmp, n, &hevc->ref_frames_list, list) {
		if (tmp->create_gen <= hevc->ck_pic_gen || tmp == hevc->cur_frame)
			continue;
		if (tmp->vbuf)
			vb2_buffer_done(&tmp->vbuf->vb2_buf,
					VB2_BUF_STATE_QUEUED);
		if (hevc->col_frame == tmp)
			hevc->col_frame = NULL;
		list_del(&tmp->list);
		if (hevc->frames_num)
			hevc->frames_num--;
		kfree(tmp);
	}

	/* restore scalar state (vendor _bak set) */
	hevc->curr_poc = hevc->ck_curr_poc;
	hevc->col_poc = hevc->ck_col_poc;
	hevc->prev_tid0_poc = hevc->ck_prev_tid0_poc;
	hevc->slice_addr = hevc->ck_slice_addr;
	hevc->slice_segment_addr = hevc->ck_slice_segment_addr;

	/* DEC_RESULT_AGAIN: re-command decode of the same AU */
	amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
			 HEVC_NAL_UNIT_CODED_SLICE_SEGMENT);
	hevc_mcu_kick(core);
	amvdec_write_dos(core, HEVC_ASSIST_MBOX0_IRQ_REG, 1);
	hevc->decode_pending = true;
	hevc->poll_stable = 0;
	hevc->lcu_progress = 0;
	/* port14: the retry's follow-up search needs feed continuity
	 * (port13 trace: retry died on RP==WP empty search) — open the
	 * burst bypass and re-arm the pump, same as the recover rung.
	 */
	sess->hevc_sm_burst = 1;
	esparser_rearm_feed(sess);
	schedule_delayed_work(&hevc->decode_poll, msecs_to_jiffies(20));
	return true;
}

/*
 * port20: session silence watchdog. Grind #9 (idr2): a session can park
 * with NOTHING pending — no decode command in flight, no 0e storm, no
 * parse events — and every existing detector needs some activity to
 * escalate from. Three consecutive 2s ticks with zero new parse events
 * AND zero new outputs force the ladder (rollback first, recover after).
 */
static void hevc_sm_silence_tick(struct work_struct *w)
{
	struct codec_hevc *hevc =
		container_of(to_delayed_work(w), struct codec_hevc,
			     silence_watch);
	struct amvdec_session *sess = hevc->sess;
	struct amvdec_core *core = sess->core;

	if (!hevc_vendor_sm || sess->codec_dead)
		return;

	if (hevc->ev_seq == hevc->sm.sw_last_ev &&
	    hevc->outs_done == hevc->sm.sw_last_outs)
		hevc->sm.sw_silent_ticks++;
	else
		hevc->sm.sw_silent_ticks = 0;
	hevc->sm.sw_last_ev = hevc->ev_seq;
	hevc->sm.sw_last_outs = hevc->outs_done;

	if (hevc->sm.sw_silent_ticks >= 3 &&
	    hevc->sm.recovers < HEVC_SM_RECOVER_MAX) {
		hevc->sm.sw_silent_ticks = 0;
		hevc->sm.recovers++;
		dev_info(core->dev,
			 "hevc-sm: silence -> forced rollback/recover %u/%u\n",
			 hevc->sm.recovers, HEVC_SM_RECOVER_MAX);
		if (!hevc_p13_try_rollback(hevc)) {
			hevc_sm_recover(hevc);
			hevc->sm.resync = 1;
			sess->hevc_sm_burst = 1;
		}
	}
	schedule_delayed_work(&hevc->silence_watch, 2 * HZ);
}

/*
 * hevc_sm_reskip: the cheap NAL-skip re-arm rung (freeze-re candidate
 * [2], vh265.c:7361 manual-search idiom): the post-recovery evidence
 * (board 2026-12-18) showed the search engine does NOT reliably
 * auto-resume after the 0xff — zero further parse events, so the
 * resync gate never reached the next IDR. Force one manual
 * search+skip past the stuck boundary: it fires NAL_SEARCH_DONE
 * and pushes the parser forward. Dec-8 ff-reanchor idiom:
 * 0x1 arm, (skip<<4)|0x1, ACTION_DONE+kick, settle, back to auto.
 * Work context only (usleep_range). Called at the tail of
 * hevc_sm_recover() and by the parse-side stall escalation
 * (second-stall policy, vendor spec step 6).
 */
static void hevc_sm_reskip(struct codec_hevc *hevc)
{
	struct amvdec_core *core = hevc->sess->core;

	/* Vendor-faithful re-arm (nalsearch-semantics.md): NAL_SEARCH_CTL
	 * = 0xc means auto-parse + ucode skip-until-IRAP (policy 3,
	 * vh265.c:7182) — the search engine itself drops everything
	 * until the next IDR, which IS our resync-at-IDR gate in HW.
	 * The old manual (skip<<4)|0x1 rung needs a live DEC_STATUS=0x9
	 * responder we do not run, and the 0x4 landing value is
	 * policy-1 (discard until fresh VPS/SPS/PPS — never arrives
	 * mid-GOP, explaining the post-recovery starvation).
	 * Paired ACTION_DONE + MAIN_REQ is the vendor search arm.
	 */
	amvdec_write_dos(core, NAL_SEARCH_CTL, 0xc);
	amvdec_write_dos(core, HEVC_DEC_STATUS_REG, HEVC_ACTION_DONE);
	hevc_mcu_kick(core);
}

/*
 * hevc_vendor_sm recovery rung: the ABANDON-AND-RESYNC core recovery.
 * Extends codec_hevc_p10_recover (the faithful vendor hevc_recover port)
 * with the two levers the vendor ladder lacks but the freeze RE + UIBK
 * findings demand for the parser-core shift-refill wall:
 *   - MEM power-cycle (DOS_MEM_PD_HEVC) AFTER the SW_RESET3 pulse: the
 *     UIBK "register resets don't help" class — the frozen cmd-26
 *     element-read sequencer lives in the core's internal memories;
 *   - uCode reload (loadmc) after the cycle, clocks kept ON.
 * Exact order (hardware rules: AMRISC halted BEFORE SW_RESET3; parser
 * writes only while powered; no STREAM_RD_PTR write while live — the rd
 * reseed happens post-reset with the core halted):
 *   1. amhevc_stop: MPSR=0 + CPSR=0, msleep(20)
 *   2. DOS_SW_RESET3 pulse {3,4,8,11,12,14,15,17,18,19} then 0
 *   3. DOS_MEM_PD_HEVC = 0xffffffff, udelay(500), = 0; re-assert GCLK
 *   4. re-init: parser engine + 37-word cmd-ROM + stream reseed at the
 *      saved rd + esparser PFIFO reset (p10 body)
 *   5. PARSER_ES_CONTROL |= ES_VID_MAN_RD_PTR; PARSER_VIDEO_RP = rd;
 *      clear ES_VID_MAN_RD_PTR (vendor vh265.c:7106/10121 bracket)
 *   6. loadmc (uCode reload — clocks are ON, safe)
 *   7. WAIT_FLAG=1, MBOX1 clr+mask, MPSR boot
 *   8. DEC_STATUS=0xff ACTION_DONE + AMRISC_MAIN_REQ kick
 * Caller holds hevc->lock, work context (msleep OK).
 */
static void hevc_sm_recover(struct codec_hevc *hevc)
{
	struct amvdec_session *sess = hevc->sess;
	struct amvdec_core *core = sess->core;
	u32 s0 = amvdec_read_dos(core, HEVC_STREAM_START_ADDR);
	u32 s1 = amvdec_read_dos(core, HEVC_STREAM_END_ADDR);
	/* Re-anchor to the last known-good AU boundary when known: the
	 * live mid-stall rd sits inside the pseudo-start-code crawl
	 * (post-recovery.md), the parse-done rd is a true NAL edge.
	 */
	u32 rd = hevc->sm.have_good_rd ? hevc->sm.last_good_rd
				       : amvdec_read_dos(core, HEVC_STREAM_RD_PTR);
	u32 wr = amvdec_read_dos(core, HEVC_STREAM_WR_PTR);

	/* port17: ratchet past the killer AU. Grind #3 proof: 26
	 * recoveries all re-anchored to the SAME rd and re-parked on
	 * the same poison picture — perfect livelock, zero
	 * accumulation. When a recovery anchors where the previous one
	 * did, advance the anchor by 2K so successive recoveries march
	 * downstream past the killer AU, bounded by the write pointer
	 * and a 96K total.
	 */
	/* port19: step by the killer AU's own size, not a crawl.
	 * live_rd at recovery time IS the park position — advancing the
	 * anchor to it (plus margin) skips the whole poison AU in one
	 * step. Grind math: idr30 needs ~200K to cross from the park
	 * (AU2-4) to the next IDR (AU30); 2K steps could never make it.
	 */
	{
		u32 live_rd = amvdec_read_dos(core, HEVC_STREAM_RD_PTR);

		if (rd == hevc->sm.last_anchor_rd)
			hevc->sm.anchor_ratchet +=
				(live_rd > rd + SZ_2K) ? (live_rd - rd)
						       : SZ_2K;
		else
			hevc->sm.anchor_ratchet = 0;
	}
	hevc->sm.last_anchor_rd = rd;
	if (hevc->sm.anchor_ratchet > (512 * SZ_1K))
		hevc->sm.anchor_ratchet = 512 * SZ_1K;
	if (hevc->sm.anchor_ratchet &&
	    rd + hevc->sm.anchor_ratchet + SZ_4K < wr) {
		rd += hevc->sm.anchor_ratchet;
		if (hevc->sm.have_good_rd)
			hevc->sm.last_good_rd = rd;
		dev_info(core->dev, "hevc-sm: anchor ratchet ->%08x\n", rd);
	}
	u32 buf = s1 - s0;
	u32 sbc = amvdec_read_dos(core, HEVC_SHIFT_BYTE_COUNT);
	u32 dsz = amvdec_read_dos(core, HEVC_DECODE_SIZE);
	u32 rem = buf ? sbc % buf : 0;
	u32 rdoff = rd - s0;
	u32 nb = sbc - rem + rdoff;
	int i;
	u32 sc_now = amvdec_read_dos(core, HEVC_STREAM_CONTROL);

	/* S1 gate (2026-12-18 late): once the SCRATCH_J guard moved the park
	 * from AU2 (S2, fl=0, engine idle — recovery safe, 20x proven) to
	 * AU4, the SM recovery began HARD-HANGING the bus: SW_RESET3 +
	 * MEM_PD_HEVC cycle against a parser whose stream fetch is still
	 * busy = reset a live AXI master (same class as the Dec-9
	 * 'clearing a live armed engine mid-burst = AXI hard hang' rule).
	 * If fetch-busy, skip the maneuver entirely: the resync watchdog
	 * and caps will end the session gracefully instead.
	 */
	if (sc_now & BIT(1)) {
		pr_info("hevc-sm: S1(fetch-busy sc=%08x) park — recovery skipped, abandon path\n",
			sc_now);
		return;
	}

	if (buf && rem > rdoff)
		nb += buf;
	dev_info(core->dev,
		 "hevc-sm: RECOVER rd=%08x wr=%08x lvl=%08x sbc=%08x->%08x dsz=%08x\n",
		 rd, wr, amvdec_read_dos(core, HEVC_STREAM_LEVEL),
		 sbc, nb, dsz);

	/* 1. amhevc_stop (UIBK rule: MPSR=0 AND CPSR=0 BEFORE SW_RESET3) */
	pr_info("hevc-sm: step1 halt\n");
	amvdec_write_dos(core, HEVC_MPSR, 0);
	amvdec_write_dos(core, HEVC_CPSR, 0);
	msleep(20);

	/* 2. vendor DOS_SW_RESET3 pulse (vh265.c:7131 bit set) */
	pr_info("hevc-sm: step sm-reset3\n");
	amvdec_write_dos(core, DOS_SW_RESET3,
			 BIT(3) | BIT(4) | BIT(8) | BIT(11) | BIT(12) |
			 BIT(14) | BIT(15) | BIT(17) | BIT(18) | BIT(19));
	udelay(200);
	amvdec_write_dos(core, DOS_SW_RESET3, 0);

	/* 3. MEM power-cycle AFTER the reset pulse, BEFORE any reload:
	 * the "register resets don't help" lever (uibk mem-power-cycle
	 * class). Keep clocks ON (DOS_GCLK_EN3 re-asserted right after,
	 * same values as __vdec_hevc_start).
	 */
	pr_info("hevc-sm: step sm-memoff\n");
	amvdec_write_dos(core, DOS_MEM_PD_HEVC, 0xffffffff);
	udelay(500);
	pr_info("hevc-sm: step sm-memon\n");
	amvdec_write_dos(core, DOS_MEM_PD_HEVC, 0);
	amvdec_write_dos(core, DOS_GCLK_EN3, 0xffffffff);

	/* port10 (2026-12-18): the reset/mem-cycle wipes the assist
	 * scratch ADDRESS registers (Dec-10 T6 finding: "SPS/VPS/PPS/RPS
	 * were left 0 after recovery"). With RPM_BUFFER dead, the MCU
	 * writes parsed metadata to a stale address and the host reads
	 * 80008000 fakes forever — the exact post-recovery fake-parse
	 * signature (ev=46 all-fake roll). Re-assert the start-time block.
	 */
	pr_info("hevc-sm: step scratch-restore\n");
	amvdec_write_dos(core, HEVCD_IPP_LINEBUFF_BASE,
			 hevc->workspace_paddr + IPP_OFFSET);
	amvdec_write_dos(core, HEVC_RPM_BUFFER,
			 hevc->workspace_paddr + RPM_OFFSET);
	amvdec_write_dos(core, HEVC_SHORT_TERM_RPS,
			 hevc->workspace_paddr + SH_TM_RPS_OFFSET);
	amvdec_write_dos(core, HEVC_VPS_BUFFER,
			 hevc->workspace_paddr + VPS_OFFSET);
	amvdec_write_dos(core, HEVC_SPS_BUFFER,
			 hevc->workspace_paddr + SPS_OFFSET);
	amvdec_write_dos(core, HEVC_PPS_BUFFER,
			 hevc->workspace_paddr + PPS_OFFSET);
	amvdec_write_dos(core, HEVC_SAO_UP,
			 hevc->workspace_paddr + SAO_UP_OFFSET);
	amvdec_write_dos(core, LMEM_DUMP_ADR,
			 hevc->workspace_paddr + LMEM_OFFSET);

	/* 4. re-init: parser engine + cmd-ROM 37-word reupload (p10 body) */
	amvdec_write_dos(core, HEVC_SHIFT_CONTROL,
			 (3 << 6) | BIT(5) | BIT(2) | BIT(0));
	amvdec_write_dos(core, HEVC_CABAC_CONTROL, 1);
	amvdec_write_dos(core, HEVC_PARSER_CORE_CONTROL, 1);
	amvdec_write_dos(core, HEVC_PARSER_VERSION, 0x5a5a55aa);
	amvdec_write_dos(core, HEVC_PARSER_CMD_WRITE, BIT(16));
	for (i = 0; i < ARRAY_SIZE(vdec_hevc_parser_cmd); ++i)
		amvdec_write_dos(core, HEVC_PARSER_CMD_WRITE,
				 vdec_hevc_parser_cmd[i]);
	amvdec_write_dos(core, HEVC_PARSER_CMD_SKIP_0, PARSER_CMD_SKIP_CFG_0);
	amvdec_write_dos(core, HEVC_PARSER_CMD_SKIP_1, PARSER_CMD_SKIP_CFG_1);
	amvdec_write_dos(core, HEVC_PARSER_CMD_SKIP_2, PARSER_CMD_SKIP_CFG_2);
	amvdec_write_dos(core, HEVC_PARSER_IF_CONTROL,
			 BIT(5) | BIT(2) | BIT(0));

	/* stream regs reseed at the live position (core is halted: the
	 * rd write is only legal post-reset, never on a live parser)
	 */
	amvdec_write_dos(core, HEVC_STREAM_START_ADDR, s0);
	amvdec_write_dos(core, HEVC_STREAM_END_ADDR, s1);
	amvdec_write_dos(core, HEVC_STREAM_RD_PTR, rd);
	amvdec_write_dos(core, HEVC_STREAM_WR_PTR, wr);
	amvdec_write_dos(core, HEVC_STREAM_CONTROL,
			 amvdec_read_dos(core, HEVC_STREAM_CONTROL) |
			 BIT(3) | BIT(0));
	amvdec_write_dos(core, HEVC_STREAM_FIFO_CTL,
			 amvdec_read_dos(core, HEVC_STREAM_FIFO_CTL) |
			 BIT(29));
	amvdec_write_dos(core, HEVC_SHIFT_BYTE_COUNT, nb);

	if (amvdec_read_dos(core, HEVC_DECODE_SIZE) == 0) {
		amvdec_write_dos(core, HEVC_DECODE_SIZE, (dsz - sbc) + nb);
		dev_info(core->dev,
			 "hevc-sm: dsz cleared by reset -> %08x\n",
			 (dsz - sbc) + nb);
	}

	/* esparser PFIFO reset + refetch (proven rung25 recipe) */
	amvdec_write_parser(core, 0x00,
			    amvdec_read_parser(core, 0x00) | BIT(15));
	udelay(50);
	amvdec_write_parser(core, 0x00, 0);
	amvdec_write_parser(core, 0x18, 0);
	amvdec_write_parser(core, 0x1c, 0);
	amvdec_write_parser(core, 0x30, 0xffff);

	/* 5. vendor MAN_RD_PTR bracket (vh265.c:7106-7107 + 10121):
	 * PARSER_ES_CONTROL(+0x5c) bit0 ES_VID_MAN_RD_PTR, write
	 * PARSER_VIDEO_RP(+0x8c) = live rd, clear the bit again.
	 */
	rd = amvdec_read_dos(core, HEVC_STREAM_RD_PTR);
	amvdec_write_parser(core, 0x5c,
			    amvdec_read_parser(core, 0x5c) | BIT(0));
	amvdec_write_parser(core, 0x8c, rd);
	amvdec_write_parser(core, 0x5c,
			    amvdec_read_parser(core, 0x5c) & ~BIT(0));
	if (wr > rd)
		esparser_refetch_region(sess, rd,
					min_t(u32, wr - rd, 128 * SZ_1K));

	/* Feed continuity (feed-audit.md): rebase the queue gate, re-arm
	 * the search IRQ, reschedule the pump — nothing else does after
	 * a mid-session core recovery with outputs suppressed.
	 */
	esparser_rearm_feed(sess);

	codec_hevc_restore_scratch(hevc);
	amvdec_write_dos(core, HEVC_AUX_ADR, hevc->aux_paddr);
	amvdec_write_dos(core, HEVC_AUX_DATA_SIZE,
			 (((SIZE_AUX) >> 4) << 16) | 0);

	amvdec_write_dos(core, HEVC_PARSER_INT_CONTROL,
			 amvdec_read_dos(core, HEVC_PARSER_INT_CONTROL) &
			 0x03ffffff);
	amvdec_write_dos(core, HEVC_PARSER_INT_CONTROL,
			 amvdec_read_dos(core, HEVC_PARSER_INT_CONTROL) |
			 (3 << 29) | BIT(27) | BIT(24) | BIT(22) |
			 BIT(7) | BIT(4) | BIT(0));
	amvdec_write_dos(core, HEVC_SHIFT_STATUS,
			 amvdec_read_dos(core, HEVC_SHIFT_STATUS) |
			 BIT(1) | BIT(0));
	amvdec_write_dos(core, HEVC_DEC_STATUS_REG, 0);

	/* vendor post-recover value: auto-parse + skip-until-IRAP
	 * (0xc, vh265.c:7182) — NOT 0x4 (policy-1 starvation, see
	 * nalsearch-semantics.md) */
	amvdec_write_dos(core, NAL_SEARCH_CTL, 0xc);

	/* 6. reload the uCode: the MEM cycle wiped IMEM (clocks ON) */
	if (hevc_sm_loadmc(hevc))
		dev_warn(core->dev, "hevc-sm: loadmc failed — MCU may be dead\n");

	/* 7. WAIT_FLAG=1, mbox1 clear+mask, boot the MCU */
	amvdec_write_dos(core, HEVC_WAIT_FLAG, 1);
	amvdec_write_dos(core, HEVC_ASSIST_MBOX1_CLR_REG, 1);
	amvdec_write_dos(core, HEVC_ASSIST_MBOX1_FIQ_SEL, 0);
	amvdec_write_dos(core, HEVC_ASSIST_MBOX1_MASK, 1);
	amvdec_write_dos(core, HEVC_ASSIST_MBOX0_CLR_REG, 1);
	amvdec_write_dos(core, HEVC_ASSIST_MBOX0_FIQ_SEL, 0);
	amvdec_write_dos(core, HEVC_ASSIST_MBOX0_MASK, 1);
	amvdec_write_dos(core, HEVC_MPSR, 1);
	udelay(200);

	/* 8. DEC_STATUS=ACTION_DONE + MAIN_REQ: rebooted MCU boots into
	 * its idle-poll and the auto-search resumes; the drop-and-resync
	 * gate in the ISR body discards everything until the next IDR.
	 */
	amvdec_write_dos(core, HEVC_DEC_STATUS_REG, HEVC_ACTION_DONE);
	hevc_mcu_kick(core);
	dev_info(core->dev, "hevc-sm: recovery done, ACTION_DONE kicked\n");

	/* 9. Vendor stage-1 NAL-skip re-arm (freeze-re candidate [2],
	 * vh265.c:7361 manual-search idiom): the post-recovery evidence
	 * (board 2026-12-18) showed the search engine does NOT reliably
	 * auto-resume after the 0xff — zero further parse events, so the
	 * resync gate never reached the next IDR. Force one manual
	 * search+skip past the stuck boundary (hevc_sm_reskip: 0x1 arm,
	 * (skip<<4)|0x1, ACTION_DONE+kick, settle, back to auto).
	 */
	hevc_sm_reskip(hevc);
	dev_info(core->dev, "hevc-sm: post-recovery NAL-skip re-armed\n");
}

/*
 * P11: one-shot PARSER_CMD_FETCH (0xc450) pulse at the parked freeze.
 * Firmware map (docs/mcu-firmware-regmap.md): CMD_FETCH is the ONLY
 * parser-command register the MCU reads (instrs 0x13d/0x2f1, each
 * preceded by LI r?,0x8000). The vendor host code never touches it
 * (no 0x3114 word-addr hit in vh265.c/amhevc.c), so its write
 * semantics are unverified territory — hence the param IS the pulse
 * OR-value (1, 0x8000, ...) to A/B without rebuilds. Log before AND
 * after the write (Dec-8 rule); the post-line is the evidence.
 */
static void codec_hevc_p11_pulse(struct codec_hevc *hevc)
{
	struct amvdec_session *sess = hevc->sess;
	struct amvdec_core *core = sess->core;
	u32 pre = amvdec_read_dos(core, HEVC_PARSER_CMD_FETCH);

	dev_info(core->dev,
		 "hevc-p11: FETCH pulse val=%08x pre fetch=%08x pcst=%08x rd=%08x\n",
		 hevc_p11_fetch, pre,
		 amvdec_read_dos(core, HEVC_PARSER_CMD_STATUS),
		 amvdec_read_dos(core, HEVC_STREAM_RD_PTR));
	amvdec_write_dos(core, HEVC_PARSER_CMD_FETCH,
			 pre | (u32)hevc_p11_fetch);
	udelay(200);
	amvdec_write_dos(core, HEVC_PARSER_CMD_FETCH, pre);
	dev_info(core->dev,
		 "hevc-p11: post fetch=%08x pcst=%08x rd=%08x mpc=%05x intr=%02x st=%02x\n",
		 amvdec_read_dos(core, HEVC_PARSER_CMD_FETCH),
		 amvdec_read_dos(core, HEVC_PARSER_CMD_STATUS),
		 amvdec_read_dos(core, HEVC_STREAM_RD_PTR),
		 amvdec_read_dos(core, 0xcc18),
		 amvdec_read_dos(core, HEVC_MCPU_INTR_REQ),
		 amvdec_read_dos(core, HEVC_DEC_STATUS_REG));
}

/*
 * P12: isolate the proven rung25 esparser PFIFO reset + refetch and apply
 * it at the parked freeze WITHOUT SW_RESET3, MCU halt, or parser re-init.
 * Rationale (tick-46 firmware map): the hot mpc window 0x6e8..0x701 IS the
 * VLD shift-refill loop — the MCU is alive and blocked waiting for the
 * parser to deliver bits. If the PFIFO is starved/stuck (fl=0 with data
 * queued in the vififo), resetting the esparser + refetching [rd, wr)
 * should unstick the fetch without rebooting the MCU. Runs from the
 * decode_poll work context (msleep OK).
 */
static void codec_hevc_p12_pfifo_reset(struct codec_hevc *hevc)
{
	struct amvdec_session *sess = hevc->sess;
	struct amvdec_core *core = sess->core;
	u32 rd = amvdec_read_dos(core, HEVC_STREAM_RD_PTR);
	u32 wr = amvdec_read_dos(core, HEVC_STREAM_WR_PTR);

	/* port7 fetch-idle gate: PFIFO pointer rewrites against a live
	 * stream fetch are the documented AXI hard-hang class (Dec-9
	 * ladder rule; .136 died at 68 s during a burst of 21 resets
	 * with fl=0x7703b8). Skip when the fetch engine is busy.
	 */
	if (amvdec_read_dos(core, HEVC_STREAM_CONTROL) & BIT(1)) {
		pr_info_ratelimited("hevc-p12: fetch-busy, reset skipped\n");
		return;
	}

	dev_info(core->dev,
		 "hevc-p12: PFIFO-reset rd=%08x wr=%08x lvl=%08x fl=%08x pw=%08x pcst=%08x mpc=%05x intr=%02x st=%02x\n",
		 rd, wr, amvdec_read_dos(core, HEVC_STREAM_LEVEL),
		 amvdec_read_parser(core, 0x18),
		 amvdec_read_parser(core, 0x1c),
		 amvdec_read_dos(core, HEVC_PARSER_CMD_STATUS),
		 amvdec_read_dos(core, 0xcc18),
		 amvdec_read_dos(core, HEVC_MCPU_INTR_REQ),
		 amvdec_read_dos(core, HEVC_DEC_STATUS_REG));

	amvdec_write_parser(core, 0x00,
			    amvdec_read_parser(core, 0x00) | BIT(15));
	udelay(50);
	amvdec_write_parser(core, 0x00, 0);
	amvdec_write_parser(core, 0x18, 0);
	amvdec_write_parser(core, 0x1c, 0);
	amvdec_write_parser(core, 0x30, 0xffff);
	amvdec_write_parser(core, 0x8c, rd);
	if (wr > rd)
		esparser_refetch_region(sess, rd,
					min_t(u32, wr - rd, 128 * SZ_1K));

	/* refetch is async (copy engine) — let it land before the
	 * evidence snapshot: fl>0 post means the PFIFO refilled
	 */
	msleep(20);
	dev_info(core->dev,
		 "hevc-p12: post fl=%08x pw=%08x rd=%08x lvl=%08x pcst=%08x mpc=%05x intr=%02x st=%02x\n",
		 amvdec_read_parser(core, 0x18),
		 amvdec_read_parser(core, 0x1c),
		 amvdec_read_dos(core, HEVC_STREAM_RD_PTR),
		 amvdec_read_dos(core, HEVC_STREAM_LEVEL),
		 amvdec_read_dos(core, HEVC_PARSER_CMD_STATUS),
		 amvdec_read_dos(core, 0xcc18),
		 amvdec_read_dos(core, HEVC_MCPU_INTR_REQ),
		 amvdec_read_dos(core, HEVC_DEC_STATUS_REG));
}

static void codec_hevc_parse_silent_wd(struct codec_hevc *hevc)
{
	struct amvdec_session *sess = hevc->sess;
	struct amvdec_core *core = sess->core;

	/* Log BEFORE kick (Dec-8 lesson): the freeze-state snapshot is
	 * the RFC evidence; a post-kick read would show the next state.
	 */
	dev_info(core->dev,
		 "hevc-pswd: SILENT %dms st=%02x intr=%02x pcst=%08x lvl=%08x mpc=%05x rd=%08x wr=%08x q=%d srcq=%d dp=%d rc=%u/%u wf=%08x pis=%08x\n",
		 hevc_pswd_ms,
		 amvdec_read_dos(core, HEVC_DEC_STATUS_REG),
		 amvdec_read_dos(core, HEVC_MCPU_INTR_REQ),
		 amvdec_read_dos(core, HEVC_PARSER_CMD_STATUS),
		 amvdec_read_dos(core, HEVC_STREAM_LEVEL),
		 amvdec_read_dos(core, 0xcc18),
		 amvdec_read_dos(core, HEVC_STREAM_RD_PTR),
		 amvdec_read_dos(core, HEVC_STREAM_WR_PTR),
		 atomic_read(&sess->esparser_queued_bufs),
		 v4l2_m2m_num_src_bufs_ready(sess->m2m_ctx),
		 hevc->decode_pending,
		 hevc->psilent_rescued, hevc->psilent_silent,
		 amvdec_read_dos(core, HEVC_WAIT_FLAG),
		 amvdec_read_dos(core, HEVC_PARSER_INT_CONTROL));
	if (hevc->psilent_n >= 5) {
		/* P11: cheapest untried lever first — one-shot
		 * CMD_FETCH pulse at the parser-core freeze. If it
		 * does not unfreeze, the fresh pswd budget exhausts
		 * again and P10/park follow underneath.
		 */
		if (hevc_p11_fetch && !hevc->p11_n) {
			hevc->p11_n++;
			codec_hevc_p11_pulse(hevc);
			hevc->psilent_n = 0;
			hevc->psilent_ev = hevc->ev_seq;
			schedule_delayed_work(&hevc->decode_poll,
					      msecs_to_jiffies(hevc_pswd_ms));
			return;
		}
		/* P12: PFIFO reset + refetch only — the tick-46 map
		 * says the freeze is a parser read-side stall, so
		 * refill the PFIFO without touching the MCU core.
		 */
		if (hevc_p12_pfifo && !hevc->p12_n) {
			hevc->p12_n++;
			codec_hevc_p12_pfifo_reset(hevc);
			hevc->psilent_n = 0;
			hevc->psilent_ev = hevc->ev_seq;
			schedule_delayed_work(&hevc->decode_poll,
					      msecs_to_jiffies(hevc_pswd_ms));
			return;
		}
		/* P10: before parking forever, spend the one-shot
		 * vendor-style recovery (the vendor's own answer to a
		 * stalled MCU). Keep pswd armed: the re-kick ladder
		 * drives the post-reset boot handshake.
		 */
		if (hevc_p10_recover && !hevc->p10_n) {
			hevc->p10_n++;
			codec_hevc_p10_recover(hevc);
			hevc->psilent_n = 0;
			hevc->psilent_ev = hevc->ev_seq;
			schedule_delayed_work(&hevc->decode_poll,
					      msecs_to_jiffies(hevc_pswd_ms));
			return;
		}
		/* gentle path proven useless on this freeze: disarm
		 * and stay quiet (ladder handoff regressed before —
		 * no shotgunning, Dec-8 rule)
		 */
		hevc->psilent_armed = 0;
		hevc->psilent_silent++;
		dev_info(core->dev, "hevc-pswd: exhausted, park (silent=%u)\n",
			 hevc->psilent_silent);
		return;
	}
	hevc->psilent_n++;
	hevc->psilent_ev = hevc->ev_seq;
	{
		u32 mpc = amvdec_read_dos(core, 0xcc18);

		if (hevc_p4_starve && mpc >= 0x6e8 && mpc <= 0x701) {
			/* P4: MCU sits inside the parser-service halt
			 * window (same class the decode-pending STARVE
			 * path provably recovers): the plain 0x4 re-kick
			 * lands on an already-answered command. Apply the
			 * proven recipe instead: MBOX0 wake + watermark
			 * top-up + decode command, and take over pending
			 * so the v26 arbiter consumes the answer and the
			 * chain continues.
			 */
			dev_info(core->dev,
				 "hevc-pswd: HALT mpc=%05x -> STARVE recipe\n",
				 mpc);
			amvdec_write_dos(core, HEVC_ASSIST_MBOX0_IRQ_REG, 1);
			if (hevc_p7_rebase) {
				/* Vendor vh265_hw_ctx_restore math: map the
				 * shift-engine byte counter onto the current
				 * rd offset in the vififo ring (log BEFORE
				 * write, Dec-8 rule).
				 */
				u32 sbc = amvdec_read_dos(core,
							  HEVC_SHIFT_BYTE_COUNT);
				u32 rd = amvdec_read_dos(core,
							 HEVC_STREAM_RD_PTR);
				u32 s0 = amvdec_read_dos(core,
							 HEVC_STREAM_START_ADDR);
				u32 s1 = amvdec_read_dos(core,
							 HEVC_STREAM_END_ADDR);
				u32 buf = s1 - s0;
				u32 rem = buf ? sbc % buf : 0;
				u32 rdoff = rd - s0;
				u32 nb = sbc - rem + rdoff;

				if (buf && rem > rdoff)
					nb += buf;
				hevc->p7_n++;
				dev_info(core->dev,
					 "hevc-pswd: P7 n=%u sbc %08x->%08x dsz=%08x lvl=%08x rd=%08x buf=%08x\n",
					 hevc->p7_n, sbc, nb,
					 amvdec_read_dos(core,
							 HEVC_DECODE_SIZE),
					 amvdec_read_dos(core,
							 HEVC_STREAM_LEVEL),
					 rd, buf);
				if (buf && nb != sbc)
					amvdec_write_dos(core,
							 HEVC_SHIFT_BYTE_COUNT,
							 nb);
			}
			codec_hevc_config_decode_size(sess);
			amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
					 HEVC_CODED_SLICE_SEGMENT_DAT);
			hevc_mcu_kick(core);
			hevc->decode_pending = true;
			hevc->kick_jiffies = jiffies;
			hevc->kick_poll = hevc->poll_count;
			hevc->poll_stable = 0;
		} else {
			amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
					 HEVC_NAL_UNIT_CODED_SLICE_SEGMENT);
			hevc_mcu_kick(core);
			amvdec_write_dos(core, HEVC_ASSIST_MBOX0_IRQ_REG, 1);
		}
	}
	schedule_delayed_work(&hevc->decode_poll,
			      msecs_to_jiffies(hevc_pswd_ms));
}

/* The old host-driven parse-next: DEC_STATUS=4 + kick + pswd arm. */
static void codec_hevc_parse_next_kick(struct codec_hevc *hevc)
{
	struct amvdec_core *core = hevc->sess->core;

	cancel_delayed_work(&hevc->decode_poll);
	if (!(hevc_h10_sticky && hevc_vendor_mc))
		amvdec_write_dos(core, HEVC_WAIT_FLAG,
				 amvdec_read_dos(core, HEVC_WAIT_FLAG) & ~BIT(1));
	amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
			 HEVC_NAL_UNIT_CODED_SLICE_SEGMENT);
	hevc_mcu_kick(core);
	/* hevc_vendor_sm: parse-next rung — DEC_STATUS=0x4 PAIRED with
	 * MAIN_REQ (vendor vh265.c pairs every DEC_STATUS write).
	 */
	hevc_sm_note_command(hevc, HEVC_NAL_UNIT_CODED_SLICE_SEGMENT,
			     HEVC_SM_SEARCH_ARMED);
	codec_hevc_pswd_arm(hevc);
}

/* P8a: vendor decode-done completion. In reactive (vendor) semantics the
 * MCU chains decode->search on its own and raises the next event; the
 * host must NOT command the next parse. Arm the search-wait and let
 * decode_poll watch ev_seq; FALLBACK to the old kick on silence.
 */
static void codec_hevc_vendor_done(struct codec_hevc *hevc)
{
	struct amvdec_core *core = hevc->sess->core;

	hevc->decode_pending = false;
	hevc->h7_rekick = 0;
	hevc->poll_stable = 0;
	if (!hevc_p8a_swait_ms) {
		codec_hevc_parse_next_kick(hevc);
		return;
	}
	hevc->swait_armed = 1;
	hevc->swait_ev = hevc->ev_seq;
	/* B1: a defer window left over from the previous swait (e.g. an
	 * AUTONOMOUS arrival mid-defer) must not make the first defer of
	 * this window TIMEOUT instantly — reset the deadline at arm.
	 */
	hevc->b1_deadline = 0;
	hevc->a1_extends = 0;	/* A1: fresh no-kick budget per window */
	hevc->swait_deadline = jiffies + msecs_to_jiffies(hevc_p8a_swait_ms);
	dev_info(core->dev, "hevc-pol: P8a SWAIT arm ev=%u (%d ms)\n",
		 hevc->ev_seq, hevc_p8a_swait_ms);
	schedule_delayed_work(&hevc->decode_poll, msecs_to_jiffies(20));
}

/* H7 (RE-loop R3-G-A): the vendor-done gate accepts any 0x5xy level,
 * but nibble 4 means the MCU's last ACKed command was the parse — the
 * decode 5-kick was never consumed and DEC_STATUS still echoes the
 * host's 0x5 command. Treating that as done is the hollow
 * vdone=195/dpb=0 storm class (storm logs: intr=504 st=05 x292;
 * healthy runs: intr=500, 1:1 with outputs). Re-command the decode
 * with the proven wake recipe (MBOX0 doorbell + watermark top-up +
 * DEC_STATUS=5 + MAIN_REQ kick — same trio the decode-pending STARVE
 * path uses). Bounded at 5; on exhaustion fall back to the old done
 * route so worst case is the current behavior, merely delayed.
 */
static bool codec_hevc_h7_rekick(struct codec_hevc *hevc, u32 inq, u32 stq)
{
	struct amvdec_session *sess = hevc->sess;
	struct amvdec_core *core = sess->core;

	if (!hevc_h7_nib4 || (inq & 0x0f) != 4 ||
	    stq != HEVC_CODED_SLICE_SEGMENT_DAT)
		return false;
	if (hevc->h7_rekick >= 5) {
		hevc->h7_rekick = 0;
		dev_info(core->dev, "hevc-h7: exhausted, old done-route\n");
		return false;
	}
	hevc->h7_rekick++;
	dev_info(core->dev,
		 "hevc-h7: stale parse-ack intr=%03x st=%02x -> decode re-kick n=%u\n",
		 inq, stq, hevc->h7_rekick);
	amvdec_write_dos(core, HEVC_ASSIST_MBOX0_IRQ_REG, 1);
	codec_hevc_config_decode_size(sess);
	amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
			 HEVC_CODED_SLICE_SEGMENT_DAT);
	hevc_mcu_kick(core);
	hevc->kick_jiffies = jiffies;
	hevc->kick_poll = hevc->poll_count;
	hevc->poll_stable = 0;
	schedule_delayed_work(&hevc->decode_poll, msecs_to_jiffies(20));
	return true;
}

/* B1: the named MCU re-serve spin windows (RE ticks 20-21, blob_12 CFG
 * model; mpc = DOS 0xcc18 — the same read the pswd SILENT line does,
 * proven safe inside an active session).
 */
static bool codec_hevc_b1_in_spin(u32 mpc)
{
	return (mpc >= 0x1d5 && mpc <= 0x1e5) ||	/* CMD_FETCH parse-service re-serve */
	       (mpc >= 0x3e6 && mpc <= 0x3f5) ||	/* STREAM_RD-ack handler re-serve */
	       (mpc >= 0x6e8 && mpc <= 0x701);		/* VLD shift-refill halt window */
}

static void codec_hevc_decode_poll(struct work_struct *w)
{
	struct codec_hevc *hevc = container_of(to_delayed_work(w),
					       struct codec_hevc,
					       decode_poll);
	struct amvdec_session *sess = hevc->sess;
	struct amvdec_core *core = sess->core;
	u32 st, plcu;

	if (sess->codec_dead)
		return;

	while (!mutex_trylock(&hevc->lock)) {
		unsigned long ow = (unsigned long)atomic_long_read(&hevc->lock.owner) & ~7UL;
		static unsigned long last_ow_print;

		if (ow != last_ow_print) {
			last_ow_print = ow;
			dev_warn(core->dev, "poll: hevc->lock owner %px (%s)\n",
				 (void *)ow,
				 ow ? ((struct task_struct *)ow)->comm : "none");
		}
		usleep_range(2000, 3000);
	}
	/* hevc_vendor_sm: parse-side stall detector — SECOND-STALL
	 * POLICY (vendor spec step 6). In the resync window
	 * (sm.resync && !decode_pending) the decode-side LCU detector
	 * below never arms, so watch the parse-done heartbeat
	 * (sm.last_parse_ev/ts, recorded in the ISR body) instead: no
	 * new parse event for >2*HEVC_SM_STALL_MS (two 200 ms poll
	 * ticks) escalates — first a cheap NAL-skip re-skip, and if a
	 * re-skip was already tried for THIS episode, the full
	 * hevc_sm_recover() (counts toward HEVC_SM_RECOVER_MAX/session;
	 * beyond it amvdec_abort, same policy as the decode side).
	 * Re-skips are capped at HEVC_SM_RESKIP_MAX/episode. Any new
	 * parse event resets the episode. Placed early and re-arming
	 * its own 200 ms tick so the watchdog keeps running even after
	 * the psilent ladder parks (the observed dead-air -> teardown
	 * gap). hevc_vendor_sm=0: block inert.
	 */
	if (hevc_vendor_sm && hevc->sm.resync && !hevc->decode_pending) {
		if (hevc->ev_seq != hevc->sm.last_parse_ev) {
			/* progress: new episode */
			hevc->sm.last_parse_ev = hevc->ev_seq;
			hevc->sm.last_parse_ts = jiffies;
			hevc->sm.parse_stuck = 0;
			hevc->sm.reskips = 0;
		} else if (time_after(jiffies,
				     hevc->sm.last_parse_ts +
				     msecs_to_jiffies(2 * HEVC_SM_STALL_MS)) &&
			   ++hevc->sm.parse_stuck >= HEVC_SM_STALL_COUNT) {
			hevc->sm.parse_stuck = 0;
			hevc->sm.last_parse_ts = jiffies;
			if (hevc->sm.reskips == 0 &&
			    hevc->sm.reskips < HEVC_SM_RESKIP_MAX) {
				hevc->sm.reskips++;
				dev_info(core->dev,
					 "hevc-sm: parse-stall -> reskip %u/%u\n",
					 hevc->sm.reskips,
					 HEVC_SM_RESKIP_MAX);
				hevc_sm_reskip(hevc);
			} else {
				if (hevc->sm.recovers >=
				    HEVC_SM_RECOVER_MAX) {
					dev_info(core->dev,
						 "hevc-sm: recover cap %u reached -> abort\n",
						 HEVC_SM_RECOVER_MAX);
					amvdec_abort(sess);
					goto unlock;
				}
				hevc->sm.recovers++;
				dev_info(core->dev,
					 "hevc-sm: parse-stall -> recover %u/%u\n",
					 hevc->sm.recovers,
					 HEVC_SM_RECOVER_MAX);
				hevc->poll_stable = 0;
				hevc->lcu_progress = 0;
				if (!hevc_p13_try_rollback(hevc)) {
				hevc_sm_recover(hevc);
				hevc->sm.resync = 1;
				/* Round-3 resync burst feed: open the
				 * hevc_feed_cap bypass for the whole
				 * resync window (rearm_feed already set
				 * it inside hevc_sm_recover; this keeps
				 * the invariant resync==1 => burst==1).
				 */
				sess->hevc_sm_burst = 1;
				/* fresh episode: the recover's own
				 * re-skip (step 9) gets a full window
				 */
				hevc->sm.reskips = 0;
				hevc->sm.parse_stuck = 0;
				hevc->sm.last_parse_ev = hevc->ev_seq;
				hevc->sm.last_parse_ts = jiffies;
				/* keep the boot handshake watched */
				codec_hevc_pswd_arm(hevc);
				}
			}
		}
		schedule_delayed_work(&hevc->decode_poll,
				      msecs_to_jiffies(HEVC_SM_STALL_MS));
	}
	/* P8a: search-wait in progress (decode done, awaiting the MCU's
	 * autonomous next event). ev_seq moved => AUTONOMOUS; deadline
	 * => FALLBACK with the old host kick.
	 */
	if (hevc->swait_armed) {
		if (hevc->ev_seq != hevc->swait_ev) {
			hevc->swait_armed = 0;
			hevc->swait_autonomous++;
			dev_info(core->dev,
				 "hevc-pol: P8a AUTONOMOUS ev=%u aut=%u fb=%u\n",
				 hevc->ev_seq, hevc->swait_autonomous,
				 hevc->swait_fallback);
			schedule_delayed_work(&hevc->decode_poll,
					      msecs_to_jiffies(20));
			goto unlock;
		}
		if (time_after(jiffies, hevc->swait_deadline)) {
			/* A1: reactive mode — the vendor never commands
			 * the next parse after decode-done; extend the
			 * search-wait instead of kicking. Bounded: after
			 * hevc_a1_nokick extensions fall through to the
			 * old FALLBACK kick (behavior floor).
			 */
			if (hevc_a1_nokick &&
			    hevc->a1_extends < hevc_a1_nokick) {
				hevc->a1_extends++;
				hevc->swait_deadline = jiffies +
					msecs_to_jiffies(hevc_p8a_swait_ms);
				dev_info(core->dev,
					 "hevc-a1: no-kick extend %u/%u ev=%u aut=%u fb=%u\n",
					 hevc->a1_extends, hevc_a1_nokick,
					 hevc->ev_seq, hevc->swait_autonomous,
					 hevc->swait_fallback);
				schedule_delayed_work(&hevc->decode_poll,
						      msecs_to_jiffies(20));
				goto unlock;
			}
			if (hevc_b1_mpcgate) {
				u32 mpc = amvdec_read_dos(core, 0xcc18);

				if (codec_hevc_b1_in_spin(mpc)) {
					if (!hevc->b1_deadline)
						hevc->b1_deadline = jiffies +
							msecs_to_jiffies(hevc_b1_wait_ms);
					if (!time_after(jiffies, hevc->b1_deadline)) {
						hevc->b1_defers++;
						dev_info(core->dev,
							 "hevc-b1: mpc=%05x in re-serve spin -> defer parse-next n=%u\n",
							 mpc, hevc->b1_defers);
						schedule_delayed_work(&hevc->decode_poll,
								      msecs_to_jiffies(20));
						goto unlock;
					}
					hevc->b1_timeout_kicks++;
					dev_info(core->dev,
						 "hevc-b1: TIMEOUT kick mpc=%05x still-in-spin tout=%u exit=%u\n",
						 mpc, hevc->b1_timeout_kicks,
						 hevc->b1_exit_kicks);
				} else {
					hevc->b1_exit_kicks++;
					dev_info(core->dev,
						 "hevc-b1: EXIT kick mpc=%05x exit=%u tout=%u\n",
						 mpc, hevc->b1_exit_kicks,
						 hevc->b1_timeout_kicks);
				}
				hevc->b1_deadline = 0;
			}
			hevc->swait_armed = 0;
			hevc->swait_fallback++;
			dev_info(core->dev,
				 "hevc-pol: P8a FALLBACK intr=%03x st=%02x aut=%u fb=%u -> parse next\n",
				 amvdec_read_dos(core, HEVC_MCPU_INTR_REQ),
				 amvdec_read_dos(core, HEVC_DEC_STATUS_REG),
				 hevc->swait_autonomous, hevc->swait_fallback);
			/* hevc_vendor_sm: bounded wait-for-consume
			 * checkpoint before the fallback parse kick
			 * (work context). Verify-only: the kick proceeds
			 * regardless (no gating).
			 */
			hevc_sm_wait_consumed(hevc);
			codec_hevc_parse_next_kick(hevc);
			goto unlock;
		}
		schedule_delayed_work(&hevc->decode_poll,
				      msecs_to_jiffies(20));
		goto unlock;
	}
	/* Vendor mc (v25): decode-done arrives as MCPU_INTR_REQ
	 * (0x50<<4)|cmd while we poll; the ISR live-read window misses
	 * it. Consume it here: any 0x5xy while a decode is pending
	 * completes the picture (ans nibble records which command was
	 * answered: 4 = parse re-ack, 5 = decode done — both mean the
	 * MCU is now idle and owed the next parse).
	 */
	if (hevc_vendor_mc && hevc->decode_pending) {
		u32 inq = amvdec_read_dos(core, HEVC_MCPU_INTR_REQ);

		if ((inq & 0xff0) == 0x500) {
			hevc_h8_note(core->dev, 2,
				     amvdec_read_dos(core, HEVC_DEC_STATUS_REG));
			if (codec_hevc_h7_rekick(
				    hevc, inq,
				    amvdec_read_dos(core,
						    HEVC_DEC_STATUS_REG)))
				goto unlock;
			dev_info(core->dev, "hevc-pol: vendor done intr=%03x st=%02x wf=%08x\n",
		inq, amvdec_read_dos(core, HEVC_DEC_STATUS_REG),
		amvdec_read_dos(core, HEVC_WAIT_FLAG));
			codec_hevc_vendor_done(hevc);
			goto unlock;
		}
	}
	if (!hevc->decode_pending) {
		/* P3(b): parked parse-ack. The vendor mc answers the
		 * parse-next with INTR_REQ=0x5x4 LEVEL and NO mbox1
		 * pulse (the pic-30 wall: while parked nobody reads
		 * it => 40 s silence). Consume it here and route
		 * through the exact ISR parse-done tail (strobe wait +
		 * fetch_rpm + decode command). The level is NOT
		 * cleared by the decode kick (tick-26 evidence: kick
		 * log still reads intr=504 at +136 ms) — parked_gen
		 * prevents re-consuming the same stuck level.
		 * parked_gen also prevents double-consumption when the
		 * body exits without setting decode_pending (dst-park
		 * / keyframe-skip paths).
		 * P5: nibble 6 (vendor SLICE_DECODING event class) is
		 * a second parse-answer flavor seen at the pic-31 wall
		 * (intr=506 st=04 pcst=fc000000 mpc~0x1dc: MCU alive
		 * in idle-poll, rd advanced, awaiting the decode
		 * command). Same st=04 payload, same parse-done tail
		 * route — the body branches on dec_status only.
		 */
		if (hevc_vendor_mc && hevc->psilent_armed &&
		    !hevc->recheck_n) {
			u32 inq = amvdec_read_dos(core, HEVC_MCPU_INTR_REQ);
			u32 stq = amvdec_read_dos(core, HEVC_DEC_STATUS_REG);
			u32 rd_now = amvdec_read_dos(core, HEVC_STREAM_RD_PTR);
			bool by_gen = hevc->parked_gen != hevc->ev_seq;
			bool by_rd = hevc_p9_rd && hevc->parked_rd != rd_now;

			hevc_h8_note(core->dev, 1, stq);
			if ((by_gen || by_rd) &&
			    (inq & 0xff0) == 0x500 &&
			    ((inq & 0x0f) == 4 ||
			     (hevc_p5_nib6 && (inq & 0x0f) == 6)) &&
			    stq <= 0x27 &&
			    stq != HEVC_SLICE_SEGMENT_DONE &&
			    stq != HEVC_CODED_SLICE_SEGMENT_DAT) {
				if (by_rd && !by_gen)
					hevc->p9_acks++;
				dev_info(core->dev,
					 "hevc-pol: PARKED-ACK intr=%03x st=%02x rk=%d wf=%08x rd=%08x fresh=%s p9=%u -> parse-done\n",
					 inq, stq, hevc->psilent_n,
					 amvdec_read_dos(core, HEVC_WAIT_FLAG),
					 rd_now,
					 by_gen && by_rd ? "gen+rd" :
					 by_gen ? "gen" : "rd",
					 hevc->p9_acks);
				hevc->isr_mb1 = 1;
				hevc->isr_mb0 = 0;
				hevc->isr_intr = inq;
				hevc->isr_dec_status = stq;
				codec_hevc_isr_body(sess);
				hevc->parked_gen = hevc->ev_seq;
				hevc->parked_rd = rd_now;
				goto unlock;
			}
		}
		/* Output inactivity watchdog (runs while parked): the
		 * reorder gate holds every frame while decode keeps
		 * producing -> capture pool drains -> session parks
		 * forever. After 300 ms of hold, force-output.
		 */
		if (hevc->out_hold && hevc->out_jiffies &&
		    time_after(jiffies, hevc->out_jiffies + msecs_to_jiffies(300))) {
			dev_info(core->dev, "hevc-pol: out-wd flush\n");
			hevc->out_jiffies = 0;
			codec_hevc_show_frames(sess);
		}
		if (hevc->out_hold)
			schedule_delayed_work(&hevc->decode_poll,
					      msecs_to_jiffies(150));
		/* Parse-silence watchdog (P3a): the parse-next 4-kick
		 * may land on an MCU that never answers (the pic-31
		 * wall: 40 s of total kernel silence, no watchdog armed
		 * because decode_pending=false parks this poll).
		 * Log-before-kick, count rescue outcomes, no shotgun.
		 */
		if (hevc->psilent_armed && !hevc->recheck_n) {
			if (hevc->ev_seq != hevc->psilent_ev) {
				if (hevc->psilent_n) {
					hevc->psilent_rescued++;
					dev_info(core->dev,
						 "hevc-pswd: RESCUE ev=%d after %d re-kicks (rescued=%u)\n",
						 hevc->ev_seq, hevc->psilent_n,
						 hevc->psilent_rescued);
				}
				hevc->psilent_armed = 0;
			} else {
				codec_hevc_parse_silent_wd(hevc);
			}
		}
		/* recheck armed after a poll-detected decode-done: if no
		 * parse event arrived, the MCU missed our 4-kick; retry
		 * patiently, alternating parse-kick vs search-kick.
		 */
		if (hevc->recheck_n && hevc->ev_seq == hevc->recheck_ev) {
			u32 st_r = amvdec_read_dos(core, HEVC_DEC_STATUS_REG);

			if (hevc->recheck_n % 10 == 1)
				dev_info(core->dev,
					 "hevc-pol: retry %d st=%02x intr=%02x wr=%08x rd=%08x lvl=%08x q=%d pf=%08x/%08x pc=%08x usage=%d srcq=%d fl=%08x pm=%08x ps=%08x pis=%08x\n",
					 hevc->recheck_n, st_r,
					 amvdec_read_dos(core, HEVC_MCPU_INTR_REQ),
					 amvdec_read_dos(core, HEVC_STREAM_WR_PTR),
					 amvdec_read_dos(core, HEVC_STREAM_RD_PTR),
					 amvdec_read_dos(core, HEVC_STREAM_LEVEL),
					 atomic_read(&sess->esparser_queued_bufs),
					 amvdec_read_parser(core, 0x18),
					 amvdec_read_parser(core, 0x1c),
					 amvdec_read_parser(core, 0x00),
					 sess->fmt_out->vdec_ops->vififo_level(sess),
					 v4l2_m2m_num_src_bufs_ready(sess->m2m_ctx),
					 amvdec_read_parser(core, 0x10),
					 amvdec_read_parser(core, 0x60),
					 amvdec_read_parser(core, 0xc0),
					 amvdec_read_dos(core,
							 HEVC_PARSER_INT_STATUS));
			if (hevc->recheck_n > 400) {
				/* unrecoverable wedge: fail the session
				 * cleanly instead of spinning
				 */
				hevc->recheck_n = 0;
				amvdec_abort(sess);
				goto unlock;
			}
			if (st_r == 0xff) {
				/* ff = MCU alive but REJECTS the slice at
				 * rd (parser bit-pos misaligned): re-kicking
				 * the same position just re-ffs. Re-anchor
				 * the search to the NEXT start code first
				 * (vendor manual NAL search), then command.
				 */
				hevc->ff_n++;
				if (hevc->ff_n == 1 ||
				    (hevc->ff_n <= 61 && hevc->ff_n % 10 == 1)) {
					/* ff = MCU rejects the slice at rd:
					 * its bit position is misaligned
					 * mid-picture. Re-kicking or NAL-skipping
					 * same-position just re-ffs. Jump
					 * straight to the vendor full-recovery
					 * rung (25): HW-reset the HEVC block,
					 * reboot uCode, rewind rd to the saved
					 * picture start (decode_idx_bak).
					 */
					hevc->recheck_n = 24;
					hevc->wait_keyframe = 1;
					/* one recovery per picture: a
					 * second ff on the same pic means
					 * the picture itself is hostile —
					 * drop the rewind anchor so the
					 * next recovery searches forward
					 * instead of looping backwards
					 */
					if (hevc->recovered_pic == hevc->pic_start_rd)
						hevc->pic_start_rd = 0;
					hevc->recovered_pic = hevc->pic_start_rd;
					/* Theory-7 probe: MCU idles in its
					 * parser-IRQ path (0xc484 read, 0xf040
					 * ack at uCode 0x3fc). A stuck status
					 * bit there loops the MCU in the
					 * handler forever. W1C it and mirror
					 * the ack before escalating.
					 */
					{
						u32 pis = amvdec_read_dos(core,
							HEVC_PARSER_INT_STATUS);

						if (pis) {
							amvdec_write_dos(core,
								     HEVC_PARSER_INT_STATUS,
								     pis);
							/* NO write to 0xf040: undocumented
							 * DOS reg, suspected cause of a
							 * hard hang (watchdog reboot)
							 */
							dev_info(core->dev,
								 "hevc-pol: pis W1C %08x\n",
								 pis);
						}
					}
					dev_info(core->dev, "hevc-pol: ff -> full recover n=%d rd=%08x pic=%08x\n",
						 hevc->ff_n,
						 amvdec_read_dos(core, HEVC_STREAM_RD_PTR),
						 hevc->pic_start_rd);
					schedule_delayed_work(&hevc->decode_poll,
							      msecs_to_jiffies(5));
					goto unlock;
				}
				/* Stream starved but gst still has src
				 * buffers queued: the fed-but-not-output
				 * counter is inflated by frames that
				 * will now complete in one burst —
				 * re-anchor it to the live queue so the
				 * feed gate reopens.
				 */
				u32 srcq_n = v4l2_m2m_num_src_bufs_ready(sess->m2m_ctx);
				u32 lvl_now = amvdec_read_dos(core, HEVC_STREAM_LEVEL);

				/* Stream empty while gst still holds src
				 * buffers and MCU polls alive (mpc~0x3ed):
				 * the feed chain lost its last kick —
				 * re-schedule it every ladder pass.
				 */
				if (lvl_now < SZ_1K && srcq_n > 0) {
					sess->esparser_force_pending = 1;
					schedule_delayed_work(&sess->esparser_queue_work, 0);
				}
				/* Tail of stream reached with everything
				 * fed: DPB holds pictures awaiting a
				 * next-picture boundary that never comes
				 * (garbage reorder window). Flush them so
				 * capture bufs recycle and q unwedges.
				 */
				if (lvl_now < SZ_1K && srcq_n == 0 &&
				    atomic_read(&sess->esparser_queued_bufs) <= 1 &&
				    hevc->frames_num > 0 && !hevc->tail_flushed) {
					struct hevc_frame *ff, *ffn;

					hevc->tail_flushed = 1;
					if (atomic_read(&sess->esparser_queued_bufs) > 0)
						atomic_dec(&sess->esparser_queued_bufs);
					dev_info(core->dev, "hevc-pol: tail flush dpb=%u\n",
						 hevc->frames_num);
					list_for_each_entry_safe(ff, ffn,
								 &hevc->ref_frames_list, list) {
						if (ff->vbuf && ff->show) {
							amvdec_dst_buf_done_offset(sess, ff->vbuf,
										   ff->offset,
										   V4L2_FIELD_NONE,
										   false);
							ff->show = 0;
							ff->output_mark = 0;
						}
						if (!ff->referenced) {
							list_del(&ff->list);
							kfree(ff);
							hevc->frames_num--;
						}
					}
					schedule_delayed_work(&sess->esparser_queue_work, 0);
					/* stream truly done: stop the
					 * retry storm; new QBUF data will
					 * re-arm via buf_queue/resume
					 */
					hevc->recheck_n = 0;
					goto unlock;
				}
				if (lvl_now < 64 * SZ_1K && srcq_n > 0 &&
				    atomic_read(&sess->esparser_queued_bufs) > (int)srcq_n + 8) {
					atomic_set(&sess->esparser_queued_bufs, (int)srcq_n);
					schedule_delayed_work(&sess->esparser_queue_work, 0);
					dev_info(core->dev, "hevc-pol: rebaseline q=%d lvl=%u\n",
						 srcq_n, lvl_now);
				}
				/* MCU parked with an empty command
				 * register: our 4-kick was swallowed.
				 * Re-arm parse + decode command and
				 * ring the doorbell that actually
				 * reaches this sleep.
				 */
				dev_info(core->dev, "hevc-pre4: mcu_said st=%02x intr=%02x\n",
					 amvdec_read_dos(core, HEVC_DEC_STATUS_REG),
					 amvdec_read_dos(core, HEVC_MCPU_INTR_REQ));
				amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
						 HEVC_NAL_UNIT_CODED_SLICE_SEGMENT);
				/* mpc=0x700 + pc==0: the uCode waits at
				 * its parser-service halt for a fetch
				 * event that no armed engine will ever
				 * send. Re-arm the fetch engine over
				 * the live stream region (same command
				 * esparser_write_data uses) so the
				 * awaited event fires.
				 */
				if (amvdec_read_dos(core, 0xcc18) >= 0x6fe &&
				    amvdec_read_dos(core, 0xcc18) <= 0x701) {
					u32 lvl = amvdec_read_dos(core, HEVC_STREAM_LEVEL);

					if (lvl > 64)
						esparser_refetch_region(sess,
							amvdec_read_dos(core, HEVC_STREAM_RD_PTR),
							min_t(u32, lvl, 128 * SZ_1K));
					dev_info(core->dev, "hevc-pol: ff refetch lvl=%u\n", lvl);
				}
				/* port12: ff-storm dialect of the
				 * stuck-rd livelock (port11 trace: 122
				 * re-kicks at rd=2a2eb400, MCU answering
				 * ff to every one). Same escape as the
				 * 0e path: after 20 consecutive kicks at
				 * an unchanged rd, hand to the HW
				 * skip-until-IRAP engine instead of
				 * kicking into the void.
				 */
				bool ff_escaped = false;

				if (hevc_vendor_sm) {
					u32 rd_ff = amvdec_read_dos(core,
								    HEVC_STREAM_RD_PTR);

					if (rd_ff == hevc->sm.last_rescue_rd)
						hevc->sm.same_rd_streak++;
					else
						hevc->sm.same_rd_streak = 0;
					hevc->sm.last_rescue_rd = rd_ff;
					if (hevc->sm.same_rd_streak >= 20) {
						hevc->sm.same_rd_streak = 0;
						dev_info(core->dev,
							 "hevc-pol: ff stuck rd=%08x -> reskip\n",
							 rd_ff);
						hevc_sm_reskip(hevc);
						ff_escaped = true;
					}
				}
				if (!ff_escaped) {
					hevc_mcu_kick(core);
					amvdec_write_dos(core, HEVC_ASSIST_MBOX0_IRQ_REG, 1);
				}
				if (hevc->recheck_n % 10 == 2)
					dev_info(core->dev, "hevc-pol: ff re-kick n=%d lvl=%08x q=%d mpc=%05x mpsr=%08x rd=%08x\n",
						 hevc->recheck_n,
						 amvdec_read_dos(core, HEVC_STREAM_LEVEL),
						 atomic_read(&sess->esparser_queued_bufs),
						 amvdec_read_dos(core, 0xcc18),
						 amvdec_read_dos(core, HEVC_MPSR),
						 amvdec_read_dos(core, HEVC_STREAM_RD_PTR));
			}
			/* Parse/decode-phase stuck engine: pc armed
			 * unchanged for 8 ladder passes with a full
			 * vififo => fetch deadlocked (vrp=0 corruption
			 * class). Release, re-anchor RP to live rd,
			 * re-arm delivery. Was present in the historic
			 * 135-frame run.
			 */
			{
				u32 pc_l = amvdec_read_parser(core, 0x00);

				if ((pc_l & 0x33) && pc_l == hevc->poll_pc)
					hevc->pc_stable++;
				else {
					hevc->poll_pc = pc_l;
					hevc->pc_stable = 0;
				}
				if ((pc_l & 0x33) && hevc->pc_stable >= 4 &&
				    amvdec_read_dos(core, HEVC_STREAM_LEVEL) > SZ_64K) {
					u32 lvl_r2 = amvdec_read_dos(core, HEVC_STREAM_LEVEL);

					dev_info(core->dev, "hevc-pol: ladder release pc=%02x st=%02x vrp=%08x\n",
						 pc_l, st_r, amvdec_read_parser(core, 0x8c));
					amvdec_write_parser(core, 0x00, 0);
					hevc->pc_stable = 0;
					amvdec_write_parser(core, 0x8c,
							    amvdec_read_dos(core,
									    HEVC_STREAM_RD_PTR));
					esparser_refetch_region(sess,
						amvdec_read_dos(core, HEVC_STREAM_RD_PTR),
						min_t(u32, lvl_r2, 128 * SZ_1K));
					hevc_mcu_kick(core);
					amvdec_write_dos(core, HEVC_ASSIST_MBOX0_IRQ_REG, 1);
				}
			}
			if (amvdec_read_dos(core, HEVC_MCPU_INTR_REQ) & 0x02) {
				/* MCU awaiting parser data (AMRISC_PARSER_REQ).
				 * NEVER esparser_force_feed here: we hold
				 * hevc->lock and the feed takes sess->lock,
				 * while esparser_queue_all_src takes them in
				 * the opposite order (AB-BA wedge with an
				 * 'invisible' mutex holder). Defer the feed
				 * to the work that uses the safe order.
				 */
				u32 lvl_r = amvdec_read_dos(core, HEVC_STREAM_LEVEL);

				sess->esparser_force_pending = 1;
				schedule_delayed_work(&sess->esparser_queue_work, 0);
				/* Data already in the vififo but the
				 * search engine is off (pc START clear):
				 * re-arm the fetch over the live region.
				 * Register-only, no sess->lock: safe
				 * under hevc->lock.
				 */
				/* Re-arm fetch only when the search
				 * engine is OFF (START clear): re-arming
				 * a live fetch aborts AXI and hard-hangs
				 * the bus (watchdog reboot observed).
				 */
				if (lvl_r > 64 &&
				    !(amvdec_read_parser(core, 0x00) & 0x01))
					esparser_refetch_region(sess,
						amvdec_read_dos(core, HEVC_STREAM_RD_PTR),
						min_t(u32, lvl_r, 128 * SZ_1K));
				dev_info(core->dev, "hevc-pre4: mcu_said st=%02x intr=%02x\n",
					 amvdec_read_dos(core, HEVC_DEC_STATUS_REG),
					 amvdec_read_dos(core, HEVC_MCPU_INTR_REQ));
				amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
						 HEVC_NAL_UNIT_CODED_SLICE_SEGMENT);
				hevc_mcu_kick(core);
			}
			if (hevc->recheck_n == 2) {
				/* vendor error path rings MBOX0 to wake the
				 * MCU's wait loop; our ladder only ever used
				 * MBOX1. Ring MBOX0 once per wedge.
				 */
				amvdec_write_dos(core, HEVC_ASSIST_MBOX0_IRQ_REG,
						 1);
				dev_info(core->dev, "hevc-pol: mbox0 doorbell\n");
			}
			if (hevc->recheck_n == 8 && hevc->frames_num >= 15) {
				/* DPB genuinely full (pool size): force-output
				 * pending frames so capture buffers recycle.
				 * With working output-matching this rarely
				 * fires; flushing a healthy DPB earlier only
				 * destroyed refs the MCU needed next.
				 */
				struct hevc_frame *f, *n;

				list_for_each_entry_safe(f, n, &hevc->ref_frames_list, list) {
					if (f->vbuf && f->show) {
						amvdec_dst_buf_done_offset(sess, f->vbuf,
									   f->offset,
									   V4L2_FIELD_NONE,
									   false);
						list_del(&f->list);
						kfree(f);
						continue;
					}
					f->referenced = 0;
				}
				dev_info(core->dev, "hevc-pol: dpb flush\n");
			}
			if (hevc->recheck_n == 3) {
				/* esparser search engine halted (pc bit0
				 * clear, fetch idle) while MCU waits for
				 * the next start code: restart the search
				 * at the live rd position
				 */
				esparser_restart_search(sess,
							amvdec_read_dos(core, HEVC_STREAM_RD_PTR));
			}
			if (hevc->recheck_n == 5) {
				/* deferred force: the feed work will
				 * force one buffer under the correct
				 * lock order (see esparser_queue_all_src)
				 */
				sess->esparser_force_pending = 1;
				schedule_delayed_work(&sess->esparser_queue_work, 0);
			}
			if (hevc->recheck_n == 10 || hevc->recheck_n == 30) {
				/* vendor restore_decode_state: reprogram
				 * stream regs and re-enable fetch engine
				 */
				amvdec_write_dos(core, HEVC_STREAM_CONTROL,
						 amvdec_read_dos(core, HEVC_STREAM_CONTROL) &
						 ~BIT(0));
				amvdec_write_dos(core, HEVC_STREAM_START_ADDR,
						 sess->vififo_paddr);
				amvdec_write_dos(core, HEVC_STREAM_END_ADDR,
						 sess->vififo_paddr + sess->vififo_size);
				amvdec_write_dos(core, HEVC_STREAM_CONTROL,
						 amvdec_read_dos(core, HEVC_STREAM_CONTROL) |
						 BIT(0));
				amvdec_write_dos(core, HEVC_STREAM_FIFO_CTL,
						 amvdec_read_dos(core, HEVC_STREAM_FIFO_CTL) |
						 BIT(29));
			}
			if (hevc->recheck_n == 30) {
				/* safe stream-end marker: ask the esparser
				 * to append its padded start code by
				 * re-queueing; never poke WR by hand (a
				 * bogus WR value wedges the AXI bus)
				 */
				schedule_delayed_work(&sess->esparser_queue_work, 0);
			}
			if (hevc->recheck_n == 40) {
				/* Parser search stalled (MCU sits at the
				 * stream end with the whole clip in the
				 * vififo): issue a vendor manual NAL
				 * search with skip-0 to re-anchor at the
				 * next start code, then resume auto mode.
				 */
				amvdec_write_dos(core, NAL_SEARCH_CTL, 0x1);
				amvdec_write_dos(core, NAL_SEARCH_CTL,
						 (0 << 4) | 0x1);
				amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
						 HEVC_ACTION_DONE);
				hevc_mcu_kick(core);
				usleep_range(500, 800);
				amvdec_write_dos(core, NAL_SEARCH_CTL, 0x4);
				dev_info(core->dev, "hevc-pol: nal-search reanchor\n");
			}
			if (hevc->recheck_n >= 45 && (hevc->recheck_n - 45) % 10 == 0) {
				/* vendor DISCARD_NAL escape: tell the uCode
				 * to throw away the current NAL and search
				 * on — the wedge is a firmware-hostile slice.
				 * Repeat every 10 retries to chew through
				 * multiple bad NALs.
				 */
				amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
						 0xf0);
				hevc_mcu_kick(core);
			}
			if (hevc->recheck_n == 35) {
				/* vendor manual-NAL-search escape: switch
				 * the parser to manual mode, skip the NAL
				 * that wedged it, resume auto search
				 */
				amvdec_write_dos(core, NAL_SEARCH_CTL, 0x1);
				amvdec_write_dos(core, NAL_SEARCH_CTL,
						 (1 << 4) | 0x1);
				amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
						 HEVC_ACTION_DONE);
				hevc_mcu_kick(core);
				/* let the search run, then back to auto */
				usleep_range(1500, 2000);
				amvdec_write_dos(core, NAL_SEARCH_CTL, 0x4);
				amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
						 HEVC_ACTION_DONE);
				hevc_mcu_kick(core);
			}
			if (hevc->recheck_n == 25) {
				/* vendor vh265_recover: hardware-reset the
				 * HEVC block, re-init stream+workspace regs,
				 * reboot the uCode and search-kick.
				 * Preserve the stream read position so the
				 * parser resumes at the live bitstream point,
				 * not the start of the vififo.
				 */
				u32 saved_rd = hevc->pic_start_rd ?
					hevc->pic_start_rd :
					amvdec_read_dos(core, HEVC_STREAM_RD_PTR);
				u32 saved_wr = amvdec_read_dos(core, HEVC_STREAM_WR_PTR);

				amvdec_write_dos(core, DOS_SW_RESET3,
						 BIT(11));
				udelay(200);
				amvdec_write_dos(core, DOS_SW_RESET3, 0);
				/* SW_RESET3 clears the whole HEVC block:
				 * re-run the parser-engine init the vendor
				 * does in hevc_dos_init, or the MCU reads
				 * raw bytes with no slice handoff
				 */
				amvdec_write_dos(core, HEVC_SHIFT_CONTROL,
						 (3 << 6) | BIT(5) | BIT(2) | BIT(0));
				amvdec_write_dos(core, HEVC_CABAC_CONTROL, 1);
				amvdec_write_dos(core, HEVC_PARSER_CORE_CONTROL, 1);
				amvdec_write_dos(core, HEVC_PARSER_VERSION,
						 0x5a5a55aa);
				amvdec_write_dos(core, HEVC_PARSER_CMD_WRITE, BIT(16));
				{
					int ci;

					for (ci = 0; ci < ARRAY_SIZE(vdec_hevc_parser_cmd); ++ci)
						amvdec_write_dos(core, HEVC_PARSER_CMD_WRITE,
								 vdec_hevc_parser_cmd[ci]);
				}
				amvdec_write_dos(core, HEVC_PARSER_CMD_SKIP_0,
						 PARSER_CMD_SKIP_CFG_0);
				amvdec_write_dos(core, HEVC_PARSER_CMD_SKIP_1,
						 PARSER_CMD_SKIP_CFG_1);
				amvdec_write_dos(core, HEVC_PARSER_CMD_SKIP_2,
						 PARSER_CMD_SKIP_CFG_2);
				amvdec_write_dos(core, HEVC_PARSER_IF_CONTROL,
						 BIT(5) | BIT(2) | BIT(0));
				amvdec_write_dos(core, HEVC_STREAM_START_ADDR,
						 sess->vififo_paddr);
				amvdec_write_dos(core, HEVC_STREAM_END_ADDR,
						 sess->vififo_paddr + sess->vififo_size);
				amvdec_write_dos(core, HEVC_STREAM_RD_PTR,
						 saved_rd);
				amvdec_write_dos(core, HEVC_STREAM_WR_PTR,
						 saved_wr);
				amvdec_write_dos(core, HEVC_STREAM_CONTROL,
						 amvdec_read_dos(core, HEVC_STREAM_CONTROL) |
						 BIT(3) | BIT(0));
				amvdec_write_dos(core, HEVC_STREAM_FIFO_CTL,
						 amvdec_read_dos(core, HEVC_STREAM_FIFO_CTL) |
						 BIT(29));
				/* reset the esparser PFIFO state: a stuck
				 * PARSER_CONTROL.ES_PARSER_START blocks the
				 * uCode's search-done path (pc=0x22)
				 */
				amvdec_write_parser(core, 0x00,
						    amvdec_read_parser(core, 0x00) | BIT(15));
				udelay(50);
				amvdec_write_parser(core, 0x00, 0);
				amvdec_write_parser(core, 0x18, 0);
				amvdec_write_parser(core, 0x1c, 0);
				amvdec_write_parser(core, 0x30, 0xffff);
				/* Sync the esparser video read pointer
				 * to the rewound DOS position and re-arm
				 * delivery over [pic_start, wr): without
				 * this the parser sits at the vififo tail
				 * and the rewound picture is unreachable
				 * (pic=... never advances, ff-storm).
				 */
				amvdec_write_parser(core, 0x8c,
						    saved_rd);
				if (saved_wr > saved_rd)
					esparser_refetch_region(sess, saved_rd,
								min_t(u32, saved_wr - saved_rd,
								  128 * SZ_1K));
				codec_hevc_restore_scratch(hevc);
				amvdec_write_dos(core, HEVC_AUX_ADR,
						 hevc->aux_paddr);
				amvdec_write_dos(core, HEVC_AUX_DATA_SIZE,
						 (((SIZE_AUX) >> 4) << 16) | 0);
				{
					int i;

					amvdec_write_dos(core, HEVC_PARSER_INT_CONTROL,
							 amvdec_read_dos(core, HEVC_PARSER_INT_CONTROL) &
							 0x03ffffff);
					amvdec_write_dos(core, HEVC_PARSER_INT_CONTROL,
							 amvdec_read_dos(core, HEVC_PARSER_INT_CONTROL) |
							 (3 << 29) | BIT(27) | BIT(24) | BIT(22) |
							 BIT(7) | BIT(4) | BIT(0));
					amvdec_write_dos(core, HEVC_SHIFT_STATUS,
							 amvdec_read_dos(core, HEVC_SHIFT_STATUS) |
							 BIT(1) | BIT(0));
					amvdec_write_dos(core, HEVC_SHIFT_CONTROL,
							 (3 << 6) | BIT(5) | BIT(2) | BIT(0));
					amvdec_write_dos(core, HEVC_DEC_STATUS_REG, 0);
					amvdec_write_dos(core, HEVC_PARSER_CMD_WRITE, BIT(16));
					for (i = 0; i < ARRAY_SIZE(vdec_hevc_parser_cmd); ++i)
						amvdec_write_dos(core, HEVC_PARSER_CMD_WRITE,
								 vdec_hevc_parser_cmd[i]);
					amvdec_write_dos(core, HEVC_PARSER_CMD_SKIP_0,
							 PARSER_CMD_SKIP_CFG_0);
					amvdec_write_dos(core, HEVC_PARSER_CMD_SKIP_1,
							 PARSER_CMD_SKIP_CFG_1);
					amvdec_write_dos(core, HEVC_PARSER_CMD_SKIP_2,
							 PARSER_CMD_SKIP_CFG_2);
					amvdec_write_dos(core, NAL_SEARCH_CTL, 0x4);
				}
				amvdec_write_dos(core, HEVC_MPSR, 0);
				udelay(100);
				amvdec_write_dos(core, HEVC_MPSR, 1);
				udelay(100);
				amvdec_write_dos(core, HEVC_ASSIST_MBOX1_CLR_REG, 1);
				amvdec_write_dos(core, HEVC_ASSIST_MBOX1_FIQ_SEL, 0);
				amvdec_write_dos(core, HEVC_ASSIST_MBOX1_MASK, 1);
				amvdec_write_dos(core, HEVC_ASSIST_MBOX0_CLR_REG, 1);
				amvdec_write_dos(core, HEVC_ASSIST_MBOX0_FIQ_SEL, 0);
				amvdec_write_dos(core, HEVC_ASSIST_MBOX0_MASK, 1);
				/* skip the poison NAL forward (vendor manual
				 * search): one manual parse consumes the wedged
				 * AU so the rebooted MCU starts on fresh data
				 */
				amvdec_write_dos(core, NAL_SEARCH_CTL, 0x1);
				amvdec_write_dos(core, NAL_SEARCH_CTL,
						 (1 << 4) | 0x1);
				udelay(500);
				amvdec_write_dos(core, NAL_SEARCH_CTL, 0x4);
				/* T8: full uCode reboot at the deep rung. The
				 * stuck-rd loop (MCU re-parses the same AU,
				 * RPM reads all-zero, rd frozen) is MCU-internal
				 * state; register-level re-kicks cannot clear
				 * it and the fake parse events kept resetting
				 * the ladder so nothing deep ever ran.
				 */
				amvdec_write_dos(core, HEVC_MPSR, 0);
				udelay(200);
				codec_hevc_restore_scratch(hevc);
				amvdec_write_dos(core, HEVC_MPSR, 1);
				udelay(200);
				amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
						 HEVC_ACTION_DONE);
				hevc_mcu_kick(core);
				dev_info(core->dev, "hevc-pol: rung25 mcu reboot\n");
			}
			if (hevc->recheck_n == 20) {
				/* vendor amhevc_stop + restart: halt the
				 * uCode, re-point its LMEM dump, boot it
				 * again and search-kick from scratch
				 */
				amvdec_write_dos(core, HEVC_MPSR, 0);
				udelay(100);
				codec_hevc_restore_scratch(hevc);
				hevc_mcu_kick(core);
				amvdec_write_dos(core, HEVC_MPSR, 1);
				udelay(100);
				amvdec_write_dos(core, HEVC_ASSIST_MBOX1_CLR_REG, 1);
				amvdec_write_dos(core, HEVC_ASSIST_MBOX0_CLR_REG, 1);
				amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
						 HEVC_ACTION_DONE);
				hevc_mcu_kick(core);
			}
			if (!(hevc_h10_sticky && hevc_vendor_mc &&
			      hevc->recheck_n < 20))
				amvdec_write_dos(core, HEVC_WAIT_FLAG,
					 amvdec_read_dos(core, HEVC_WAIT_FLAG) & ~BIT(1));
			amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
					 hevc->recheck_n < 20 ?
					 HEVC_NAL_UNIT_CODED_SLICE_SEGMENT :
					 HEVC_ACTION_DONE);
			hevc_mcu_kick(core);
			hevc->recheck_ev = hevc->ev_seq;
			hevc->recheck_n++;
			schedule_delayed_work(&hevc->decode_poll,
					      msecs_to_jiffies(hevc->pc_stable ? 5 : 20));
		} else if (hevc->recheck_n) {
			dev_info(core->dev, "hevc-pol: ladder disarm n=%d ev=%d re=%d st=%02x\n",
				 hevc->recheck_n, hevc->ev_seq, hevc->recheck_ev,
				 amvdec_read_dos(core, HEVC_DEC_STATUS_REG));
			/* progress arrived: keep watching — the event's
			 * own phase completion can still stall silently
			 * (observed: post-disarm silence at GOP bounds)
			 */
			hevc->recheck_n = 1;
			hevc->recheck_ev = hevc->ev_seq;
			schedule_delayed_work(&hevc->decode_poll,
					      msecs_to_jiffies(50));
		}
		goto unlock;
	}

	st = amvdec_read_dos(core, HEVC_DEC_STATUS_REG);
	plcu = amvdec_read_dos(core, HEVC_PARSER_LCU_START);

	/* hevc_vendor_sm: L3 progress-gated stall detector (vendor
	 * vh265_check_timer_func discipline: DEC_STATUS==0x5 &&
	 * PARSER_LCU_START unchanged across >=2 samples spanning
	 * >200ms => the parser-core shift-refill wall; any LCU advance
	 * restarts the budget). On fire ONCE per picture: log the wall
	 * class, run the abandon-and-resync recovery, then gate the
	 * chain on the next IDR. Cap HEVC_SM_RECOVER_MAX per session;
	 * beyond it fall through to the old abort path.
	 */
	if (hevc_vendor_sm) {
		if (hevc->decode_pending &&
		    st == HEVC_CODED_SLICE_SEGMENT_DAT) {
			if (plcu != hevc->sm.lcu_last) {
				hevc->sm.lcu_last = plcu;
				hevc->sm.lcu_stuck = 0;
				hevc->sm.lcu_since = jiffies;
			} else if (++hevc->sm.lcu_stuck >= HEVC_SM_STALL_COUNT &&
				   time_after(jiffies,
					      hevc->sm.lcu_since +
					      msecs_to_jiffies(HEVC_SM_STALL_MS)) &&
				   hevc->sm.trig_ev != hevc->ev_seq) {
				hevc->sm.trig_ev = hevc->ev_seq;
				hevc->sm.lcu_stuck = 0;
				hevc->sm.lcu_since = jiffies;
				hevc_sm_wall_class(hevc, plcu);
				if (hevc->sm.recovers >=
				    HEVC_SM_RECOVER_MAX) {
					dev_info(core->dev,
						 "hevc-sm: recover cap %u reached -> abort\n",
						 HEVC_SM_RECOVER_MAX);
					amvdec_abort(sess);
					goto unlock;
				}
				hevc->sm.recovers++;
				dev_info(core->dev,
					 "hevc-sm: STALL plcu=%08x >%dms -> recover %u/%u + resync-at-IDR\n",
					 plcu, HEVC_SM_STALL_MS,
					 hevc->sm.recovers,
					 HEVC_SM_RECOVER_MAX);
				/* abandon this picture: the recovery
				 * reboots the core; everything until the
				 * next IDR is dropped by the resync gate
				 */
				hevc->decode_pending = false;
				hevc->poll_stable = 0;
				hevc->lcu_progress = 0;
				if (!hevc_p13_try_rollback(hevc)) {
				hevc_sm_recover(hevc);
				hevc->sm.resync = 1;
				/* Round-3 resync burst feed: keep the
				 * invariant resync==1 => burst==1 (see
				 * the parse-stall site).
				 */
				sess->hevc_sm_burst = 1;
				/* second-stall policy: arm the
				 * parse-side watchdog for the resync
				 * window (episode starts here)
				 */
				hevc->sm.last_parse_ev = hevc->ev_seq;
				hevc->sm.last_parse_ts = jiffies;
				hevc->sm.parse_stuck = 0;
				hevc->sm.reskips = 0;
				/* keep the watchdog alive through the
				 * post-recovery boot handshake
				 */
				codec_hevc_pswd_arm(hevc);
				}
				goto unlock;
			}
		} else {
			hevc->sm.lcu_stuck = 0;
			hevc->sm.lcu_since = jiffies;
		}
	}

	/* RP-zero corruption watchdog: a healthy armed engine always
	 * carries a live vififo address in VIDEO_RP. RP==0 with START
	 * armed means the fetch is pointed at DRAM address 0 (never a
	 * valid in-flight burst) -> the core starves mid-slice, the
	 * exact Dec-7 freeze. Re-anchor immediately; safe because no
	 * legitimate burst can be aborted.
	 */
	if (hevc->decode_pending &&
	    (amvdec_read_parser(core, 0x00) & 0x01) &&
	    amvdec_read_parser(core, 0x8c) == 0 &&
	    amvdec_read_dos(core, HEVC_STREAM_LEVEL) > 64) {
		u32 lvl_w = amvdec_read_dos(core, HEVC_STREAM_LEVEL);

		dev_info(core->dev, "hevc-pol: RP=0 watchdog fire lvl=%u\n", lvl_w);
		amvdec_write_parser(core, 0x00, 0);
		amvdec_write_parser(core, 0x8c,
				    amvdec_read_dos(core, HEVC_STREAM_RD_PTR));
		esparser_refetch_region(sess,
			amvdec_read_dos(core, HEVC_STREAM_RD_PTR),
			min_t(u32, lvl_w, 128 * SZ_1K));
		hevc_mcu_kick(core);
		amvdec_write_dos(core, HEVC_ASSIST_MBOX0_IRQ_REG, 1);
		schedule_delayed_work(&hevc->decode_poll, msecs_to_jiffies(5));
		goto unlock;
	}

	/* Fetch-ahead: per-buffer esparser fetches drain mid-slice when
	 * the slice spans beyond the last armed region — MCU starves on
	 * an empty PFIFO (fl=0) with megabytes queued in the vififo.
	 * Keep delivery armed just ahead of the live read position.
	 * Covers BOTH phases: mid-decode (st=5, decode_pending) and
	 * inter-picture search (st=4) where the parser hunts the next
	 * start code with an unarmed engine (the ff-park cascade).
	 * Only when the engine is idle (START clear) so a live fetch is
	 * never aborted (AXI hang class).
	 */
	if ((st == 5 || st == 4) &&
	    !(amvdec_read_parser(core, 0x00) & 0x01) &&
	    amvdec_read_parser(core, 0x10) == 0) {
		u32 lvl_f = amvdec_read_dos(core, HEVC_STREAM_LEVEL);

		if (lvl_f > 64) {
			esparser_refetch_region(sess,
				amvdec_read_dos(core, HEVC_STREAM_RD_PTR),
				min_t(u32, lvl_f, 128 * SZ_1K));
			if ((hevc->poll_count & 15) == 0)
				dev_info(core->dev, "hevc-pol: fetch-ahead rd=%08x lvl=%u\n",
					 amvdec_read_dos(core, HEVC_STREAM_RD_PTR), lvl_f);
		}
	}

	/* Trace window expired with decode still pending and no settle
	 * match (e.g. MCU ff-parked mid-cycle): hand over to the recheck
	 * ladder so recovery retries keep coming instead of silence.
	 */
	if (hevc->decode_pending &&
	    hevc->poll_count >= hevc->kick_poll + 40 &&
	    !hevc->recheck_n) {
		hevc->recheck_n = 1;
		hevc->recheck_ev = hevc->ev_seq;
		dev_info(core->dev, "hevc-pol: window closed st=%02x -> ladder\n", st);
	}

	if (hevc->poll_count < hevc->kick_poll + 40) {
		dev_info(core->dev, "hevc-tr: n=%d dp=%d st=%02x intr=%02x msp=%05x mpc=%05x mpsr=%08x shst=%08x plcu=%08x shift=%08x lvl=%08x pc=%08x shctl=%08x rd=%08x wr=%08x mcur=%08x pist=%08x pcst=%08x pctl=%08x dinfo=%08x fa=%08x fc=%08x fl=%08x pw=%08x pr=%08x\n",
			 hevc->poll_count - hevc->kick_poll, hevc->decode_pending,
			 st, amvdec_read_dos(core, HEVC_MCPU_INTR_REQ),
			 amvdec_read_dos(core, HEVC_MSP),
			 amvdec_read_dos(core, 0xcc18),
			 amvdec_read_dos(core, HEVC_MPSR),
			 amvdec_read_dos(core, HEVC_SHIFT_STATUS),
			 plcu, amvdec_read_dos(core, HEVC_SHIFT_BYTE_COUNT),
			 amvdec_read_dos(core, HEVC_STREAM_LEVEL),
			 amvdec_read_parser(core, 0x00),
			 amvdec_read_dos(core, HEVC_SHIFT_CONTROL),
			 amvdec_read_dos(core, HEVC_STREAM_RD_PTR),
			 amvdec_read_dos(core, HEVC_STREAM_WR_PTR),
			 amvdec_read_dos(core, HEVC_MPRED_CURR_LCU),
			 amvdec_read_dos(core, HEVC_PARSER_INT_STATUS),
			 amvdec_read_dos(core, HEVC_PARSER_CMD_STATUS),
			 amvdec_read_dos(core, HEVC_PARSER_CORE_CONTROL),
			 amvdec_read_dos(core, HEVC_ASSIST_SCRATCH_1),
			 amvdec_read_parser(core, 0x04),
			 amvdec_read_parser(core, 0x08),
			 amvdec_read_parser(core, 0x10),
			 amvdec_read_parser(core, 0x18),
			 amvdec_read_parser(core, 0x1c));
	}

	/*
	 * The GXL uCode decodes one slice segment per 5-kick and signals
	 * completion silently: DEC_STATUS stays at 5 and no mailbox pulse
	 * follows. INTR_REQ bit 8 is the MCU's level "idle, awaiting
	 * command" flag: cleared while busy, re-asserted on completion.
	 * Treat it as done once set after a minimum decode head start.
	 */
	if (st != HEVC_CODED_SLICE_SEGMENT_DAT && !hevc_vendor_mc) {
		/* firmware did signal via DEC_STATUS after all.
		 * Vendor mode: DEC_STATUS holds the NAL type (0x08),
		 * NOT a completion — pending must survive for the
		 * single arbiter (vendor DONE below). */
		hevc->decode_pending = false;
		amvdec_write_dos(core, HEVC_WAIT_FLAG,
				 amvdec_read_dos(core, HEVC_WAIT_FLAG) & ~BIT(1));
		amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
				 HEVC_NAL_UNIT_CODED_SLICE_SEGMENT);
		hevc_mcu_kick(core);
		goto unlock;
	}
	if (hevc_vendor_mc && st == HEVC_CODED_SLICE_SEGMENT_DAT &&
	    (hevc->poll_count % 7) == 0)
		dev_info(core->dev, "vpol: dp=%d stable=%d n=%d\n",
			 hevc->decode_pending, hevc->poll_stable, hevc->poll_count);
	/* Vendor mc (v26): completion = DEC_STATUS echo 05 + INTR bit8
	 * (idle level) + stable plcu after settle. The mainline mc's
	 * mpc halt-window and bit1-starvation semantics do not apply:
	 * the vendor mc idles at mpc~0x1dc with 0x106 forever once the
	 * picture is done.
	 */
	if (hevc_vendor_mc && hevc->decode_pending &&
	    (amvdec_read_dos(core, HEVC_MCPU_INTR_REQ) & 0xff0) == 0x500 &&
	    time_after(jiffies, hevc->kick_jiffies +
			       msecs_to_jiffies(30))) {
		if (codec_hevc_h7_rekick(
			    hevc,
			    amvdec_read_dos(core, HEVC_MCPU_INTR_REQ), st))
			goto unlock;
		dev_info(core->dev, "hevc-pol: vendor DONE st=%02x plcu=%05x\n",
			 st, plcu);
		/* hevc_vendor_sm: wait-for-consume checkpoint at the
		 * decode-done arbiter (work context). In this dialect
		 * the mc keeps echoing 0x5 on silent completion, so a
		 * timeout here is the EXPECTED protocol variance vs the
		 * vendor's clear-on-consume model — that delta is what
		 * the counter documents for the spec.
		 */
		hevc_sm_wait_consumed(hevc);
		codec_hevc_vendor_done(hevc);
		goto unlock;
	}
	if (!hevc_vendor_mc &&
	    (amvdec_read_dos(core, HEVC_MCPU_INTR_REQ) & 0x02) &&
	    plcu == hevc->poll_plcu && ++hevc->poll_stable >= 4) {
		/* MCU starved mid-slice: parser search halted (pc=0x22)
		 * while PARSER_REQ pending. Restart the search; the MCU
		 * resumes on its own once data flows. NOT done.
		 */
		hevc->poll_stable = 0;
		/* MCU explicitly requests data (bit1): gentle re-command
		 * only — no engine pokes (bus-hang hazard, see STARVE
		 * path below).
		 */
		/* re-command the segment decode now that data can flow */
		codec_hevc_config_decode_size(sess);
		amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
				 HEVC_CODED_SLICE_SEGMENT_DAT);
		hevc_mcu_kick(core);
		schedule_delayed_work(&hevc->decode_poll,
				      msecs_to_jiffies(5));
		goto unlock;
	}
	/* Parser-core mid-command starvation is detected INSIDE the
	 * settle path below (escalation), never earlier: pcst != END
	 * is also true during perfectly healthy header parsing, and
	 * poking the doorbell then derails preroll.
	 */
	if ((amvdec_read_dos(core, HEVC_MCPU_INTR_REQ) & 0x100) &&
	    time_after(jiffies, hevc->kick_jiffies +
			       msecs_to_jiffies(hevc_settle_ms)) &&
	    plcu == hevc->poll_plcu && ++hevc->poll_stable >= 4) {
		u32 mpc = amvdec_read_dos(core, 0xcc18);

		if (mpc >= 0x6fe && mpc <= 0x701 && hevc->starve_n < 30) {
			/* The MCU is asleep inside its parser-service
			 * routine (mpc 0x6fe-0x701: the halt trio after
			 * arming the parser body command), MPSR=1 but
			 * idle-awaiting; the parser meanwhile waits for
			 * the MCU's VLD pull — a cross-engine deadlock.
			 * MAIN_REQ does not reach this sleep; ring the
			 * MBOX0 doorbell (vendor error-path wake) and
			 * re-command the decode.
			 */
			hevc->poll_stable = 0;
			hevc->starve_n++;
			dev_info(core->dev,
				 "hevc-pol: STARVE n=%d mpc=%05x pcst=%08x\n",
				 hevc->starve_n, mpc,
				 amvdec_read_dos(core, HEVC_PARSER_CMD_STATUS));
			amvdec_write_dos(core, HEVC_ASSIST_MBOX0_IRQ_REG, 1);
			codec_hevc_config_decode_size(sess);
			amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
					 HEVC_CODED_SLICE_SEGMENT_DAT);
			hevc_mcu_kick(core);
			schedule_delayed_work(&hevc->decode_poll,
					      msecs_to_jiffies(20));
			goto unlock;
		}
		/* Stuck esparser search engine holds the shared PFIFO:
		 * the HEVC core's vififo->PFIFO fetch then deadlocks
		 * mid-slice with megabytes of stream queued (parked
		 * signature: pc=0x23, pcst mid-cmd, lvl huge, MCU idle
		 * with DEC_STATUS=5). esparser_write_data timed out
		 * waiting search_done but left the engine armed.
		 * Release it, then let the core re-fetch.
		 */
		{
			u32 pc_now = amvdec_read_parser(core, 0x00);

			if (pc_now & 0x03) {
				if (pc_now == hevc->poll_pc)
					hevc->pc_stable++;
				else {
					hevc->poll_pc = pc_now;
					hevc->pc_stable = 0;
				}
			} else {
				hevc->pc_stable = 0;
			}
			/* Only clear once the armed state has persisted
			 * well past esparser_write_data's 200 ms search
			 * wait: clearing START during a live fetch
			 * aborts an AXI read and hard-hangs the bus
			 * (watchdog reboot observed).
			 */
			if ((pc_now & 0x03) && hevc->pc_stable >= 16 &&
			    hevc->starve_n < 30) {
			hevc->starve_n++;
			dev_info(core->dev, "hevc-pol: release stuck search engine n=%d (pc=%02x)\n",
				 hevc->starve_n, amvdec_read_parser(core, 0x00));
			amvdec_write_parser(core, 0x00, 0);
			hevc->poll_stable = 0;
			/* The MCU may be asleep in the parser-service
			 * halt (mpc~0x700) awaiting the parser event
			 * that the stuck engine blocked: ring MBOX0 as
			 * well so the wake reaches that sleep too.
			 */
			amvdec_write_dos(core, HEVC_ASSIST_MBOX0_IRQ_REG, 1);
			hevc_mcu_kick(core);
			schedule_delayed_work(&hevc->decode_poll,
					      msecs_to_jiffies(10));
			goto unlock;
		}
		}
		hevc->decode_pending = false;
		hevc->ff_n = 0;
		hevc->recheck_n = 1;
		hevc->recheck_ev = hevc->ev_seq;
		hevc->lcu_progress = 0;
		dev_info(core->dev, "hevc-pol: done st=%02x intr=%02x plcu=%08x shift=%08x\n",
			 st, amvdec_read_dos(core, HEVC_MCPU_INTR_REQ),
			 plcu, amvdec_read_dos(core, HEVC_SHIFT_BYTE_COUNT));
		/* The GXL uCode sometimes halts itself (writes MPSR=0)
		 * at the end of its VLD service routine instead of
		 * returning to the command loop. MAIN_REQ does not
		 * restart a halted core — only MPSR=1 does.
		 */
		if (!(amvdec_read_dos(core, HEVC_MPSR) & 1)) {
			dev_info(core->dev, "hevc-pol: MPSR=0 halted core, resuming\n");
			amvdec_write_dos(core, HEVC_MPSR, 1);
			udelay(50);
		}
		amvdec_write_dos(core, HEVC_WAIT_FLAG,
				 amvdec_read_dos(core, HEVC_WAIT_FLAG) & ~BIT(1));
		amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
				 HEVC_NAL_UNIT_CODED_SLICE_SEGMENT);
		hevc_mcu_kick(core);
		/* The idle-loop MCU often sleeps on the MBOX0 edge and
		 * misses the MAIN_REQ level: ring it on every normal
		 * re-kick too (proven wake in the STARVE path).
		 */
		amvdec_write_dos(core, HEVC_ASSIST_MBOX0_IRQ_REG, 1);
		schedule_delayed_work(&hevc->decode_poll, msecs_to_jiffies(20));
		goto unlock;
	}
	hevc->poll_plcu = plcu;
	if (++hevc->poll_count % 500 == 0)
		dev_info(core->dev,
			 "hevc-pol: wait %u st=%02x intr=%02x plcu=%08x shift=%08x lvl=%08x q=%d\n",
			 hevc->poll_count, st,
			 amvdec_read_dos(core, HEVC_MCPU_INTR_REQ), plcu,
			 amvdec_read_dos(core, HEVC_SHIFT_BYTE_COUNT),
			 amvdec_read_dos(core, HEVC_STREAM_LEVEL),
			 atomic_read(&sess->esparser_queued_bufs));
	schedule_delayed_work(&hevc->decode_poll, msecs_to_jiffies(2));

unlock:
	mutex_unlock(&hevc->lock);
}

/* Shared 0x0e PFIFO rescue rung (p12 re-anchor + paired DEC_STATUS +
 * MBOX0 doorbell + pswd re-arm). Extracted verbatim from the isr_body
 * 0x0e branch so the SM-mode rate-limited path runs the identical
 * hardware sequence.
 */
static void codec_hevc_zeroe_rescue(struct codec_hevc *hevc)
{
	struct amvdec_session *sess = hevc->sess;
	struct amvdec_core *core = sess->core;

	codec_hevc_p12_pfifo_reset(hevc);
	amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
			 hevc->decode_pending ?
			 HEVC_CODED_SLICE_SEGMENT_DAT :
			 HEVC_NAL_UNIT_CODED_SLICE_SEGMENT);
	amvdec_write_dos(core, HEVC_ASSIST_MBOX0_IRQ_REG, 1);
	hevc_sm_note_unpaired(hevc, amvdec_read_dos(core,
		HEVC_DEC_STATUS_REG));
	codec_hevc_pswd_arm(hevc);
}

/* Body of the threaded ISR; hevc->lock MUST already be held. Split out
 * so decode_poll can route a parked parse-ack (P3b) through the exact
 * same parse-done tail as a real mbox1 IRQ.
 */
static void codec_hevc_isr_body(struct amvdec_session *sess)
{
	struct amvdec_core *core = sess->core;
	struct codec_hevc *hevc = sess->priv;
	u32 dec_status = hevc->isr_dec_status;

	/* GXL uCode mid-decode starvation events (vendor 4.9 protocol):
	 * 0x20/0x24 DECODE_BUFEMPTY, 0x22 SEARCH_BUFEMPTY, 0xe NAL_DONE.
	 * Respond by feeding the esparser and re-commanding the decode.
	 */
	if (dec_status == 0x20 || dec_status == 0x24 || dec_status == 0x22) {
		dev_info(core->dev_dec, "hevc-ev: BUFEMPTY st=%02x\n", dec_status);
		hevc_sm_note_event(hevc, HEVC_SM_WAIT_DATA);
		/* Never run the blocking esparser feed here: we hold
		 * hevc->lock and esparser_write_data waits up to 200 ms
		 * per attempt — under a BUFEMPTY storm that starves the
		 * whole teardown path (gst/decode_poll/esparser work all
		 * pile up behind our mutex). Defer the feed to process
		 * context and only re-command the decode inline.
		 */
		schedule_delayed_work(&sess->esparser_queue_work, 0);
		if (hevc_b2_getdata && hevc_vendor_mc &&
		    (dec_status == 0x20 || dec_status == 0x24)) {
			u32 lvl = amvdec_read_dos(core, HEVC_STREAM_LEVEL);

			if (lvl >= 0x200) {
				/* vendor dialect: top-up + ff/fd, no 0x5,
				 * no kick, no WAIT_FLAG bit1 clear
				 */
				u32 resp = (dec_status == 0x24) ?
					   HEVC_ACTION_DONE :
					   HEVC_ACTION_DEC_CONT;

				codec_hevc_config_decode_size(sess);
				amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
						 resp);
				/* hevc_vendor_sm: deliberate UNPAIRED
				 * write — vendor mc hot-polls DEC_STATUS
				 * in this dialect (no MAIN_REQ).
				 */
				hevc_sm_note_unpaired(hevc, resp);
				if (resp == HEVC_ACTION_DONE)
					hevc->b2_ff++;
				else
					hevc->b2_fd++;
				dev_info(core->dev_dec,
					 "hevc-b2: GET_DATA st=%02x lvl=%x resp=%02x ff=%u fd=%u below=%u\n",
					 dec_status, lvl, resp,
					 hevc->b2_ff, hevc->b2_fd,
					 hevc->b2_below);
				goto unlock;
			}
			hevc->b2_below++;
		}
		amvdec_write_dos(core, HEVC_WAIT_FLAG,
				 amvdec_read_dos(core, HEVC_WAIT_FLAG) & ~BIT(1));
		codec_hevc_config_decode_size(sess);
		amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
				 HEVC_CODED_SLICE_SEGMENT_DAT);
		hevc_mcu_kick(core);
		/* hevc_vendor_sm: BUFEMPTY answer rung (top-up + 0x5
		 * PAIRED with MAIN_REQ).
		 */
		hevc_sm_note_command(hevc, HEVC_CODED_SLICE_SEGMENT_DAT,
				     HEVC_SM_DECODE_ARMED);
		goto unlock;
	}
	/* Our own MBOX0 doorbell (settled re-kicks) reads back the
	 * DEC_STATUS we just wrote (4): a phantom "parse-done" with no
	 * MCU activity. Ignore mbox0-only wakes that carry status 4.
	 */
	if (!hevc_vendor_mc && hevc->isr_mb0 && !hevc->isr_mb1 &&
	    dec_status == HEVC_NAL_UNIT_CODED_SLICE_SEGMENT &&
	    !hevc->decode_pending && !hevc->recheck_n)
		goto unlock;

	if (dec_status == 0xff) {
		/* ff = MCU rejects the AU at its current position OR
		 * answers a doorbell it had no pending work for. If a
		 * parse was still owed (no decode_pending, no ladder),
		 * this is the swallowed 4-kick: re-arm the parse now,
		 * otherwise the MCU idles and a late ladder kick makes
		 * it misparse a continuation segment as a header.
		 */
		if (!hevc->decode_pending && !hevc->recheck_n) {
			hevc->recheck_n = 1;
			hevc->recheck_ev = hevc->ev_seq;
			schedule_delayed_work(&hevc->decode_poll,
					      msecs_to_jiffies(5));
		}
		goto unlock;
	}

	if (dec_status == HEVC_CODED_SLICE_SEGMENT_DAT && !hevc_vendor_mc) {
		/* Echo of our decode command after the STARVE doorbell:
		 * the MCU is telling us it serviced the slice. Same
		 * completion bookkeeping as an st=8 done event.
		 */
		if (hevc->decode_pending) {
			hevc->decode_pending = false;
			cancel_delayed_work(&hevc->decode_poll);
			amvdec_write_dos(core, HEVC_WAIT_FLAG,
					 amvdec_read_dos(core, HEVC_WAIT_FLAG) & ~BIT(1));
			dev_info(core->dev, "hevc-ev: st=05 DOORBELL-DONE -> parse next\n");
			amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
					 HEVC_NAL_UNIT_CODED_SLICE_SEGMENT);
			hevc_mcu_kick(core);
			/* keep the watchdog alive: this 4-kick produces
			 * no event if the MCU sleeps through it, and
			 * nothing else re-arms decode_poll from here
			 */
			schedule_delayed_work(&hevc->decode_poll,
					      msecs_to_jiffies(20));
		}
		goto unlock;
	}
	/* Vendor mc: completion codes (0x504/0x505 in MCPU_INTR_REQ)
	 * are LEVEL signals that persist across events — reading them
	 * live in the ISR mis-routes parse events (v27 regression:
	 * vf 33->0). They are consumed in decode_poll instead, scoped
	 * to decode_pending (see vpol/vendor DONE below).
	 */
	if (hevc_vendor_mc && dec_status == 0xfe) {
		dev_info(core->dev, "hevc-ev: vendor ERROR fe -> ladder\n");
		hevc->recheck_n = 1;
		hevc->recheck_ev = hevc->ev_seq;
		schedule_delayed_work(&hevc->decode_poll, msecs_to_jiffies(5));
		goto unlock;
	}
	if (hevc_vendor_mc && dec_status == 0x08 && hevc->decode_pending) {
		/* Vendor mc echoes NAL type 0x08 while a decode is
		 * pending: NOT a completion (completion is decided
		 * solely by the poll arbiter: st + INTR bit8 + settle).
		 * Ignore the echo; keep decode_pending alive.
		 */
		goto unlock;
	}
	/* A2: reactive SEARCH_DONE answer (vendor vh265.c:7604-7778).
	 * The MCU finished searching to the next AU and awaits the
	 * parse command for THAT nal type. The vendor's have_vps/sps/
	 * pps gating around 1/2/3 is error recovery — on a well-formed
	 * stream the direct naltype->parse_type map is equivalent.
	 * nal types: 0..21 coded slices (incl. IRAP 16..21), 32/33/34
	 * VPS/SPS/PPS, 36 EOS, 39/40 SEI (kept off: P13 review — SEI
	 * bits orthogonal, our CTL writes stay bare) -> f0 DISCARD.
	 * Must sit BEFORE the vendor-NAL dialect remap, which today
	 * swallows 0x9 (<=0x27) into the slice parse-done tail and
	 * answers it with a DECODE command on a stale RPM.
	 */
	if (hevc_a2_search && hevc_vendor_mc &&
	    dec_status == HEVC_NAL_SEARCH_DONE) {
		u32 nal = amvdec_read_dos(core, HEVC_ASSIST_SCRATCH_J) & 0x3f;
		u32 parse_type;

		if (nal == 32)
			parse_type = HEVC_NAL_UNIT_VPS;
		else if (nal == 33)
			parse_type = HEVC_NAL_UNIT_SPS;
		else if (nal == 34)
			parse_type = HEVC_NAL_UNIT_PPS;
		else if (nal <= 21)
			parse_type = HEVC_NAL_UNIT_CODED_SLICE_SEGMENT;
		else
			parse_type = HEVC_DISCARD_NAL;
		if (parse_type == HEVC_DISCARD_NAL)
			hevc->a2_discard++;
		else
			hevc->a2_search9++;
		/* real MCU event: keep the swait AUTONOMOUS
		 * discriminator (ev_seq) alive
		 */
		hevc->ev_seq++;
		dev_info(core->dev,
			 "hevc-a2: SEARCH_DONE nal=%u -> parse %02x s9=%u hdr=%u disc=%u\n",
			 nal, parse_type, hevc->a2_search9, hevc->a2_hdr,
			 hevc->a2_discard);
		amvdec_write_dos(core, HEVC_DEC_STATUS_REG, parse_type);
		hevc_mcu_kick(core);
		/* hevc_vendor_sm: SEARCH_DONE answer rung —
		 * DEC_STATUS=parse_type PAIRED with MAIN_REQ.
		 */
		hevc_sm_note_command(hevc, parse_type, HEVC_SM_PARSE_ARMED);
		codec_hevc_pswd_arm(hevc);
		goto unlock;
	}
	/* A2: param-set parse answer — the MCU parsed VPS/SPS/PPS and
	 * auto-searches to the next AU (raises 0x9 again). Do NOT run
	 * the slice decode tail on a param-set RPM.
	 */
	if (hevc_a2_search && hevc_vendor_mc &&
	    (dec_status == HEVC_NAL_UNIT_VPS ||
	     dec_status == HEVC_NAL_UNIT_SPS ||
	     dec_status == HEVC_NAL_UNIT_PPS)) {
		hevc->ev_seq++;
		hevc->a2_hdr++;
		dev_info(core->dev, "hevc-a2: header st=%02x absorbed hdr=%u\n",
			 dec_status, hevc->a2_hdr);
		goto unlock;
	}
	if (hevc_vendor_mc && dec_status != HEVC_NAL_UNIT_CODED_SLICE_SEGMENT &&
	    dec_status != HEVC_CODED_SLICE_SEGMENT_DAT &&
	    dec_status != HEVC_SLICE_SEGMENT_DONE &&
	    dec_status <= 0x27) {
		/* Vendor mc dialect: answers the parse command with the
		 * NAL type it just parsed (0x01 VPS .. 0x27 reserved);
		 * the slice header RPM is valid for slice types. Map to
		 * the parse-done path; the RPM read sorts slice vs
		 * param-set exactly as the vendor work-loop does.
		 */
		dev_info(core->dev, "hevc-ev: vendor NAL st=%02x\n",
			 dec_status);
		dec_status = HEVC_NAL_UNIT_CODED_SLICE_SEGMENT;
	}
	/* 0x0e: mc search-failure/NAL_DONE signal (see the bufempty-branch
	 * comment at the top of this function — documented since Dec-10 but
	 * never actually handled, so it fell through to the abort gate).
	 * The vendor ISR (h265ko.dis vh265_isr_thread_fn @0x10744) pairs
	 * 0x0e with 0x22 SEARCH_BUFEMPTY and recovers via amhevc_stop +
	 * restore_decode_state — it NEVER aborts the session on it.
	 * Equivalent here: p12 PFIFO re-anchor (threaded-IRQ context, the
	 * msleep inside is safe) + re-command per phase + MBOX0 doorbell
	 * to wake the mc wait loop. Capped per session; beyond the cap we
	 * fall through to the old abort behavior.
	 */
	if (dec_status == 0x0e) {
		if (hevc_vendor_sm) {
			/* Round-3: under hevc_vendor_sm, 0x0e must NEVER
			 * abort the session — the SM ladder (recover cap
			 * HEVC_SM_RECOVER_MAX/session) is the sole
			 * session-killer. Keep the PFIFO rescue rung but
			 * rate-limit it to 1 per 200 ms; a 0x0e inside
			 * the window is consumed silently (no rescue,
			 * no abort). The old cap-exhaustion fall-through
			 * to "Unrecognized dec_status -> amvdec_abort"
			 * killed live sessions ~1.3 s post-recovery
			 * while the ladder was still resyncing (sm4/sm5).
			 */
			if (time_after_eq(jiffies, hevc->zeroe_next_jif)) {
				u32 rd_now = amvdec_read_dos(core,
							     HEVC_STREAM_RD_PTR);

				hevc->zeroe_next_jif =
					jiffies + msecs_to_jiffies(200);
				hevc->zeroe_rescues++;
				/* port11 (port10 trace): the rescue kept
				 * re-anchoring to ONE stuck rd (frozen
				 * 2a2349c0 across 71 rescues while wr
				 * climbed 11.8MB) — re-anchoring to a
				 * position the search engine already
				 * failed at is a livelock. After 3
				 * consecutive rescues at the same rd,
				 * hand to the HW skip-until-IRAP engine
				 * (reskip 0xc) instead: the search itself
				 * discards to the next IDR — exactly the
				 * resync gate we emulate in software.
				 */
				if (rd_now == hevc->sm.last_rescue_rd)
					hevc->sm.same_rd_streak++;
				else
					hevc->sm.same_rd_streak = 0;
				hevc->sm.last_rescue_rd = rd_now;
				dev_info(core->dev,
					 "hevc-sm: 0e rescue (sm mode, no abort) n=%d (dp=%d) rd=%08x streak=%u\n",
					 hevc->zeroe_rescues,
					 hevc->decode_pending, rd_now,
					 hevc->sm.same_rd_streak);
				if (hevc->sm.same_rd_streak >= 3) {
					hevc->sm.same_rd_streak = 0;
					dev_info(core->dev,
						 "hevc-sm: rd stuck -> reskip (HW skip-until-IRAP)\n");
					hevc_sm_reskip(hevc);
				} else {
					codec_hevc_zeroe_rescue(hevc);
				}
				/* port15: parse-side livelock escalation.
				 * The round-2 trace shows a session can
				 * live its whole window in 0e-rescue limbo
				 * (dp=0, rescues=26, rc=0) without the
				 * decode-side stall detector EVER arming —
				 * so the rollback/recover ladder never
				 * runs. If 5 consecutive rescues bring no
				 * new parse event, force the ladder:
				 * rollback first, HW recover after.
				 */
				/* port16: progress must be REAL pictures.
				 * Round-11 trace: 87 rescues advanced
				 * ev_seq via fake RPMs, so the ev-based
				 * detector saw motion and escalated only
				 * once. dpb_adds only counts frames that
				 * reached the DPB — garbage cannot fake it.
				 */
				if (hevc->dpb_adds == hevc->sm.last_dpb_adds)
					hevc->sm.noprog_streak++;
				else
					hevc->sm.noprog_streak = 0;
				hevc->sm.last_dpb_adds = hevc->dpb_adds;
				hevc->sm.last_rescue_ev = hevc->ev_seq;
				if ((hevc->sm.noprog_streak >= 5 ||
				     (hevc->zeroe_rescues - hevc->sm.last_esc_rescues) >= 10) &&
				    hevc->sm.recovers < HEVC_SM_RECOVER_MAX) {
					hevc->sm.noprog_streak = 0;
					hevc->sm.last_esc_rescues = hevc->zeroe_rescues;
					hevc->sm.recovers++;
					dev_info(core->dev,
						 "hevc-sm: parse-livelock -> forced rollback/recover %u/%u\n",
						 hevc->sm.recovers,
						 HEVC_SM_RECOVER_MAX);
					if (!hevc_p13_try_rollback(hevc)) {
						hevc_sm_recover(hevc);
						hevc->sm.resync = 1;
						sess->hevc_sm_burst = 1;
					}
				}
			}
			goto unlock;
		}
		if (hevc->zeroe_rescues < 8) {
			hevc->zeroe_rescues++;
			dev_info(core->dev,
				 "hevc-0e: search-error -> PFIFO rescue %d/8 (dp=%d)\n",
				 hevc->zeroe_rescues, hevc->decode_pending);
			/* hevc_vendor_sm: 0x0e rescue rung — DEC_STATUS paired
			 * with the MBOX0 doorbell (not MAIN_REQ): the mc wait
			 * loop polls the mailbox. Counted as unpaired-kick for
			 * the audit; capped 8/session (cc83fe6).
			 */
			codec_hevc_zeroe_rescue(hevc);
			goto unlock;
		}
	}
	if (dec_status != HEVC_SLICE_SEGMENT_DONE &&
	    dec_status != HEVC_NAL_UNIT_CODED_SLICE_SEGMENT) {
		dev_err(core->dev_dec, "Unrecognized dec_status: %08X\n",
			dec_status);
		amvdec_abort(sess);
		goto unlock;
	}

	sess->keyframe_found = 1;
	hevc->ev_seq++;

	/* Decode-done: we had commanded a slice decode (5-kick). Output
	 * bookkeeping happens on the next parse event (addr==0 boundary),
	 * same as the vendor driver. Command the MCU to parse the next
	 * slice segment header.
	 * Vendor mode: an event arriving while decode is pending is just
	 * an echo, NOT a completion — the poll arbiter owns completion
	 * exclusively; ignore the echo here.
	 */
	if (hevc_vendor_mc && hevc->decode_pending)
		goto unlock;
	if (hevc->decode_pending) {
		hevc->decode_pending = false;
		cancel_delayed_work(&hevc->decode_poll);
		amvdec_write_dos(core, HEVC_WAIT_FLAG,
				 amvdec_read_dos(core, HEVC_WAIT_FLAG) & ~BIT(1));
		dev_info(core->dev, "hevc-ev: st=%02x DECODE-DONE -> parse next\n",
			 dec_status);
		/* Do NOT command the next parse inline: the MCU is still
		 * finalizing this picture (DPB/collocated bookkeeping)
		 * and swallows or misparses an immediate 4-kick (the
		 * first ff-park in every run follows DECODE-DONE by
		 * ~4us). Defer via the ladder: retry pass at +5ms issues
		 * the parse command once the MCU has truly parked.
		 */
		hevc->recheck_n = 1;
		hevc->ff_n = 0;
		hevc->tail_flushed = 0;
		hevc->recheck_ev = hevc->ev_seq;
		schedule_delayed_work(&hevc->decode_poll, msecs_to_jiffies(5));
		goto unlock;
	}

	/* Vendor mc writes its RPM DRAM block, then pulses SCRATCH_F
	 * (nonzero = data valid; write 0 = ack) — the 2021 isr_thread
	 * polls exactly this before consuming. Wait for the strobe so
	 * the DRAM block we read is the one the mc just wrote for THIS
	 * picture, not the init-time content.
	 */
	hevc_sm_note_event(hevc, HEVC_SM_NAL_SEEN);
	/* hevc_vendor_sm second-stall policy: parse-done heartbeat.
	 * Any parse event (dropped by the resync gate or not) resets
	 * the stall episode the decode_poll parse watchdog measures.
	 */
	if (hevc_vendor_sm) {
		hevc->sm.last_parse_ev = hevc->ev_seq;
		hevc->sm.last_parse_ts = jiffies;
		hevc->sm.parse_stuck = 0;
		hevc->sm.reskips = 0;
	}
	if (hevc_vendor_mc && !hevc_h11_skip) {
		u32 f, wait = 50000;

		do {
			f = amvdec_read_dos(core, RPM_CMD_REG);
		} while (!f && --wait && !sess->codec_dead);
		dev_info(core->dev, "hevc-strb: f=%08x left=%u\n", f, wait);
		amvdec_write_dos(core, RPM_CMD_REG, 0);
	}

	/* Parse-done: RPM holds the freshly parsed slice header */
	codec_hevc_fetch_rpm(sess);
	{
		static atomic_t raw_n;
		int rn = atomic_inc_return(&raw_n);

		if (rn <= 4) {
			u16 *d = hevc->rpm_param.l.data;

			dev_info(core->dev, "rawA%d: %04x %04x %04x %04x %04x %04x %04x %04x\n",
				 rn, d[0], d[1], d[2], d[3], d[4], d[5], d[6], d[7]);
			dev_info(core->dev, "rawB%d: %04x %04x %04x %04x %04x %04x %04x %04x\n",
				 rn, d[8], d[9], d[10], d[11], d[12], d[13], d[14], d[15]);
			dev_info(core->dev, "rawC%d: %04x %04x %04x %04x %04x %04x %04x %04x\n",
				 rn, d[16], d[17], d[18], d[19], d[20], d[21], d[22], d[23]);
			dev_info(core->dev, "rawD%d: %04x %04x %04x %04x %04x %04x %04x %04x\n",
				 rn, d[24], d[25], d[26], d[27], d[28], d[29], d[30], d[31]);
			dev_info(core->dev, "rawE%d: %04x %04x %04x %04x %04x %04x %04x %04x\n",
				 rn, d[56], d[57], d[58], d[59], d[60], d[61], d[62], d[63]);
		}
	}
	/* Parse-done: RPM holds the freshly parsed slice header.
	 * The GXL uCode does not fill m_nalUnitType/first_slice in the
	 * RPM (G12A-era fields); it reports the NAL type in SCRATCH_J
	 * (CUR_NAL_UNIT_TYPE in the vendor driver) instead.
	 */
	{
		u32 nal_j = amvdec_read_dos(core, HEVC_ASSIST_SCRATCH_J);

		hevc->rpm_param.p.m_nalUnitType = nal_j & 0x3f;
		/* Stale-latch guard (trace-diff.md, .136 AU2 wall): the
		 * 0x0e-rescue parse-next path can leave SCRATCH_J at the
		 * PREVIOUS AU's type — IDR (20) was observed at AU2 while
		 * the RPM block carried a byte-perfect P-header. An IDR
		 * whose RPM contradicts it (non-I slice_type or POClsb!=0)
		 * is impossible; trust the RPM and re-derive. Without this
		 * the misclassified AU poisons POC/refs and parks the
		 * parser core (pcst=0x84100013) ~1 AU after every IDR.
		 */
		if ((hevc->rpm_param.p.m_nalUnitType == NAL_UNIT_CODED_SLICE_IDR ||
		     hevc->rpm_param.p.m_nalUnitType == NAL_UNIT_CODED_SLICE_IDR_N_LP) &&
		    (hevc->rpm_param.p.slice_type > 2 ||
		     hevc->rpm_param.p.POClsb != 0)) {
			u32 alt = hevc->rpm_param.l.data[62] & 0x3f;

			if (alt <= 21 && alt != NAL_UNIT_CODED_SLICE_IDR &&
			    alt != NAL_UNIT_CODED_SLICE_IDR_N_LP)
				hevc->rpm_param.p.m_nalUnitType = alt;
			else if (hevc->rpm_param.p.slice_type <= 2)
				hevc->rpm_param.p.m_nalUnitType = 1;
			pr_info_ratelimited("hevc: SCRATCH_J stale (20) vs RPM type=%u poclsb=%u -> nal=%u\n",
					    hevc->rpm_param.p.slice_type,
					    hevc->rpm_param.p.POClsb,
					    hevc->rpm_param.p.m_nalUnitType);
		}
		/* Latch-loss class 2 (AU3 poison on .136): SJ never
		 * latched (reset 0x3f) -> derive from slice_type; any
		 * non-IDR coded-slice value routes decode correctly.
		 */
		if (hevc->rpm_param.p.m_nalUnitType == 0x3f &&
		    hevc->rpm_param.p.slice_type <= 2) {
			hevc->rpm_param.p.m_nalUnitType = 1;
			pr_info_ratelimited("hevc: SCRATCH_J un-latched (3f) -> nal=1 (type=%u)\n",
					    hevc->rpm_param.p.slice_type);
		}
		if (hevc_vendor_mc && (nal_j & 0x3f) == 0x3f) {
			/* vendor mc sometimes leaves SCRATCH_J reset;
			 * RPM word 62 carries the NAL type reliably
			 * (raw dump: d[62] valid even when J=0x3f)
			 */
			hevc->rpm_param.p.m_nalUnitType =
				hevc->rpm_param.l.data[62] & 0x3f;
			if (hevc->rpm_param.p.m_nalUnitType > 40 &&
			    hevc->rpm_param.p.slice_type <= 2)
				hevc->rpm_param.p.m_nalUnitType = 1;
		}
		/* GXL uCode encodes the slice context in RPM word 0 upper
		 * half: bit15 = first_slice_segment_in_pic_flag,
		 * bits 14..0 = slice_segment_address (verified live:
		 * IDR seg0=0x8000.., seg1=0x4001.., seg2=0x4002..)
		 */
		/* GXL RPM word0 high half: bit15 = first_slice_segment_in_pic,
		 * bits13..0 = slice_segment_address (live-verified:
		 * 0x8000xxxx seg0, 0x4001xxxx seg1, 0x4002xxxx seg2).
		 * Events arrive out of order under WPP (0,2,1).
		 */
		if (1) {
			__le32 *rw = (void *)hevc->rpm_param.l.data;
			u32 w0 = le32_to_cpu(rw[0]);

			u32 addr = (w0 >> 16) & 0x3fff;

			/* sanity: a real slice addr is small; garbage
			 * (stale RPM read during ladder re-kicks, e.g.
			 * 0x3ffd) must NOT be treated as continuation
			 * slice or the frame accounting desyncs
			 */
			dev_info(core->dev, "hevc-rpm: ev=%d w0=%08x SJ=%08x\n",
				 hevc->ev_seq, w0, nal_j);
			if (addr > 8) {
				hevc->rpm_param.p.first_slice_segment_in_pic_flag = 1;
				hevc->rpm_param.p.slice_segment_address = 0;
			} else {
				hevc->rpm_param.p.first_slice_segment_in_pic_flag =
					(w0 >> 31) & 1;
				hevc->rpm_param.p.slice_segment_address = addr;
			}
		}
	}
	/* NOTE: no decrement here anymore. Upstream accounting decrements
	 * esparser_queued_bufs once per src buffer at OUTPUT completion
	 * (amvdec_dst_buf_done_offset). The old parse-time decrement
	 * double-counted, drove the counter negative and tripped the
	 * `should_stop && q <= 1` EOS gate after the first drained
	 * frame — truncating the clip at 10/150.
	 */

		dev_info(core->dev, "hevc-ev: st=%02x addr=%u first=%u nal=%u w=%u h=%u type=%u\n",
		 dec_status, hevc->rpm_param.p.slice_segment_address,
		 hevc->rpm_param.p.first_slice_segment_in_pic_flag,
		 hevc->rpm_param.p.m_nalUnitType,
		 hevc->rpm_param.p.pic_width_in_luma_samples,
		 hevc->rpm_param.p.pic_height_in_luma_samples,
		 hevc->rpm_param.p.slice_type);
	if (le32_to_cpu(*(__le32 *)hevc->rpm_param.l.data) == 0x80007fffU) {
		/* poison-AU signature: RPM slice addr = 0x7fff (impossible)
		 * means the MCU re-parsed a dead boundary. Do NOT decode it.
		 * Real decode-completions keep resetting the ladder, so
		 * escalation via recheck_n never reaches the deep rungs in
		 * an interleaved fake/real stream: count fakes directly and
		 * deep-recover (NAL-skip + uCode reboot) after a burst.
		 */
		hevc->fake_n++;
		hevc->recheck_ev = hevc->ev_seq;
		if (hevc->fake_n >= 5) {
			hevc->fake_n = 0;
			dev_info(core->dev, "hevc-ev: fake burst -> deep recover\n");
			codec_hevc_deep_recover(hevc);
		}
		if (!hevc->recheck_n)
			hevc->recheck_n = 1;
		schedule_delayed_work(&hevc->decode_poll,
				      msecs_to_jiffies(5));
		goto unlock;
	}
	hevc->fake_n = 0;
	/* P13b: the vendor disarms the NAL skip engine (NAL_SEARCH_CTL=0x2,
	 * vh265.c:7741) once vps+sps+pps+valid start slice are seen — i.e.
	 * at the first accepted slice-type parse-done. Do the same, once
	 * per session. Coded-slice NAL types: 0..9 (trailing/RASL) AND
	 * 16..21 (BLA/IDR/CRA IRAP set — the vendor's have_valid_start_slice
	 * branch vh265.c:7700); the stream's FIRST slice is an IDR (19), so
	 * omitting IRAP would delay the disarm a whole picture.
	 */
	if (hevc_vendor_mc && (hevc_p13_search & 2) && !hevc->p13_disarmed &&
	    (hevc->rpm_param.p.m_nalUnitType <= 9 ||
	     (hevc->rpm_param.p.m_nalUnitType >= 16 &&
	      hevc->rpm_param.p.m_nalUnitType <= 21))) {
		hevc->p13_disarmed = 1;
		amvdec_write_dos(core, NAL_SEARCH_CTL, 0x2);
		dev_info(core->dev,
			 "hevc-p13: skip engine disarmed CTL=0x2 nal=%u\n",
			 hevc->rpm_param.p.m_nalUnitType);
	}
	dev_info(core->dev, "hevc-rps: poc=%u rps=%04x %04x %04x %04x %04x %04x %04x %04x\n",
		 hevc->curr_poc,
		 hevc->rpm_param.p.CUR_RPS[0], hevc->rpm_param.p.CUR_RPS[1],
		 hevc->rpm_param.p.CUR_RPS[2], hevc->rpm_param.p.CUR_RPS[3],
		 hevc->rpm_param.p.CUR_RPS[4], hevc->rpm_param.p.CUR_RPS[5],
		 hevc->rpm_param.p.CUR_RPS[6], hevc->rpm_param.p.CUR_RPS[7]);
	/* hevc_vendor_sm drop-and-resync: after hevc_sm_recover() the
	 * core state is fresh but the bitstream position is mid-GOP —
	 * every picture until the next IDR is undecodable garbage
	 * (broken refs). Reuse the proven wait_keyframe skip rung:
	 * non-IDR parse-done answers with a parse-next (no decode, no
	 * output); IDR clears the gate and the chain resumes (the IDR
	 * resets the DPB semantics anyway).
	 */
	if (hevc->wait_keyframe || (hevc_vendor_sm && hevc->sm.resync)) {
		u32 nal_t = hevc->rpm_param.p.m_nalUnitType;

		if (nal_t != NAL_UNIT_CODED_SLICE_IDR &&
		    nal_t != NAL_UNIT_CODED_SLICE_IDR_N_LP) {
			/* orphaned picture: skip decode, ask parser
			 * for the next AU boundary
			 */
			if (hevc_vendor_sm && hevc->sm.resync &&
			    !hevc->wait_keyframe)
				dev_info_ratelimited(core->dev,
					 "hevc-sm: resync drop nal=%u\n",
					 nal_t);
			hevc->decode_pending = false;
			amvdec_write_dos(core, HEVC_DEC_STATUS_REG,
					 HEVC_NAL_UNIT_CODED_SLICE_SEGMENT);
			hevc_mcu_kick(core);
			schedule_delayed_work(&hevc->decode_poll,
					      msecs_to_jiffies(5));
			goto unlock;
		}
		dev_info(core->dev, "hevc-ev: IDR reached, resume decode\n");
		hevc->wait_keyframe = 0;
		hevc->sm.resync = 0;
		/* Round-3: close the resync burst window exactly when the
		 * resync gate reaches the IDR — the hevc_feed_cap gate
		 * resumes its normal output-coupled flow control. Only
		 * ever set under hevc_vendor_sm, so the clear is inert
		 * with the SM off (default-off byte-identical).
		 */
		if (hevc_vendor_sm)
			sess->hevc_sm_burst = 0;
		hevc->ff_n = 0;
	}
	if (codec_hevc_process_rpm(hevc)) {
		/* src_change now defers resume to a workqueue (never
		 * inline), so there is no self-deadlock to dodge: keep
		 * the lock and exit via the common unlock path. The old
		 * unlock-then-return here was an orphan (no re-lock)
		 * and wedged hevc->lock permanently (owner-bit stuck).
		 */
		u32 dw = hevc->dst_width, dh = hevc->dst_height;
		int bd = hevc->is_10bit ? 10 : 8;

		amvdec_src_change(sess, dw, dh, 16, bd);
		/* Do not kick here: codec_hevc_resume issues the decode
		 * command for this already-parsed slice once capture
		 * buffers are queued.
		 */
		goto unlock;
	}

	codec_hevc_process_segment_header(sess);
	if (codec_hevc_process_segment(sess)) {
		/* No dst buffer available: park the MCU (it is waiting for
		 * a command, not stuck) and let the buf_queue/resume path
		 * issue the decode kick when buffers arrive.
		 */
		dev_info(core->dev, "hevc-ev: parking for dst buffers\n");
		schedule_delayed_work(&hevc->decode_poll, msecs_to_jiffies(150));
		sess->status = STATUS_NEEDS_RESUME;
		sess->changed_format = 1;
	}

unlock:
	return;
}

static irqreturn_t codec_hevc_threaded_isr(struct amvdec_session *sess)
{
	struct amvdec_core *core = sess->core;
	struct codec_hevc *hevc = sess->priv;

	if (!hevc || sess->codec_dead)
		return IRQ_HANDLED;

	{
		unsigned long ow = (unsigned long)atomic_long_read(&hevc->lock.owner) & ~7UL;

		if (ow)
			dev_warn(core->dev, "isr: hevc->lock HELD by %px (%s) at entry\n",
				 (void *)ow,
				 ow ? ((struct task_struct *)ow)->comm : "?");
	}
	mutex_lock(&hevc->lock);
	codec_hevc_isr_body(sess);
	mutex_unlock(&hevc->lock);
	return IRQ_HANDLED;
}

static irqreturn_t codec_hevc_isr(struct amvdec_session *sess)
{
	struct codec_hevc *hevc = sess->priv;

	/* Latch decode status in hardirq context, as the vendor does;
	 * the uCode may overwrite SCRATCH_0 before the threaded handler runs.
	 */
	if (hevc) {
		u32 mb1 = amvdec_read_dos(sess->core, HEVC_ASSIST_MBOX1_IRQ_REG);
		u32 mb0 = amvdec_read_dos(sess->core, HEVC_ASSIST_MBOX0_IRQ_REG);

		hevc->isr_mb1 = mb1; hevc->isr_mb0 = mb0;
		hevc->isr_intr = amvdec_read_dos(sess->core,
						HEVC_MCPU_INTR_REQ);
		hevc->isr_dec_status = amvdec_read_dos(sess->core,
						      HEVC_DEC_STATUS_REG);
		hevc_h8_note(sess->core->dev, 0, hevc->isr_dec_status);
		if (hevc->ev_seq < 40)
			dev_info(sess->core->dev,
				 "hevc-isr: mb1=%u mb0=%u dst=%02x\n",
				 mb1, mb0, hevc->isr_dec_status);
		/* The GXL uCode does not clear its mailbox after signalling;
		 * the IRQs are edge-triggered, so a pending mailbox would
		 * swallow every subsequent event. Clear both mailboxes so
		 * the next MCU pulse generates a new edge.
		 */
		amvdec_write_dos(sess->core, HEVC_ASSIST_MBOX1_CLR_REG, 1);
		amvdec_write_dos(sess->core, HEVC_ASSIST_MBOX0_CLR_REG, 1);
	}
	return IRQ_WAKE_THREAD;
}

static const u8 hevc_eos_seq[] = { 0, 0, 0, 1, 0xff };

static const u8 *codec_hevc_eos_sequence(u32 *len)
{
	*len = ARRAY_SIZE(hevc_eos_seq);
	return hevc_eos_seq;
}

struct amvdec_codec_ops codec_hevc_ops = {
	.start = codec_hevc_start,
	.stop = codec_hevc_stop,
	.isr = codec_hevc_isr,
	.threaded_isr = codec_hevc_threaded_isr,
	.num_pending_bufs = codec_hevc_num_pending_bufs,
	.drain = codec_hevc_flush_output,
	.eos_sequence = codec_hevc_eos_sequence,
	.resume = codec_hevc_resume,
	.add_decode_size = codec_hevc_add_decode_size_ops,
};
