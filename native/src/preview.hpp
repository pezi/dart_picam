// Copyright (c) 2026, the dart_picam authors. BSD-style license, see LICENSE.
#pragma once

#include <cstdint>
#include <semaphore>
#include <thread>

#include "yuv_convert.hpp"

namespace picam {

/* The session's processing thread owns the top band. Its helper never
 * retains pointers into a request after convert() returns. */
class PreviewWorker {
public:
	~PreviewWorker()
	{
		if (thread_.joinable()) {
			job_ = nullptr;
			start_.release();
			thread_.join();
		}
	}

	void convert(const uint8_t *y, int stride, const uint8_t *u, const uint8_t *v,
		     int width, int height, uint8_t *dst, YuvMatrix matrix)
	{
		Job job{ y, stride, u, v, width, height, dst, matrix };
		if (static_cast<int64_t>(width) * height < 1280 * 720 || height < 4 || !available()) {
			job.run(0, height);
			return;
		}
		const int split = job.split();
		job_ = &job;
		start_.release();
		job.run(0, split);
		done_.acquire();
	}

private:
	struct Job {
		const uint8_t *y;
		int stride;
		const uint8_t *u, *v;
		int width, height;
		uint8_t *dst;
		YuvMatrix matrix;

		int split() const { return (height / 2) & ~1; }
		void run(int first, int end) const
		{
			const auto offset = static_cast<size_t>(first) * stride;
			yuv420_to_rgba(y + offset, stride, u + offset / 4, v + offset / 4, stride / 2,
				       width, end - first, dst + static_cast<size_t>(first) * width * 4,
				       width * 4, matrix);
		}
	};

	bool available()
	{
		if (!attempted_) {
			attempted_ = true;
			if (std::thread::hardware_concurrency() < 2)
				return false;
			try {
				thread_ = std::thread([this] {
					for (;;) {
						start_.acquire();
						if (!job_)
							return;
						job_->run(job_->split(), job_->height);
						done_.release();
					}
				});
			} catch (const std::system_error &) {
				return false;
			}
		}
		return thread_.joinable();
	}

	bool attempted_ = false;
	std::thread thread_;
	std::binary_semaphore start_{ 0 }, done_{ 0 };
	const Job *job_ = nullptr;
};

/* Count consumer pressure in windows of delivered frames. A single
 * pause cannot trigger a reduction. Recovery takes two clean windows. */
class PreviewPressure {
public:
	bool reduced() const { return reduced_; }
	void observe(uint32_t dropped)
	{
		if (dropped)
			++misses_;
		if (++frames_ < 15)
			return;
		if (misses_ >= 4)
			reduced_ = true;
		clean_ = misses_ ? 0 : clean_ + 1;
		if (clean_ >= 2)
			reduced_ = false;
		misses_ = frames_ = 0;
	}

private:
	unsigned frames_ = 0, misses_ = 0, clean_ = 0;
	bool reduced_ = false;
};

} /* namespace picam */
