# SPDX-License-Identifier: GPL-2.0
# Merged HCodec driver: decode (VDEC_1/HEVC engines) + encode (HCODEC engine)
# sharing one owner for clocks, power bits and IRQs on meson-gxl/gxbb family.
obj-m += meson_hcodec.o

meson_hcodec-objs := vdec.o vdec_1.o vdec_hevc.o vdec_helpers.o vdec_platform.o \
	esparser.o codec_h264.o codec_hevc.o codec_hevc_common.o \
	codec_vp9.o codec_mpeg12.o \
	enc/encoder.o enc/venc_v4l2.o enc/compat.o
