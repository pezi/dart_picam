/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * video_encoder.hpp - what a recording needs from an H.264 encoder, whether
 * it is the hardware one (h264_encoder.hpp) or the software one
 * (soft_h264_encoder.hpp).
 */
#pragma once

#include <cstddef>
#include <cstdint>
#include <functional>
#include <memory>
#include <string>

namespace picam {

struct H264Params {
	uint32_t width = 0;
	uint32_t height = 0;
	uint32_t stride = 0;
	double fps = 30.0;
	int bitrate = 0;      /* 0 = keep the encoder's default */
	int intra_period = 0; /* 0 = keep the encoder's default */
	int profile = 0;      /* 0 high, 1 main, 2 baseline     */
	bool inline_headers = false;
	bool rec709 = false;  /* else SMPTE 170M                */
	bool full_range = false; /* sYCC, overrides rec709      */
};

/* One YUV420 frame, described for both kinds of encoder. */
struct VideoFrame {
	int fd = -1;     /* dmabuf holding the whole frame, -1 for plain memory */
	size_t size = 0; /* bytes of all planes                                */
	const uint8_t *y = nullptr;
	const uint8_t *u = nullptr;
	const uint8_t *v = nullptr;
	uint32_t stride = 0;
	uint32_t chroma_stride = 0;
};

class VideoEncoder
{
public:
	/* data (Annex-B), size, timestamp in microseconds, key frame */
	using OutputCallback = std::function<void(const uint8_t *, size_t, int64_t, bool)>;

	virtual ~VideoEncoder() = default;

	virtual bool start(const H264Params &params, OutputCallback output, std::string &error) = 0;
	/*
	 * Queues one frame. `keepalive` is held until the encoder has finished
	 * reading it. Returns false when the frame had to be dropped because the
	 * encoder is behind.
	 */
	virtual bool encodeFrame(const VideoFrame &frame, int64_t timestamp_us, std::shared_ptr<void> keepalive) = 0;
	/* Encodes the frames still queued, then stops. */
	virtual void stop() = 0;
	/*
	 * Frames that were queued and still are not in the video, because the
	 * encoder left them out or failed. Complete after stop().
	 */
	virtual uint64_t lostFrames() const { return 0; }
};

} /* namespace picam */
