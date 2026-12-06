/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * yuv_convert.cpp - planar YUV420 to RGBA8888 conversion (NEON + scalar).
 */
#include "yuv_convert.hpp"

#if defined(__aarch64__) || defined(__ARM_NEON)
#include <arm_neon.h>
#define PICAM_HAVE_NEON 1
#endif

namespace picam {

namespace {

/* Fixed point coefficients with 6 fractional bits. */
struct Coeffs {
	int y_offset; /* subtracted from Y              */
	int y_gain;   /* Y scale                        */
	int rv;       /* R += rv * (V - 128)            */
	int gu;       /* G -= gu * (U - 128)            */
	int gv;       /* G -= gv * (V - 128)            */
	int bu;       /* B += bu * (U - 128)            */
};

const Coeffs &coeffs(YuvMatrix m)
{
	static const Coeffs full601 = { 0, 64, 90, 22, 46, 113 };
	static const Coeffs limited601 = { 16, 75, 102, 25, 52, 129 };
	static const Coeffs limited709 = { 16, 75, 115, 14, 34, 135 };
	switch (m) {
	case YuvMatrix::Limited601:
		return limited601;
	case YuvMatrix::Limited709:
		return limited709;
	case YuvMatrix::Full601:
	default:
		return full601;
	}
}

inline uint8_t clamp8(int v)
{
	return v < 0 ? 0 : (v > 255 ? 255 : static_cast<uint8_t>(v));
}

inline void pixel(const Coeffs &c, int y, int u, int v, uint8_t *dst)
{
	int yy = (y - c.y_offset) * c.y_gain;
	u -= 128;
	v -= 128;
	dst[0] = clamp8((yy + c.rv * v) >> 6);
	dst[1] = clamp8((yy - c.gu * u - c.gv * v) >> 6);
	dst[2] = clamp8((yy + c.bu * u) >> 6);
	dst[3] = 0xFF;
}

void row_scalar(const Coeffs &c, const uint8_t *y, const uint8_t *u, const uint8_t *v, int from,
		int width, uint8_t *dst)
{
	for (int x = from; x < width; x++)
		pixel(c, y[x], u[x >> 1], v[x >> 1], dst + 4 * x);
}

#ifdef PICAM_HAVE_NEON
/* Converts 16 pixels per iteration, returns the number of pixels done. */
int row_neon(const Coeffs &c, const uint8_t *y, const uint8_t *u, const uint8_t *v, int width,
	     uint8_t *dst)
{
	const int16x8_t y_off = vdupq_n_s16(static_cast<int16_t>(c.y_offset));
	const int16x8_t c128 = vdupq_n_s16(128);
	const uint8x16_t alpha = vdupq_n_u8(0xFF);
	int x = 0;
	for (; x + 16 <= width; x += 16) {
		uint8x16_t yv = vld1q_u8(y + x);
		int16x8_t y_lo = vreinterpretq_s16_u16(vmovl_u8(vget_low_u8(yv)));
		int16x8_t y_hi = vreinterpretq_s16_u16(vmovl_u8(vget_high_u8(yv)));
		y_lo = vmulq_n_s16(vsubq_s16(y_lo, y_off), static_cast<int16_t>(c.y_gain));
		y_hi = vmulq_n_s16(vsubq_s16(y_hi, y_off), static_cast<int16_t>(c.y_gain));

		int16x8_t uu = vsubq_s16(vreinterpretq_s16_u16(vmovl_u8(vld1_u8(u + (x >> 1)))), c128);
		int16x8_t vv = vsubq_s16(vreinterpretq_s16_u16(vmovl_u8(vld1_u8(v + (x >> 1)))), c128);

		int16x8_t r_c = vmulq_n_s16(vv, static_cast<int16_t>(c.rv));
		int16x8_t g_c = vaddq_s16(vmulq_n_s16(uu, static_cast<int16_t>(c.gu)),
					  vmulq_n_s16(vv, static_cast<int16_t>(c.gv)));
		int16x8_t b_c = vmulq_n_s16(uu, static_cast<int16_t>(c.bu));

		/* every chroma sample covers two pixels */
		int16x8_t r_lo = vzip1q_s16(r_c, r_c), r_hi = vzip2q_s16(r_c, r_c);
		int16x8_t g_lo = vzip1q_s16(g_c, g_c), g_hi = vzip2q_s16(g_c, g_c);
		int16x8_t b_lo = vzip1q_s16(b_c, b_c), b_hi = vzip2q_s16(b_c, b_c);

		uint8x16x4_t out;
		out.val[0] = vcombine_u8(vqshrun_n_s16(vqaddq_s16(y_lo, r_lo), 6),
					 vqshrun_n_s16(vqaddq_s16(y_hi, r_hi), 6));
		out.val[1] = vcombine_u8(vqshrun_n_s16(vqsubq_s16(y_lo, g_lo), 6),
					 vqshrun_n_s16(vqsubq_s16(y_hi, g_hi), 6));
		out.val[2] = vcombine_u8(vqshrun_n_s16(vqaddq_s16(y_lo, b_lo), 6),
					 vqshrun_n_s16(vqaddq_s16(y_hi, b_hi), 6));
		out.val[3] = alpha;
		vst4q_u8(dst + 4 * x, out);
	}
	return x;
}
#endif

} /* namespace */

void yuv420_to_rgba(const uint8_t *y, int y_stride, const uint8_t *u, const uint8_t *v,
		    int c_stride, int width, int height, uint8_t *dst, int dst_stride,
		    YuvMatrix matrix)
{
	const Coeffs &c = coeffs(matrix);
	for (int row = 0; row < height; row++) {
		const uint8_t *yr = y + static_cast<long>(row) * y_stride;
		const uint8_t *ur = u + static_cast<long>(row >> 1) * c_stride;
		const uint8_t *vr = v + static_cast<long>(row >> 1) * c_stride;
		uint8_t *dr = dst + static_cast<long>(row) * dst_stride;
		int done = 0;
#ifdef PICAM_HAVE_NEON
		done = row_neon(c, yr, ur, vr, width, dr);
#endif
		row_scalar(c, yr, ur, vr, done, width, dr);
	}
}

} /* namespace picam */
