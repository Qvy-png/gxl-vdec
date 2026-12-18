/* SPDX-License-Identifier: GPL-2.0+ */
/*
 * Copyright (C) 2018 BayLibre, SAS
 * Author: Maxime Jourdan <mjourdan@baylibre.com>
 */

#ifndef __MESON_VDEC_ESPARSER_H_
#define __MESON_VDEC_ESPARSER_H_

#include <linux/platform_device.h>

#include "vdec.h"

int esparser_init(struct platform_device *pdev, struct amvdec_core *core);
int esparser_power_up(struct amvdec_session *sess);
void esparser_power_down(struct amvdec_session *sess);

/**
 * esparser_queue_eos() - write End Of Stream sequence to the ESPARSER
 *
 * @core: vdec core struct
 * @data: EOS sequence
 * @len: length of EOS sequence
 */
int esparser_queue_eos(struct amvdec_session *sess, const u8 *data, u32 len);

/**
 * esparser_force_feed() - push the oldest ready src buffer ignoring
 * the normal vififo/dst-buf flow-control gates. Used by the HEVC
 * recovery path when the uCode is starved mid-slice (AMRISC_PARSER_REQ).
 *
 * @sess: decoder session
 */
void esparser_force_feed(struct amvdec_session *sess, u32 stream_rd_ptr);

extern int esparser_hevc_reanchor_rp;

/**
 * esparser_restart_search() - re-arm a halted esparser search
 *
 * @sess: decoder session
 * @stream_rd_ptr: DOS stream read pointer to rewind the search to
 */
void esparser_restart_search(struct amvdec_session *sess, u32 stream_rd_ptr);

/**
 * esparser_refetch_region() - re-issue a PFIFO fetch over live vififo data
 *
 * @sess: decoder session
 * @addr: DMA address of the region start (vififo + rd offset)
 * @size: bytes remaining to deliver
 */
void esparser_refetch_region(struct amvdec_session *sess,
			     dma_addr_t addr, u32 size);
void esparser_rearm_feed(struct amvdec_session *sess);

/**
 * esparser_queue_all_src() - work handler that writes as many src buffers
 * as possible to the ESPARSER
 *
 * @work: work struct
 */
void esparser_queue_all_src(struct work_struct *work);

#define ESPARSER_MIN_PACKET_SIZE SZ_4K

#endif
