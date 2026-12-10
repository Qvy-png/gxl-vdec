/* SPDX-License-Identifier: GPL-2.0+ */
/*
 * COMPAT(7.2): uAPI constants present in chewitt's amlogic-7.3.y branch but
 * missing from the rouge 7.2 worktree headers. Pure fourcc constants, safe to
 * define locally. VC1 codec support itself is DROPPED from this build
 * (Makefile + amvdec_platform.c + amvdec.c edits, marked COMPAT(7.2)).
 */
#ifndef _AMVDEC_COMPAT_H_
#define _AMVDEC_COMPAT_H_

#include <linux/videodev2.h>

#ifndef V4L2_PIX_FMT_AM21C
#define V4L2_PIX_FMT_AM21C v4l2_fourcc('A', 'M', '2', '1') /* Amlogic FBC scatter */
#endif
#ifndef V4L2_PIX_FMT_AM21B
#define V4L2_PIX_FMT_AM21B v4l2_fourcc('A', 'M', '2', 'B') /* Amlogic FBC basic */
#endif
#ifndef V4L2_PIX_FMT_VC1_SLICE
#define V4L2_PIX_FMT_VC1_SLICE v4l2_fourcc('S', 'V', 'C', '1') /* dead branch here */
#endif

#endif /* _AMVDEC_COMPAT_H_ */
