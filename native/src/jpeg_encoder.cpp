/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * jpeg_encoder.cpp - YUV420 to JPEG with libjpeg(-turbo).
 *
 * The planes are handed to libjpeg as raw data, so no colour conversion or
 * chroma subsampling has to be done on the CPU.
 */
#include "jpeg_encoder.hpp"

#include <algorithm>
#include <csetjmp>
#include <cstdio>
#include <cstdlib>
#include <memory>
#include <vector>

#include <jpeglib.h>

namespace picam {

namespace {

struct ErrorManager {
	jpeg_error_mgr pub;
	jmp_buf jump;
	char message[JMSG_LENGTH_MAX];
};

void on_error(j_common_ptr cinfo)
{
	ErrorManager *err = reinterpret_cast<ErrorManager *>(cinfo->err);
	(*cinfo->err->format_message)(cinfo, err->message);
	longjmp(err->jump, 1);
}

/*
 * libjpeg reads whole MCUs: rows of 16 luma / 8 chroma lines and widths
 * rounded up to 16 / 8 samples. Returns a plane whose rows are safe to read
 * for `needed` bytes, copying into `storage` only when the source stride is
 * too small.
 */
const uint8_t *padded_plane(const uint8_t *src, int stride, int width, int height, int needed,
			    std::vector<uint8_t> &storage, int *out_stride)
{
	if (stride >= needed) {
		*out_stride = stride;
		return src;
	}
	storage.resize(static_cast<size_t>(needed) * height);
	for (int r = 0; r < height; r++) {
		uint8_t *d = storage.data() + static_cast<size_t>(r) * needed;
		std::copy(src + static_cast<long>(r) * stride, src + static_cast<long>(r) * stride + width, d);
		std::fill(d + width, d + needed, d[width - 1]);
	}
	*out_stride = needed;
	return storage.data();
}

} /* namespace */

/*
 * GCC warns about every argument that is live across setjmp(). None of them
 * is modified after it, so their values are defined after a longjmp().
 */
#if defined(__GNUC__) && !defined(__clang__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wclobbered"
#endif

bool encode_jpeg_yuv420(const uint8_t *y, int y_stride, const uint8_t *u, const uint8_t *v,
			int c_stride, int width, int height, int quality, uint8_t **out,
			unsigned long *out_size, std::string &error)
{
	if (width <= 0 || height <= 0) {
		error = "invalid image size";
		return false;
	}
	if (quality <= 0)
		quality = 93;
	quality = std::min(quality, 100);

	const int c_width = (width + 1) / 2;
	const int c_height = (height + 1) / 2;
	std::vector<uint8_t> y_copy, u_copy, v_copy;
	int ys, us, vs;
	const uint8_t *yp = padded_plane(y, y_stride, width, height, (width + 15) & ~15, y_copy, &ys);
	const uint8_t *up = padded_plane(u, c_stride, c_width, c_height, (c_width + 7) & ~7, u_copy, &us);
	const uint8_t *vp = padded_plane(v, c_stride, c_width, c_height, (c_width + 7) & ~7, v_copy, &vs);

	/*
	 * Everything libjpeg modifies lives on the heap, so its state is well
	 * defined after a longjmp() out of the library.
	 */
	struct State {
		jpeg_compress_struct cinfo;
		ErrorManager jerr;
		unsigned char *mem = nullptr;
		unsigned long length = 0;
	};
	std::unique_ptr<State> state(new State());
	jpeg_compress_struct &cinfo = state->cinfo;
	ErrorManager &jerr = state->jerr;
	unsigned char *&mem = state->mem;
	unsigned long &length = state->length;

	cinfo.err = jpeg_std_error(&jerr.pub);
	jerr.pub.error_exit = on_error;
	if (setjmp(jerr.jump)) {
		error = std::string("JPEG encoder: ") + jerr.message;
		jpeg_destroy_compress(&cinfo);
		free(mem);
		return false;
	}

	jpeg_create_compress(&cinfo);
	cinfo.image_width = width;
	cinfo.image_height = height;
	cinfo.input_components = 3;
	cinfo.in_color_space = JCS_YCbCr;
	jpeg_set_defaults(&cinfo);
	cinfo.raw_data_in = TRUE;
	cinfo.comp_info[0].h_samp_factor = 2;
	cinfo.comp_info[0].v_samp_factor = 2;
	cinfo.comp_info[1].h_samp_factor = 1;
	cinfo.comp_info[1].v_samp_factor = 1;
	cinfo.comp_info[2].h_samp_factor = 1;
	cinfo.comp_info[2].v_samp_factor = 1;
	jpeg_set_quality(&cinfo, quality, TRUE);
	jpeg_mem_dest(&cinfo, &mem, &length);
	jpeg_start_compress(&cinfo, TRUE);

	const uint8_t *y_last = yp + static_cast<long>(height - 1) * ys;
	const uint8_t *u_last = up + static_cast<long>(c_height - 1) * us;
	const uint8_t *v_last = vp + static_cast<long>(c_height - 1) * vs;
	JSAMPROW y_rows[16], u_rows[8], v_rows[8];
	const uint8_t *y_row = yp, *u_row = up, *v_row = vp;
	while (cinfo.next_scanline < cinfo.image_height) {
		for (int i = 0; i < 16; i++, y_row += ys)
			y_rows[i] = const_cast<JSAMPROW>(std::min(y_row, y_last));
		for (int i = 0; i < 8; i++, u_row += us, v_row += vs) {
			u_rows[i] = const_cast<JSAMPROW>(std::min(u_row, u_last));
			v_rows[i] = const_cast<JSAMPROW>(std::min(v_row, v_last));
		}
		JSAMPARRAY rows[] = { y_rows, u_rows, v_rows };
		jpeg_write_raw_data(&cinfo, rows, 16);
	}

	jpeg_finish_compress(&cinfo);
	jpeg_destroy_compress(&cinfo);
	*out = mem;
	*out_size = length;
	return true;
}

#if defined(__GNUC__) && !defined(__clang__)
#pragma GCC diagnostic pop
#endif

} /* namespace picam */
