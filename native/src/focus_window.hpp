/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 */
#pragma once

#include <algorithm>
#include <libcamera/geometry.h>

namespace picam {

/* Focus on one fifth of each displayed dimension. Shift edge windows
 * inwards so the metering area stays entirely within the sensor crop. */
inline libcamera::Rectangle focus_window(const libcamera::Rectangle &crop, double x, double y,
					 bool hflip, bool vflip)
{
	auto offset = [](double position, unsigned int size, unsigned int window) {
		return std::clamp(static_cast<int>(position * size) - static_cast<int>(window / 2),
				  0, static_cast<int>(size - window));
	};
	unsigned int w = std::max(1u, crop.width / 5), h = std::max(1u, crop.height / 5);
	return { crop.x + offset(hflip ? 1 - x : x, crop.width, w),
		 crop.y + offset(vflip ? 1 - y : y, crop.height, h), w, h };
}

} /* namespace picam */
