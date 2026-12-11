/* SPDX-License-Identifier: GPL-2.0 */
/*
 * h13poll — H13 read-only step-code tracer (meson-vdec HEVC port).
 *
 * The mcu writes transient step codes into DEC_STATUS bits 15:8
 * (HEVC_ASSIST_SCRATCH_0 = dos_base + 0xc300); host full-word command writes
 * wipe them and the driver only reads at event/park times, so they are never
 * observed. This module polls the register at a fixed interval during a
 * healthy decode run and reports:
 *   - histogram of step codes (bits 15:8) that were ever nonzero
 *   - timestamped records of every nonzero step-code sample (capped)
 *   - timestamped records of every full-value CHANGE (correlates with the
 *     driver's own event lines in dmesg; capped)
 *
 * PURE READS ONLY. Never writes any device register (skill hang warning).
 * Standalone: no symbols from meson_vdec, own ioremap of the same page.
 */
#include <linux/module.h>
#include <linux/moduleparam.h>
#include <linux/kernel.h>
#include <linux/kthread.h>
#include <linux/delay.h>
#include <linux/io.h>
#include <linux/ktime.h>
#include <linux/slab.h>

static ulong addr = 0xc882c300;		/* .104: video-codec dos 0xc8820000 + 0xc300 */
module_param(addr, ulong, 0444);
MODULE_PARM_DESC(addr, "physical addr of DEC_STATUS/SCRATCH_0");

static uint interval_us = 2000;
module_param(interval_us, uint, 0444);
static uint duration_ms = 60000;
module_param(duration_ms, uint, 0444);
static uint max_step_log = 400;
module_param(max_step_log, uint, 0444);
static uint max_chg_log = 1500;
module_param(max_chg_log, uint, 0444);
/* SAFETY (tick 80): reading hevc-assist regs while the VDEC block is
 * idle/clock-gated SILENTLY HARD-HUNG the wall panel (.104, no pstore).
 * The block is only read-safe while a decode session holds it powered.
 * delay_ms lets the operator insmod AFTER the gst roll has started;
 * reads begin only once delay has elapsed. NEVER set 0 on a production box.
 */
static uint delay_ms = 3000;
module_param(delay_ms, uint, 0444);

/* H17 (RE tick-31 / R27): poll the C debug band (CCPU status-export latches)
 * alongside DEC_STATUS. Testable claim: if 0xcc80..0xccbc are WRITABLE latches,
 * CSP (0xcc80) tracks live CABAC_LEFT_INFO (0xc478) and CINT_VEC_BASE (0xcc88)
 * is nonzero (staged MPC_W/CINDEX); if all read 0/reset-static the C band is
 * vestigial RO mirrors on GXL. cband=0 reduces EXACTLY to v3 behavior.
 * Same page, same block as the proven-safe 0xcc18 mpc read; reads stay
 * strictly inside the session-powered window enforced by h13-session.sh.
 */
static uint cband;
module_param(cband, uint, 0444);
MODULE_PARM_DESC(cband, "1 = also poll C debug band (H17); 0 = v3 exactly");

