// SPDX-License-Identifier: GPL-2.0+
/*
 * COMPAT(7.2): stubs replacing codec_h264.c, which is dropped from this
 * build because the rouge 7.2 board kernel has no CONFIG_V4L2_H264 helper
 * library (v4l2_h264_build_*_ref_lists). No H264_SLICE format is registered
 * in amvdec_platform.c either, so every call site in esparser.c is
 * unreachable at runtime; these exist purely to satisfy the link.
 * If one ever executes, it is a bug: WARN + inert return.
 */

#include "amvdec.h"
#include "codec_h264.h"

bool meson_amvdec_codec_h264_multi_busy(struct amvdec_session *sess)
{
	WARN_ON_ONCE(1);
	return false;
}

void meson_amvdec_codec_h264_multi_finish_picture(struct amvdec_session *sess)
{
	WARN_ON_ONCE(1);
}

void meson_amvdec_codec_h264_multi_discard_capture(struct amvdec_session *sess, u32 vb2_idx)
{
	WARN_ON_ONCE(1);
}

void meson_amvdec_codec_h264_multi_hold_src(struct amvdec_session *sess,
					    struct vb2_v4l2_buffer *vbuf)
{
	WARN_ON_ONCE(1);
}

const u8 *meson_amvdec_codec_h264_scan_copy(struct amvdec_session *sess, const u8 *src,
					    u32 len, u32 cap)
{
	WARN_ON_ONCE(1);
	return src;
}

int meson_amvdec_codec_h264_multi_feed_buffer(struct amvdec_session *sess,
					      struct vb2_buffer *vb)
{
	WARN_ON_ONCE(1);
	return -EOPNOTSUPP;
}

void meson_amvdec_codec_h264_multi_set_params(struct amvdec_session *sess,
					      const struct v4l2_ctrl_h264_sps *sps,
					      const struct v4l2_ctrl_h264_pps *pps,
					      const struct v4l2_ctrl_h264_decode_params *dec)
{
	WARN_ON_ONCE(1);
}

void meson_amvdec_codec_h264_multi_set_slice_refs(struct amvdec_session *sess,
						  const struct h264_slice_refs *sr)
{
	WARN_ON_ONCE(1);
}

int meson_amvdec_codec_h264_multi_headers(struct amvdec_session *sess,
					  const struct v4l2_ctrl_h264_sps *sps,
					  const struct v4l2_ctrl_h264_pps *pps,
					  const struct v4l2_ctrl_h264_scaling_matrix *sm,
					  bool force, u8 *dst, u32 cap, u32 *len)
{
	WARN_ON_ONCE(1);
	return -EOPNOTSUPP;
}
