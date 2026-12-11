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

static void __iomem *cbio[NCB];
static u64 n_csp_eq, n_csp_nz, n_cint_nz;

static void cb_sample(void)
{
	int i, j;
	u32 v;

	for (i = 0; i < NCB; i++) {
		v = readl(cbio[i]);
		cb[i].last = v;
		if (!cb[i].seen) {
			cb[i].seen = 1;
			cb[i].first = v;
			cb[i].prev = v;
			cb[i].dval[0] = v;
			cb[i].dcnt[0] = 1;
			cb[i].distinct = 1;
			continue;
		}
		if (cb[i].prev != v) {
			cb[i].changes++;
			if (cb[i].distinct <= CB_MAX_DISTINCT) {
				for (j = 0; j < cb[i].distinct; j++)
					if (cb[i].dval[j] == v) {
						cb[i].dcnt[j]++;
						break;
					}
				if (j == CB_MAX_DISTINCT) {
					if (cb[i].distinct < CB_MAX_DISTINCT) {
						cb[i].dval[cb[i].distinct] = v;
						cb[i].dcnt[cb[i].distinct] = 1;
						cb[i].distinct++;
					} else {
						cb[i].distinct++;	/* overflow marker */
					}
				}
			}
			cb[i].prev = v;
		}
	}
	if (cb[IDX_CSP].last == cb[IDX_CABAC].last)
		n_csp_eq++;
	if (cb[IDX_CSP].last)
		n_csp_nz++;
	if (cb[IDX_CINTV].last)
		n_cint_nz++;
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

	t0 = ktime_get_ns();
	th = kthread_run(poll_fn, NULL, "h13poll");
	if (IS_ERR(th)) {
		iounmap(vbase);
		return PTR_ERR(th);
	}
	pr_info("h13: START addr=0x%lx interval=%uus duration=%ums delay=%ums cband=%u (no reads until kthread past delay)\n",
		addr, interval_us, duration_ms, delay_ms, cband);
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
	iounmap(vbase);
}

module_init(h13init);
module_exit(h13exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Read-only HEVC DEC_STATUS step-code poller (H13) + C debug band (H17)");