/* H15+H16 (RE ticks 15/19/23/32 + v6 R31): poll the parser-core window the mcu
 * shuttles through — never sampled by our tracer. READS ONLY (MEM_RD/WR_ADDR,
 * MANUAL_CMD and SHIFT_COMMAND are mcu/strobe-owned: never write).
 * H15 primary discriminator (R28): at a p9-class park expect MANUAL_CMD
 * (0xc4ac) readback == 0xa41f (injection pending = parser frozen on the
 * manual cmd) vs 0x0000/consumed (freeze downstream); CMD_FETCH (0xc450)
 * == 0x1000 would prove the mcu write-strobe model. RESULT_0-3/QUANT static
 * => CABAC-data stall; live => bit-supply stall (per-reg changes= in PWAND).
 * H16: SHIFT_COMMAND (0xc438) bit 20 (0x100000) set at the wall = element-read
 * dump guard armed; bits 7/4 (0x90) nonzero = SEI shuttle strobe residue.
 * The PWAND histogram logs 0xc438 FULL-WORD (H16 R31 requirement: not just
 * bit 20 — the minority word-address reading lives at bit 8).
 * v6 (R31, docs/re-r31-fieldmap.md): += ELEMENT_RESULT (0xc43c) — the mcu
 * LDs it right after each start_element_read (3 command/result pairs x3
 * images), so it is live parser-hardware output; guard bit 20 of 0xc438 is
 * element_read_data[24], i.e. the dump fires on the mcu's OWN element-read
 * result. += PARSER_INT_STATUS (0xc484) full-word — runtime arbiter for the
 * B-bit3=invert vs mod-32-wrap residual: bit 0 (startcode_found_int)
 * toggling with feed state => invert model confirmed; bit 8 moving => GXL
 * drifted from TXHD and the word-address model (guard = bit 8) reopens.
 * parserwin=0 reduces EXACTLY to v4 behavior. Same page, same session gate.
 * v7 (R32, docs/re-r32-parserwindow.md): H15 amended poll set +=
 * STREAM_WR_PTR 0xc410 (parser feed watermark read, blob_12+),
 * SHIFT_STARTCODE 0xc424 (§7 staging-vs-register arbiter: value within
 * 64 KB below the live SHIFT_BYTE_COUNT => staging writes land in the
 * register window, re-open R30 §6; startcode/reset constant => DMEM-only),
 * PARSER_CORE_CONTROL 0xc44c (§4: mcu owns a parser-core DISABLE path —
 * bit0==0 at any sample means the mcu give-up arm killed the core; H12/P10
 * must re-enable from host),
 * LCU_START 0xc490 (§2: last commanded LCU before every fetch strobe),
 * MEM_RD_ADDR/MEM_WR_ADDR 0xc4b0/0xc4b4 (§2: shuttle live at the wall =>
 * expect values ∈ {0x100,0x240}). CMD_FETCH 0xc450 now decoded per TXHD
 * 0x3114 fields (bit15 fetch_busy, bit14 cmd_ready) — R32 proved it is a
 * write-only strobe for the mcu but READABLE by the host (direct
 * fetch-engine probe). New verdict line R32-VERDICT; PW-VERDICT and
 * R31-VERDICT anchors unchanged.
 * v8 (R33, docs/re-r33-parserfields.md): H15 amended in place —
 * += CMD_STATUS 0xc454 (§1: [31:16] parser_cmd | [9:5] parser_function |
 * [4:0] cmd_status; the wall signature pcst=a41f03e0 = fn 31 (field max) +
 * status 0, now decoded programmatically instead of hex pattern-matching;
 * the driver itself already reads this reg in freeze logs = proven-safe
 * in-session read),
 * MANUAL_CMD 0xc4ac read-map decode (§2: parser_command(27:22)==0x29 +
 * cabac_context_ready(21) handshake bit — NOT naive ==0xa41f; the old
 * pending counter stays as anchor),
 * LCU_INFO 0xc458 field decode (§6: [31] eop, [30] uiLeft, [29] uiTop,
 * [28] uiTopRight, [23:12] uiLin, [11:0] uiCol = wall POSITION witness:
 * uiLin says where in the picture idx-34 died; compare vs LCU_START),
 * QUANT_READ 0xc498 marker-bit arbiter (§6: TXHD marks it RO with
 * marker bits [7]/[15]/[23]=1: set => RO output (mcu lane writes are
 * no-ops), clear-but-nonzero => GXL drifted, R32 command-port wins).
 * New separate R33-VERDICT line; PW/R31/R32 anchors unchanged.
 * v9 (R34, docs/re-r34-cmdstatus.md): H15 amended in place —
 * R33 CORRECTION (§1): the MANUAL_CMD injection arms are op30-CONDITIONAL
 * on CABAC_LEFT_INFO (0xc478) bit0 — the mcu branches on it immediately
 * after injecting the wall cmd; its park-time value = the exact gate input
 * the mcu saw (§5d: += CABAC_LEFT_INFO full word in the pw set; already
 * read under cband, same in-session-safe class).
 * §2: the 0xc4ac readback VALUE is discarded by the mcu (side-effecting
 * drain), so H15's naive pending model is reworded into two readback
 * arbiters: ARBITER-1 cmd_status[20:16] of MANUAL_CMD vs pcst[4:0] of
 * CMD_STATUS (equal => same status register on both ports; any mismatch
 * => independent encodings, pcst decode stays empirical);
 * ARBITER-2 at the pcst-wall substate: decodeBin bit[31] set +
 * cabac_context_ready bit[21] clear => CABAC-context starvation CONFIRMED;
 * ready set + still at wall => completion lost upstream (H9 class).
 * New separate R34-VERDICT line; PW/R31/R32/R33 anchors unchanged.
 */
