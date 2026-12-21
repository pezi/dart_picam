// Copyright (c) 2026, the dart_picam authors. BSD-style license, see LICENSE.
#pragma once
#include "yuv_convert.hpp"
#include <memory>

namespace picam {

struct DmaPlane {
	int fd, offset, pitch;
};

/* Input belongs to the current camera request and is borrowed only for draw(). */
class PreviewTexture {
public:
	static std::unique_ptr<PreviewTexture> create();
	virtual ~PreviewTexture() = default;
	virtual int64_t id() const = 0;
	enum class Result { Submitted, Busy, Failed };
	virtual Result draw(const DmaPlane planes[3], int width, int height, YuvMatrix matrix) = 0;
};

} // namespace picam
