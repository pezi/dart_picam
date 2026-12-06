/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * yuv_convert.hpp - planar YUV420 to RGBA8888 conversion.
 */
#pragma once

#include <cstdint>

namespace picam {

enum class YuvMatrix {
	Full601,    /* sYCC / JPEG   */
	Limited601, /* SMPTE 170M    */
	Limited709  /* Rec. 709      */
};

/*
 * Converts an I420 image to RGBA (byte order R, G, B, A; alpha 0xFF).
 * `width` and `height` are in pixels; odd sizes are supported.
 */
void yuv420_to_rgba(const uint8_t *y, int y_stride, const uint8_t *u, const uint8_t *v,
		    int c_stride, int width, int height, uint8_t *dst, int dst_stride,
		    YuvMatrix matrix);

} /* namespace picam */
