/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * jpeg_encoder.hpp - YUV420 to JPEG with libjpeg(-turbo).
 */
#pragma once

#include <cstdint>
#include <string>

namespace picam {

/*
 * Encodes a planar YUV420 (full range BT.601) image. On success `*out` is a
 * malloc()ed buffer of `*out_size` bytes owned by the caller.
 */
bool encode_jpeg_yuv420(const uint8_t *y, int y_stride, const uint8_t *u, const uint8_t *v,
			int c_stride, int width, int height, int quality, uint8_t **out,
			unsigned long *out_size, std::string &error);

} /* namespace picam */
