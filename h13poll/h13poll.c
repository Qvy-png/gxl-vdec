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

	vbase = ioremap(pg, PAGE_SIZE);
	if (!vbase)
		return -ENOMEM;
	reg = vbase + (addr & ~PAGE_MASK);

	t0 = ktime_get_ns();
	th = kthread_run(poll_fn, NULL, "h13poll");
	if (IS_ERR(th)) {
		iounmap(vbase);
		return PTR_ERR(th);
	}
	pr_info("h13: START addr=0x%lx interval=%uus duration=%ums delay=%ums (no reads until kthread past delay)\n",
		addr, interval_us, duration_ms, delay_ms);
	return 0;
}

static void __exit h13exit(void)
{
	int i, buckets = 0;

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
	iounmap(vbase);
}

module_init(h13init);
module_exit(h13exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Read-only HEVC DEC_STATUS step-code poller (H13)");