static uint parserwin;
module_param(parserwin, uint, 0444);
MODULE_PARM_DESC(parserwin, "1 = also poll parser window (H15) + shift regs (H16); 0 = v4 exactly");

#define CB_MAX_DISTINCT 6
struct cb_reg {
	u32 off;			/* byte offset in the mapped page */
	const char *name;
	u32 prev, first, last;
	u64 changes;
	u8 seen;
	u32 dval[CB_MAX_DISTINCT];
	u32 dcnt[CB_MAX_DISTINCT];
	u32 distinct;			/* slots used (saturates: +1 = overflow seen) */
};

/* offsets relative to page base (addr param & PAGE_MASK); all in same page
 * as DEC_STATUS 0xc300: dos_base+0xc000 page covers 0xc000..0xcfff words.
 */
static struct cb_reg cb[] = {
	{ 0x478, "CABAC_LEFT_INFO" },	/* source: word 0x311e x4 */
	{ 0xc80, "CSP" },		/* latch: CSP <- CABAC_LEFT_INFO */
	{ 0xc84, "CPSR" },
	{ 0xc88, "CINT_VEC_BASE" },	/* latch: <- MPC_W(0xc024)/CINDEX6 */
	{ 0xc8c, "CCPU_INTR_GRP" },
	{ 0xc90, "CCPU_INTR_MSK" },
	{ 0xc94, "CCPU_INTR_REQ" },
	{ 0xc98, "CPC_P" },
	{ 0xc9c, "CPC_D" },
	{ 0xcb8, "CINDEX4" },
	{ 0xcbc, "CINDEX5" },
	{ 0x024, "MPC_W" },		/* source for CINT_VEC_BASE staging */
};
#define NCB ARRAY_SIZE(cb)
#define IDX_CABAC 0
#define IDX_CSP   1
#define IDX_CINTV 3
#define IDX_MPCW  11

/* H15 parser window + H16 shift regs (offsets in the same page, see cb[]).
 * v7: R32-amended poll set (see header) — new regs marked v7/R32.
 */
static struct cb_reg pw[] = {
	{ 0x410, "STREAM_WR_PTR" },		/* v7/R32: parser feed watermark (blob_12+) */
	{ 0x424, "SHIFT_STARTCODE" },	/* v7/R32 §7: staging-vs-register arbiter */
	{ 0x434, "SHIFT_BYTE_COUNT" },	/* H16 */
	{ 0x438, "SHIFT_COMMAND" },	/* H16: bit20 guard, bits7/4 SEI residue */
	{ 0x43c, "ELEMENT_RESULT" },	/* v6/R31: mcu element-read result */
	{ 0x444, "SLICE_INFO" },	/* H15 */
	{ 0x44c, "PARSER_CORE_CONTROL" },	/* v7/R32 §4: bit0=0 => mcu disabled core */
	{ 0x450, "CMD_FETCH" },		/* v7/R32 §2: bit15 busy, bit14 ready (host-readable) */
	{ 0x458, "LCU_INFO" },
	{ 0x45c, "HEADER_INFO" },
	{ 0x460, "RESULT_0" },
	{ 0x464, "RESULT_1" },
	{ 0x468, "RESULT_2" },
	{ 0x46c, "RESULT_3" },
	{ 0x484, "PARSER_INT_STATUS" },	/* v6/R31: bit0 vs bit8 arbiter */
	{ 0x490, "LCU_START" },		/* v7/R32 §2: last commanded LCU before fetch */
	{ 0x498, "QUANT_READ" },
	{ 0x4ac, "MANUAL_CMD" },		/* H15 primary: ==0xa41f pending */
	{ 0x4b0, "MEM_RD_ADDR" },		/* v7/R32 §2: shuttle phase ∈ {0x100,0x240} */
	{ 0x4b4, "MEM_WR_ADDR" },		/* v7/R32 §2: shuttle phase */
	{ 0x4b8, "MEM_RW_DATA" },
	{ 0x454, "CMD_STATUS" },			/* v8/R33 §1: fn[9:5]+status[4:0] wall decode */
	{ 0x478, "CABAC_LEFT_INFO" },		/* v9/R34 §1/§5d: bit0 gates the mcu inject/shuttle branch */
};
#define NPW ARRAY_SIZE(pw)
#define IDX_WRPTR   0
#define IDX_STARTCD 1
#define IDX_SBC     2
#define IDX_SHCMD   3
#define IDX_ELR     4
#define IDX_CORE    6
#define IDX_FETCH   7
#define IDX_LCUINFO 8
#define IDX_PIS     14
#define IDX_LCUST   15
#define IDX_QUANT   16
#define IDX_MANUAL  17
#define IDX_MEMRD   18
#define IDX_MEMWR   19
#define IDX_CMDST   21		/* v8/R33 (appended last: no renumbering) */
#define IDX_LEFT    22		/* v9/R34 (appended last: no renumbering) */

