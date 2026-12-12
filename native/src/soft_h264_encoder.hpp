/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * soft_h264_encoder.hpp - H.264 software encoder (OpenH264), for systems
 * without the hardware encoder such as the Raspberry Pi 5. Without
 * PICAM_HAVE_OPENH264 it reports "unsupported".
 */
#pragma once

#include "video_encoder.hpp"

namespace picam {

/* Whether the library was built with the software encoder. */
bool soft_h264_supported();

class SoftH264Encoder : public VideoEncoder
{
public:
	SoftH264Encoder();
	~SoftH264Encoder() override;

	/*
	 * `fn` is called once, from the encoder thread, when the encoder fails
	 * during a recording. It then encodes nothing more: encodeFrame() returns
	 * false. Set it before start().
	 */
	void onFailure(std::function<void()> fn);

	bool start(const H264Params &params, OutputCallback output, std::string &error) override;
	bool encodeFrame(const VideoFrame &frame, int64_t timestamp_us, std::shared_ptr<void> keepalive) override;
	void stop() override;
	uint64_t lostFrames() const override;

private:
	struct Impl;
	std::unique_ptr<Impl> impl_;
};

} /* namespace picam */
