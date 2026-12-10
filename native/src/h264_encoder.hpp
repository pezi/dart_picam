/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * h264_encoder.hpp - H.264 hardware encoder (V4L2 M2M, bcm2835-codec).
 *
 * The buffer handling follows rpicam-apps' encoder/h264_encoder.cpp
 * (BSD-2-Clause, Copyright (C) 2020 Raspberry Pi Ltd).
 */
#pragma once

#include <array>
#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <functional>
#include <memory>
#include <mutex>
#include <queue>
#include <string>
#include <thread>

namespace picam {

struct H264Params {
	uint32_t width = 0;
	uint32_t height = 0;
	uint32_t stride = 0;
	double fps = 30.0;
	int bitrate = 0;      /* 0 = keep the driver default  */
	int intra_period = 0; /* 0 = keep the driver default  */
	int profile = 0;      /* 0 high, 1 main, 2 baseline   */
	bool inline_headers = false;
	bool rec709 = false;  /* else SMPTE 170M              */
	bool full_range = false; /* sYCC, overrides rec709    */
};

class H264Encoder
{
public:
	/* data, size, timestamp in microseconds, key frame */
	using OutputCallback = std::function<void(const uint8_t *, size_t, int64_t, bool)>;

	H264Encoder();
	~H264Encoder();

	/* Finds the encoder device, configures it and starts its threads. */
	bool start(const H264Params &params, OutputCallback output, std::string &error);
	/*
	 * Queues one frame given as a dmabuf. `keepalive` is held until the
	 * encoder has finished reading the buffer. Returns false when the
	 * frame had to be dropped.
	 */
	bool encode(int fd, size_t size, int64_t timestamp_us, std::shared_ptr<void> keepalive);
	/* Waits for pending frames, then stops and releases the device. */
	void stop();

	uint64_t framesIn() const { return frames_in_; }
	uint64_t framesOut() const { return frames_out_; }

	/* Path of the bcm2835 H.264 encoder node, empty when there is none. */
	static std::string findDevice();

private:
	static constexpr int kNumOutputBuffers = 6;
	static constexpr int kNumCaptureBuffers = 12;

	struct CaptureBuffer {
		void *mem = nullptr;
		size_t size = 0;
	};
	struct OutputItem {
		void *mem;
		size_t bytes_used;
		size_t length;
		unsigned int index;
		bool keyframe;
		int64_t timestamp_us;
	};

	void pollThread();
	void outputThread();
	void cleanup();

	int fd_ = -1;
	bool streaming_ = false;
	OutputCallback output_;

	std::mutex input_mutex_;
	std::queue<int> input_available_;
	std::array<std::shared_ptr<void>, kNumOutputBuffers> input_keepalive_;

	std::array<CaptureBuffer, kNumCaptureBuffers> capture_;
	int num_capture_ = 0;

	std::mutex output_mutex_;
	std::condition_variable output_cond_;
	std::queue<OutputItem> output_queue_;

	std::thread poll_thread_;
	std::thread output_thread_;
	std::atomic<bool> abort_poll_{ false };
	std::atomic<bool> abort_output_{ false };
	std::atomic<uint64_t> frames_in_{ 0 };
	std::atomic<uint64_t> frames_out_{ 0 };
};

} /* namespace picam */