static void __iomem *cbio[NCB];
static void __iomem *pwio[NPW];
static u64 n_csp_eq, n_csp_nz, n_cint_nz;
static u64 n_manual_pending, n_manual_nz, n_fetch_1000, n_bit20, n_bits74;
/* v6/R31: ELEMENT_RESULT activity + PARSER_INT_STATUS bit-toggle arbiter */
static u64 n_er_nz, n_pis_b0_tgl, n_pis_b8_tgl;
static u32 pis_prev;
static bool pis_have;
/* v7/R32: parser-core disable samples, MEM-shuttle phase hits, CMD_FETCH
 * busy/ready field hits (fetch engine probe).
 */
static u64 n_core_dis, n_shuttle, n_fetch_busy, n_fetch_ready;
/* v8/R33: pcst field decode (§1), MANUAL_CMD read-map (§2), LCU_INFO
 * position witness (§6), QUANT_READ marker-bit arbiter (§6).
 */
static u64 n_pcst_fn31, n_pcst_wall;
static u64 n_manual_cmd29, n_cabac_ready;
static u64 n_lcu_nz;
static u64 n_quant_ro, n_quant_nomark;
/* v9/R34: ARBITER-1 MANUAL_CMD[20:16] vs CMD_STATUS[4:0] equality (§2/§5b),
 * ARBITER-2 decodeBin[31]+cabac_ready[21] at the pcst-wall substate (§5c),
 * CABAC_LEFT_INFO bit0 gate value at the wall (§1/§5d).
 */
static u64 n_mcst_eq, n_mcst_ne;
static u64 n_wall_db_starved, n_wall_db_ready, n_wall_db_idle;
static u64 n_wall_left0, n_wall_left1;

/* one sample into a histogram slot (shared by cb/pw tables) */
static void cb_one(struct cb_reg *c, u32 v)
{
	int j;

	c->last = v;
	if (!c->seen) {
		c->seen = 1;
		c->first = v;
		c->prev = v;
		c->dval[0] = v;
		c->dcnt[0] = 1;
		c->distinct = 1;
		return;
	}
	if (c->prev != v) {
		c->changes++;
		if (c->distinct <= CB_MAX_DISTINCT) {
			for (j = 0; j < c->distinct; j++)
				if (c->dval[j] == v) {
					c->dcnt[j]++;
					break;
				}
			if (j == CB_MAX_DISTINCT) {
				if (c->distinct < CB_MAX_DISTINCT) {
					c->dval[c->distinct] = v;
					c->dcnt[c->distinct] = 1;
					c->distinct++;
				} else {
					c->distinct++;	/* overflow marker */
				}
			}
		}
		c->prev = v;
	}
}

static void cb_sample(void)
{
	int i;

	for (i = 0; i < NCB; i++)
		cb_one(&cb[i], readl(cbio[i]));
	if (cb[IDX_CSP].last == cb[IDX_CABAC].last)
		n_csp_eq++;
	if (cb[IDX_CSP].last)
		n_csp_nz++;
	if (cb[IDX_CINTV].last)
		n_cint_nz++;
}

