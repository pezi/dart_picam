/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * video_sink.hpp - destinations for an encoded H.264 stream.
 */
#pragma once

#include <cstdint>
#include <cstdio>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

namespace picam {

/* Receives one encoder output buffer (Annex-B) per call. */
class VideoSink
{
public:
	virtual ~VideoSink() = default;
	/* Returns false on failure; error() then describes it. */
	virtual bool write(const uint8_t *data, size_t size, int64_t timestamp_us, bool keyframe) = 0;
	/*
	 * One encoded packet of the sound track with `samples` samples at 48 kHz.
	 * May be called from another thread than write(). Only containers with a
	 * sound track accept it.
	 */
	virtual bool writeAudio(const uint8_t *data, size_t size, uint32_t samples) { return false; }
	/* Finalises the file. Must be called exactly once. */
	virtual bool finish() = 0;
	/* On the video writer thread, after a successful write. */
	virtual bool hasPicture() const = 0;
	const std::string &error() const { return error_; }
	uint64_t bytesWritten() const { return bytes_; }

protected:
	std::string error_;
	uint64_t bytes_ = 0;
};

/* Raw Annex-B elementary stream (.h264). */
class RawFileSink : public VideoSink
{
public:
	~RawFileSink() override;
	bool open(const std::string &path);
	bool write(const uint8_t *data, size_t size, int64_t timestamp_us, bool keyframe) override;
	bool finish() override;
	bool hasPicture() const override { return has_picture_; }

private:
	FILE *file_ = nullptr;
	bool has_picture_ = false;
};

/*
 * Minimal MP4 (ISO BMFF) writer for one H.264 video track without B-frames
 * and an optional Opus sound track. Layout: ftyp, mdat (64-bit size), moov.
 * The moov box is written by finish(), so a file is only playable after
 * recording was stopped.
 */
class Mp4Sink : public VideoSink
{
public:
	Mp4Sink(uint32_t width, uint32_t height, double fps);
	~Mp4Sink() override;
	bool open(const std::string &path);
	/*
	 * Adds an Opus sound track; call it before the first write. `pre_skip` is
	 * the number of samples a decoder discards at the start.
	 */
	void enableAudio(int channels, int pre_skip);
	bool write(const uint8_t *data, size_t size, int64_t timestamp_us, bool keyframe) override;
	bool writeAudio(const uint8_t *data, size_t size, uint32_t samples) override;
	bool hasPicture() const override { return !samples_.empty(); }
	bool finish() override;

private:
	struct Sample {
		uint64_t offset;
		uint32_t size;
		int64_t timestamp_us;
		bool keyframe;
	};

	struct AudioSample {
		uint64_t offset;
		uint32_t size;
		uint32_t samples;
	};

	bool put(const void *data, size_t size);
	std::vector<uint8_t> buildMoov() const;

	std::mutex mutex_; /* video and sound arrive on different threads */
	FILE *file_ = nullptr;
	uint32_t width_;
	uint32_t height_;
	double fps_;
	uint64_t mdat_header_pos_ = 0;
	uint64_t pos_ = 0;
	std::vector<uint8_t> sps_;
	std::vector<uint8_t> pps_;
	std::vector<Sample> samples_;
	std::vector<uint8_t> scratch_;
	bool audio_ = false;
	int audio_channels_ = 1;
	int audio_pre_skip_ = 0;
	std::vector<AudioSample> audio_samples_;
};

/* One NAL unit inside an Annex-B buffer (without its start code). */
struct NalUnit {
	const uint8_t *data;
	size_t size;
	int type() const { return size ? (data[0] & 0x1F) : 0; }
};

/* Splits an Annex-B buffer at its 3 or 4 byte start codes. */
std::vector<NalUnit> split_annexb(const uint8_t *data, size_t size);

} /* namespace picam */
