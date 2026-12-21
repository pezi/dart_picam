/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * soft_frame.hpp - frames of cameras that do not deliver YUV420 (USB
 * webcams: YUYV or Motion JPEG), converted in software to planar YUV420.
 */
#pragma once

#include <cstddef>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

namespace picam {

/*
 * A planar YUV420 image (full range BT.601). The chroma planes follow the
 * luma plane with half its stride, the layout the H.264 encoder expects.
 */
struct I420Buffer {
	uint8_t *data = nullptr;
	size_t size = 0;
	int fd = -1; /* dmabuf, -1 for plain memory */
	uint32_t width = 0;
	uint32_t height = 0;
	uint32_t stride = 0;

	uint8_t *y() const { return data; }
	uint8_t *u() const { return data + static_cast<size_t>(stride) * height; }
	uint8_t *v() const { return u() + static_cast<size_t>(stride / 2) * ((height + 1) / 2); }
	uint32_t chromaStride() const { return stride / 2; }

	/* Brackets writing through `data`, for readers of the dmabuf. */
	void beginWrite();
	void endWrite();
};

/* Luma stride used for an image of `width` pixels. */
uint32_t i420_stride(uint32_t width);

/*
 * A fixed set of I420 buffers. They come from a DMA heap when there is one,
 * so that the hardware encoder can read them, and from malloc() otherwise.
 */
class I420Pool
{
public:
	~I420Pool();
	bool reset(uint32_t width, uint32_t height, unsigned int count);
	void clear();
	/* A free buffer, or nullptr when all are in use. Returns to the pool
	 * when the last reference goes away, also after reset(). */
	std::shared_ptr<I420Buffer> acquire();
	bool dmabuf() const { return shared_ && shared_->dmabuf; }

private:
	struct Shared {
		std::mutex mutex;
		std::vector<I420Buffer> buffers;
		std::vector<I420Buffer *> idle;
		bool dmabuf = false;
		~Shared();
	};
	std::shared_ptr<Shared> shared_;
};

/* Packed YUYV 4:2:2 to I420. `full_range` is false for video levels 16..235. */
void yuyv_to_i420(const uint8_t *src, uint32_t src_stride, I420Buffer &dst, bool full_range);

/* One JPEG image to I420. The image must have the size of `dst`. */
bool mjpeg_to_i420(const uint8_t *data, size_t size, I420Buffer &dst, std::string &error);

/* Half-size preview from separate planes. Destination dimensions must be even. */
void halve_i420(const uint8_t *y, const uint8_t *u, const uint8_t *v, uint32_t stride, I420Buffer &dst);

/* Mirrors the image in place. */
void flip_i420(I420Buffer &buffer, bool hflip, bool vflip);

/*
 * Scales the centre of `src` that has the aspect ratio of `dst` down (or
 * up) to the size of `dst`, averaging the covered pixels.
 */
void scale_i420(const I420Buffer &src, I420Buffer &dst);

} /* namespace picam */