static void pw_sample(void)
{
	int i;
	u32 pis;

	for (i = 0; i < NPW; i++)
		cb_one(&pw[i], readl(pwio[i]));
	if (pw[IDX_MANUAL].last == 0xa41f)
		n_manual_pending++;
	if (pw[IDX_MANUAL].last)
		n_manual_nz++;
	if (pw[IDX_FETCH].last == 0x1000)
		n_fetch_1000++;
	if (pw[IDX_SHCMD].last & 0x100000)
		n_bit20++;
	if (pw[IDX_SHCMD].last & 0x90)
		n_bits74++;
	/* v6/R31: element-read result activity (mcu LDs it per element_read) */
	if (pw[IDX_ELR].last)
		n_er_nz++;
	/* v7/R32 §4: mcu owns a parser-core DISABLE path (bit0 clear = off) */
	if (!(pw[IDX_CORE].last & 1))
		n_core_dis++;
	/* v7/R32 §2: MEM shuttle live at the wall — addr regs cycle {0x100,0x240} */
	if (pw[IDX_MEMRD].last == 0x100 || pw[IDX_MEMRD].last == 0x240 ||
	    pw[IDX_MEMWR].last == 0x100 || pw[IDX_MEMWR].last == 0x240)
		n_shuttle++;
	/* v7/R32 §2: CMD_FETCH full-word decode (TXHD 0x3114 fields) */
	if (pw[IDX_FETCH].last & 0x8000)
		n_fetch_busy++;
	if (pw[IDX_FETCH].last & 0x4000)
		n_fetch_ready++;
	/* v6/R31: PARSER_INT_STATUS per-bit toggle arbiter — count bit 0
	 * (startcode_found_int, invert model) vs bit 8 (word-address model)
	 * transitions between consecutive samples.
	 */
	pis = pw[IDX_PIS].last;
	if (pis_have) {
		if ((pis ^ pis_prev) & 0x1)
			n_pis_b0_tgl++;
		if ((pis ^ pis_prev) & 0x100)
			n_pis_b8_tgl++;
	}
	pis_prev = pis;
	pis_have = true;
	/* v8/R33 §1: CMD_STATUS field decode — parser_function[9:5]==31
	 * (field max) + cmd_status[4:0]==0 is the wall substate (the
	 * pcst=a41f03e0 signature, now programmatic).
	 */
	{
		u32 cs = pw[IDX_CMDST].last;

		if (((cs >> 5) & 0x1f) == 31)
			n_pcst_fn31++;
		if (((cs >> 5) & 0x1f) == 31 && (cs & 0x1f) == 0)
			n_pcst_wall++;
	}
	/* v8/R33 §2: MANUAL_CMD per the READ map (mcu LD feeds on it):
	 * parser_command(27:22)==0x29 = wall cmd on the manual port,
	 * cabac_context_ready(21) = the handshake bit. Naive ==0xa41f
	 * counter above kept as the write-map anchor.
	 */
	{
		u32 mc = pw[IDX_MANUAL].last;

		if (((mc >> 22) & 0x3f) == 0x29)
			n_manual_cmd29++;
		if (mc & BIT(21))
			n_cabac_ready++;
	}
	/* v8/R33 §6: LCU_INFO position witness (uiLin[23:12] = row where
	 * the parser died; nonzero => wall localizable inside the picture).
	 */
	if (pw[IDX_LCUINFO].last)
		n_lcu_nz++;
	/* v8/R33 §6: QUANT_READ marker-bit arbiter — TXHD RO markers
	 * [7]/[15]/[23]: all set => RO output (R32 lane-writes are no-ops);
	 * nonzero with markers clear => GXL drifted, command-port wins.
	 */
	{
		u32 q = pw[IDX_QUANT].last;

		if ((q & 0x808080) == 0x808080)
			n_quant_ro++;
		else if (q)
			n_quant_nomark++;
	}
	/* v9/R34 §5: ARBITER-1 — MANUAL_CMD cmd_status[20:16] vs CMD_STATUS
	 * cmd_status[4:0]: equal at every sample => the same status register
	 * is exposed on both ports; any mismatch => independent encodings
	 * (pcst decode stays empirical). ARBITER-2 gated on the pcst-wall
	 * substate (fn31 + st0, §1 wall signature): decodeBin[31] set +
	 * cabac_context_ready[21] clear => CABAC-context starvation
	 * CONFIRMED; ready set yet still at wall => completion lost
	 * upstream (H9 class). §1/§5d: CABAC_LEFT_INFO bit0 is the gate the
	 * mcu branched on right after the inject — record its value at wall
	 * samples (the exact gate input the mcu saw).
	 */
	{
		u32 cs = pw[IDX_CMDST].last;
		u32 mc = pw[IDX_MANUAL].last;
		bool wall = (((cs >> 5) & 0x1f) == 31) && ((cs & 0x1f) == 0);

		if (((mc >> 16) & 0x1f) == (cs & 0x1f))
			n_mcst_eq++;
		else
			n_mcst_ne++;
		if (wall) {
			if ((mc & BIT(31)) && !(mc & BIT(21)))
				n_wall_db_starved++;
			else if (mc & BIT(31))
				n_wall_db_ready++;
			else
				n_wall_db_idle++;
			if (pw[IDX_LEFT].last & 1)
				n_wall_left1++;
			else
				n_wall_left0++;
		}
	}
}

