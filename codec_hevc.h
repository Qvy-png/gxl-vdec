/* SPDX-License-Identifier: GPL-2.0+ */
/*
 * Copyright (C) 2018 Maxime Jourdan <maxi.jourdan@wanadoo.fr>
 */

#ifndef __MESON_VDEC_CODEC_HEVC_H_
#define __MESON_VDEC_CODEC_HEVC_H_

#include "vdec.h"

extern struct amvdec_codec_ops codec_hevc_ops;

/* Vendor gxl_hevc.bin uCode + protocol switch (module param, codec_hevc.c) */
extern bool hevc_vendor_mc;

#endif
