# SPDX-License-Identifier: GPL-2.0
# Makefile for the Amlogic meson-amvdec video decoder driver

meson-amvdec-objs = esparser.o amvdec.o amvdec_helpers.o amvdec_platform.o
meson-amvdec-objs += amvdec_1.o amvdec_hevc.o
meson-amvdec-objs += codec_mpeg12.o
meson-amvdec-objs += codec_av1.o
# COMPAT(7.2): codec_vc1.o dropped (7.3-only VC1 stateless uAPI)
meson-amvdec-objs += codec_hevc_common.o codec_vp9.o codec_hevc.o
# COMPAT(7.2): codec_h264.o dropped (board kernel lacks CONFIG_V4L2_H264 helper lib)
meson-amvdec-objs += codec_h264_stub.o
meson-amvdec-objs += amvdec_tee.o

obj-$(CONFIG_VIDEO_MESON_AMVDEC) += meson-amvdec.o