static struct task_struct *th;
static void __iomem *vbase;
static void __iomem *reg;
static u32 hist[256];
static u64 samples, n_step, n_chg;
static u64 t0;

static void rec(u64 ts_us, u32 val, const char *tag)
{
	pr_info("h13: %s t=%lluus val=0x%08x step=0x%02x lo=0x%02x\n",
		tag, ts_us, val, (val >> 8) & 0xff, val & 0xff);
}

static int poll_fn(void *d)
{
	u64 end = (u64)duration_ms * 1000ULL;
	u32 prev;
	u64 now;

	if (delay_ms)
		msleep(delay_ms);
	prev = readl(reg);
	while (!kthread_should_stop()) {
		u32 v;
		u64 ts;

		usleep_range(interval_us, interval_us + 400);
		v = readl(reg);
		if (cband)
			cb_sample();
		if (parserwin)
			pw_sample();
		now = ktime_get_ns();
		ts = (now - t0) / 1000;
		samples++;

		if ((v >> 8) & 0xff) {
			hist[(v >> 8) & 0xff]++;
			n_step++;
			if (n_step <= max_step_log)
				rec(ts, v, "STEP");
		}
		if (v != prev) {
			n_chg++;
			if (n_chg <= max_chg_log)
				rec(ts, v, "CHG ");
			prev = v;
		}
		if (ts >= end) {
			/* Sampling window done. Do NOT return: kthread_stop()
			 * in the exit path on a self-exited thread is a UAF
			 * (contract: thread lives until stopped). Idle here
			 * with no device reads. */
			pr_info("h13: WINDOW-DONE samples=%llu (idle until rmmod)\n",
				samples);
			while (!kthread_should_stop())
				msleep(200);
			break;
		}
	}
	return 0;
}

static int __init h13init(void)
{
	phys_addr_t pg = addr & PAGE_MASK;
	int i;

	vbase = ioremap(pg, PAGE_SIZE);
	if (!vbase)
		return -ENOMEM;
	reg = vbase + (addr & ~PAGE_MASK);

	if (cband) {
		for (i = 0; i < NCB; i++)
			cbio[i] = vbase + cb[i].off;
	}
	if (parserwin) {
		for (i = 0; i < NPW; i++)
			pwio[i] = vbase + pw[i].off;
	}

	t0 = ktime_get_ns();
	th = kthread_run(poll_fn, NULL, "h13poll");
	if (IS_ERR(th)) {
		iounmap(vbase);
		return PTR_ERR(th);
	}
	pr_info("h13: START addr=0x%lx interval=%uus duration=%ums delay=%ums cband=%u parserwin=%u (no reads until kthread past delay)\n",
		addr, interval_us, duration_ms, delay_ms, cband, parserwin);
	return 0;
}

static void __exit h13exit(void)
{
	int i, j, buckets = 0;
	int live = 0;

	if (th)
		kthread_stop(th);
	pr_info("h13: SUMMARY samples=%llu step_samples=%llu changes=%llu\n",
		samples, n_step, n_chg);
	for (i = 0; i < 256; i++)
		if (hist[i]) {
			pr_info("h13: HIST step=0x%02x count=%u\n", i, hist[i]);
			buckets++;
		}
	pr_info("h13: HIST buckets=%d (0 => step codes never observed at this interval)\n",
		buckets);
	if (cband) {
		for (i = 0; i < NCB; i++) {
			char buf[128];
			int len = 0;

			buf[0] = '\0';
			for (j = 0; j < min_t(int, cb[i].distinct, CB_MAX_DISTINCT); j++)
				len += scnprintf(buf + len, sizeof(buf) - len,
					 "0x%08x:%u ", cb[i].dval[j], cb[i].dcnt[j]);
			pr_info("h13: CBAND name=%s off=0x%08x changes=%llu first=0x%08x last=0x%08x distinct=%u vals=[%s]\n",
				cb[i].name, (u32)((addr & PAGE_MASK) + cb[i].off),
				cb[i].changes, cb[i].first, cb[i].last, cb[i].distinct, buf);
			if (i != IDX_CABAC && i != IDX_MPCW && cb[i].changes)
				live++;
		}
		pr_info("h13: CBAND-VERDICT csp_eq_cabac=%llu csp_nonzero=%llu cintvec_nonzero=%llu live_regs=%d => %s\n",
			n_csp_eq, n_csp_nz, n_cint_nz, live,
			live ? "C-BAND LIVE (writable latches: export-staging model)"
			     : "C-BAND STATIC (RO mirrors: vestigial on GXL)");
	}
	if (parserwin) {
		int plive = 0;

		for (i = 0; i < NPW; i++) {
			char buf[128];
			int len = 0;

			buf[0] = '\0';
			for (j = 0; j < min_t(int, pw[i].distinct, CB_MAX_DISTINCT); j++)
				len += scnprintf(buf + len, sizeof(buf) - len,
					 "0x%08x:%u ", pw[i].dval[j], pw[i].dcnt[j]);
			pr_info("h13: PWAND name=%s off=0x%08x changes=%llu first=0x%08x last=0x%08x distinct=%u vals=[%s]\n",
				pw[i].name, (u32)((addr & PAGE_MASK) + pw[i].off),
				pw[i].changes, pw[i].first, pw[i].last, pw[i].distinct, buf);
			if (pw[i].changes)
				plive++;
		}
		/* H15 primary discriminator: MANUAL_CMD stuck at 0xa41f =
		 * injection pending (parser frozen on the manual cmd);
		 * nonzero-but-not-0xa41f or all-zero = consumed/never staged
		 * (freeze downstream). Verdict tokens are grep-unambiguous.
		 */
		pr_info("h13: PW-VERDICT manual_pending=%llu manual_nonzero=%llu fetch_1000=%llu shift_bit20=%llu shift_bits74=%llu live_regs=%d => %s\n",
			n_manual_pending, n_manual_nz, n_fetch_1000,
			n_bit20, n_bits74, plive,
			n_manual_pending ? "MANUAL-PENDING" : "MANUAL-CONSUMED");
		/* v6/R31 arbiter (separate line: PW-VERDICT anchors unchanged):
		 * bit0 toggles + bit8 static => B-bit3=invert model confirmed;
		 * bit8 moves => word-address model reopens (guard would be bit 8);
		 * neither => PIS-STATIC, arbiter inconclusive this session.
		 */
		pr_info("h13: R31-VERDICT pis_bit0_tgl=%llu pis_bit8_tgl=%llu er_nonzero=%llu => %s\n",
			n_pis_b0_tgl, n_pis_b8_tgl, n_er_nz,
			n_pis_b8_tgl ? "BIT8-MOVE" :
			n_pis_b0_tgl ? "INVERT-MODEL" : "PIS-STATIC");
		/* v7/R32 arbiter line (separate: PW/R31 anchors unchanged):
		 * CORE-DISABLED = the mcu give-up arm disabled the parser core
		 * during this session (H12/P10 must re-enable from host);
		 * SHUTTLE-LIVE = MEM addr regs visited {0x100,0x240};
		 * FETCH-BUSY = any sample with CMD_FETCH bit15 set;
		 * STAGING-LANDS = SHIFT_STARTCODE last within 64 KB below the
		 * live SBC (a staged SBC copy, re-open R30 §6); DMEM-ONLY =
		 * startcode/reset-like constant (0/0x100/all-ones); else
		 * AMBIGUOUS (some other value — report raw sc_last).
		 */
		{
			u32 sc = pw[IDX_STARTCD].last;
			u32 sbc = pw[IDX_SBC].last;
			const char *arb = (sc == 0 || sc == 0x100 || sc == 0xffffffff)
				? "DMEM-ONLY"
				: (sc <= sbc && sbc - sc <= 0x10000)
				  ? "STAGING-LANDS" : "AMBIGUOUS";

			pr_info("h13: R32-VERDICT core_dis_samples=%llu shuttle_phase=%llu fetch_busy=%llu fetch_ready=%llu sc_last=0x%08x sbc_last=0x%08x => %s, %s, %s, %s\n",
				n_core_dis, n_shuttle, n_fetch_busy, n_fetch_ready,
				sc, sbc,
				n_core_dis ? "CORE-DISABLED" : "CORE-ENABLED",
				n_shuttle ? "SHUTTLE-LIVE" : "SHUTTLE-STATIC",
				n_fetch_busy ? "FETCH-BUSY" : "FETCH-IDLE",
				arb);
		}
		/* v8/R33 arbiter line (separate: PW/R31/R32 anchors
		 * unchanged). PCST-FN31 = parser_function==31 observed
		 * (wall substate reached, §1); PCST-WALL = fn31 AND status 0
		 * (exact a41f03e0-class signature). MANUAL-CMD29 = read-map
		 * parser_command==0x29 seen on the manual port (§2, the mcu
		 * re-injection is live); QUANT-RO vs QUANT-CMDPORT vs
		 * QUANT-ZERO settles the R32 command-port classification
		 * (§6); lcu_lin/lcuinfo_last = position witness (§6).
		 */
		{
			u32 li = pw[IDX_LCUINFO].last;

			pr_info("h13: R33-VERDICT pcst_fn31=%llu pcst_wall=%llu cmdst_last=0x%08x manual_cmd29=%llu cabac_ready=%llu lcu_nz=%llu lcuinfo_last=0x%08x lcu_lin=%u lcu_start_last=0x%08x quant_ro=%llu quant_nomark=%llu => %s, %s, %s, %s\n",
				n_pcst_fn31, n_pcst_wall, pw[IDX_CMDST].last,
				n_manual_cmd29, n_cabac_ready,
				n_lcu_nz, li, (li >> 12) & 0xfff,
				pw[IDX_LCUST].last, n_quant_ro, n_quant_nomark,
				n_pcst_wall ? "PCST-WALL" :
				n_pcst_fn31 ? "PCST-FN31" : "PCST-CLEAN",
				n_manual_cmd29 ? "MANUAL-CMD29" : "MANUAL-NO29",
				n_lcu_nz ? "LCU-POS" : "LCU-ZERO",
				(n_quant_ro && !n_quant_nomark) ? "QUANT-RO" :
				n_quant_nomark ? "QUANT-CMDPORT" : "QUANT-ZERO");
		}
		/* v9/R34 arbiter line (separate: PW/R31/R32/R33 anchors
		 * unchanged). MCST-SAMEPORT = the two cmd_status fields
		 * never disagree (one status reg on both ports);
		 * MCST-INDEPENDENT = any mismatch. CABAC-STARVED =
		 * decodeBin accepted with context never ready at the wall
		 * (R34 §3 sharpened wall story); CABAC-READY-LOST = ready
		 * set yet still at wall (completion lost upstream, H9
		 * class); CABAC-IDLE = decodeBin not set at wall samples;
		 * CABAC-NO-WALL = wall substate not reached this session.
		 * LEFTGATE-0/1 = CABAC_LEFT_INFO bit0 at the wall (which
		 * mcu arm: 1 = MEM-shuttle taken, 0 = CABAC RMW arm);
		 * LEFTGATE-NOWALL = no wall samples.
		 */
		pr_info("h13: R34-VERDICT mcst_eq=%llu mcst_ne=%llu db_starved=%llu db_ready=%llu db_idle=%llu left_last=0x%08x left_w1=%llu left_w0=%llu => %s, %s, %s\n",
			n_mcst_eq, n_mcst_ne,
			n_wall_db_starved, n_wall_db_ready, n_wall_db_idle,
			pw[IDX_LEFT].last, n_wall_left1, n_wall_left0,
			n_mcst_ne ? "MCST-INDEPENDENT" : "MCST-SAMEPORT",
			n_wall_db_starved ? "CABAC-STARVED" :
			n_wall_db_ready ? "CABAC-READY-LOST" :
			n_wall_db_idle ? "CABAC-IDLE" : "CABAC-NO-WALL",
			n_wall_left1 ? "LEFTGATE-1" :
			n_wall_left0 ? "LEFTGATE-0" : "LEFTGATE-NOWALL");
	}
	iounmap(vbase);
}

module_init(h13init);
module_exit(h13exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Read-only HEVC DEC_STATUS step-code poller (H13) + C debug band (H17) + parser window (H15/H16) + R31 element-read/PARSER_INT_STATUS arbiter (v6) + R32 core-disable/shuttle/fetch/staging verdicts (v7) + R33 pcst/MANUAL-readmap/LCU-pos/QUANT-marker verdicts (v8) + R34 mcst-eq/CABAC-starvation/LEFT-gate readback arbiters (v9)");
