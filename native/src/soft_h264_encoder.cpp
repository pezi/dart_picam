/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * soft_h264_encoder.cpp - H.264 software encoder (OpenH264).
 */
#include "soft_h264_encoder.hpp"

#ifdef PICAM_HAVE_OPENH264

#include <algorithm>
#include <atomic>
#include <condition_variable>
#include <deque>
#include <mutex>
#include <thread>
#include <vector>

#include <wels/codec_api.h>

namespace picam {

namespace {

/* Frames waiting for the encoder; one more arriving is dropped. */
constexpr size_t kMaxQueue = 2;

struct Item {
	VideoFrame frame;
	int64_t timestamp_us;
	std::shared_ptr<void> keepalive;
};

} /* namespace */

struct SoftH264Encoder::Impl {
	ISVCEncoder *encoder = nullptr;
	H264Params params;
	OutputCallback output;
	std::thread thread;
	std::mutex mutex;
	std::condition_variable cond;
	std::deque<Item> queue;
	bool stopping = false;
	std::vector<uint8_t> packet;
	std::function<void()> on_failure;
	std::atomic<bool> failed{ false }; /* the encoder returned an error */
	std::atomic<uint64_t> lost{ 0 };   /* queued frames that are not in the video */

	void run();
	bool encode(const Item &item);
	void release()
	{
		if (encoder) {
			encoder->Uninitialize();
			WelsDestroySVCEncoder(encoder);
			encoder = nullptr;
		}
	}
};

void SoftH264Encoder::Impl::run()
{
	while (true) {
		Item item;
		{
			std::unique_lock<std::mutex> lock(mutex);
			cond.wait(lock, [&] { return stopping || !queue.empty(); });
			if (queue.empty())
				return; /* stopping, and everything queued is encoded */
			item = std::move(queue.front());
		}
		if (failed) {
			lost++; /* queued before the failure */
		} else if (!encode(item)) {
			/* the state of the encoder is unknown now: it encodes nothing more */
			failed = true;
			lost++;
			if (on_failure)
				on_failure();
		}
		{
			/* the frame counted as queued until it was encoded */
			std::lock_guard<std::mutex> lock(mutex);
			queue.pop_front();
		}
	}
}

/* False when the encoder failed; a frame it leaves out counts as lost. */
bool SoftH264Encoder::Impl::encode(const Item &item)
{
	SSourcePicture picture = {};
	picture.iColorFormat = videoFormatI420;
	picture.iPicWidth = static_cast<int>(params.width);
	picture.iPicHeight = static_cast<int>(params.height);
	picture.iStride[0] = static_cast<int>(item.frame.stride);
	picture.iStride[1] = static_cast<int>(item.frame.chroma_stride);
	picture.iStride[2] = static_cast<int>(item.frame.chroma_stride);
	picture.pData[0] = const_cast<unsigned char *>(item.frame.y);
	picture.pData[1] = const_cast<unsigned char *>(item.frame.u);
	picture.pData[2] = const_cast<unsigned char *>(item.frame.v);
	picture.uiTimeStamp = item.timestamp_us / 1000;

	SFrameBSInfo info = {};
	if (encoder->EncodeFrame(&picture, &info) != cmResultSuccess || info.eFrameType == videoFrameTypeInvalid)
		return false;
	if (info.eFrameType == videoFrameTypeSkip) {
		lost++;
		return true;
	}

	/* the NAL units of all layers follow each other, with start codes */
	packet.clear();
	for (int i = 0; i < info.iLayerNum; i++) {
		const SLayerBSInfo &layer = info.sLayerInfo[i];
		if (!layer.iNalCount)
			continue;
		if (!layer.pBsBuf || !layer.pNalLengthInByte)
			return false;
		size_t size = 0;
		for (int n = 0; n < layer.iNalCount; n++) {
			if (layer.pNalLengthInByte[n] <= 0)
				return false;
			size += layer.pNalLengthInByte[n];
		}
		packet.insert(packet.end(), layer.pBsBuf, layer.pBsBuf + size);
	}
	if (packet.empty())
		return false;
	bool keyframe = info.eFrameType == videoFrameTypeIDR || info.eFrameType == videoFrameTypeI;
	output(packet.data(), packet.size(), item.timestamp_us, keyframe);
	return true;
}

bool soft_h264_supported()
{
	return true;
}

SoftH264Encoder::SoftH264Encoder() : impl_(std::make_unique<Impl>()) {}

SoftH264Encoder::~SoftH264Encoder()
{
	stop();
}

void SoftH264Encoder::onFailure(std::function<void()> fn)
{
	impl_->on_failure = std::move(fn);
}

uint64_t SoftH264Encoder::lostFrames() const
{
	return impl_->lost;
}

bool SoftH264Encoder::start(const H264Params &p, OutputCallback output, std::string &error)
{
	Impl &d = *impl_;
	if (d.encoder) {
		error = "the software H.264 encoder is already running";
		return false;
	}
	if (p.width % 2 || p.height % 2) {
		error = "the software H.264 encoder needs an even width and height";
		return false;
	}
	if (WelsCreateSVCEncoder(&d.encoder) != 0 || !d.encoder) {
		d.encoder = nullptr;
		error = "cannot create the software H.264 encoder (OpenH264)";
		return false;
	}
	/* OpenH264 writes its log to stderr: errors only */
	int trace = WELS_LOG_ERROR;
	d.encoder->SetOption(ENCODER_OPTION_TRACE_LEVEL, &trace);

	int threads = static_cast<int>(std::clamp(std::thread::hardware_concurrency(), 1u, 4u));
	double fps = p.fps > 0 ? p.fps : 30.0;
	int bitrate = p.bitrate > 0 ? p.bitrate : 4000000;

	SEncParamExt param;
	d.encoder->GetDefaultParams(&param);
	param.iUsageType = CAMERA_VIDEO_REAL_TIME;
	param.iPicWidth = static_cast<int>(p.width);
	param.iPicHeight = static_cast<int>(p.height);
	param.fMaxFrameRate = static_cast<float>(fps);
	param.iRCMode = RC_BITRATE_MODE;
	param.iTargetBitrate = bitrate;
	param.iMaxBitrate = UNSPECIFIED_BIT_RATE;
	param.iTemporalLayerNum = 1;
	param.iSpatialLayerNum = 1;
	param.uiIntraPeriod = p.intra_period > 0 ? static_cast<unsigned int>(p.intra_period)
						 : static_cast<unsigned int>(fps + 0.5);
	/* the parameter sets keep their ids, so one copy describes the whole file */
	param.eSpsPpsIdStrategy = CONSTANT_ID;
	param.bPrefixNalAddingCtrl = false;
	param.iComplexityMode = LOW_COMPLEXITY;
	param.iMultipleThreadIdc = static_cast<unsigned short>(threads);
	param.iEntropyCodingModeFlag = 0; /* CAVLC: baseline profile */
	param.bEnableDenoise = false;
	param.bEnableBackgroundDetection = true;
	param.bEnableAdaptiveQuant = true;
	param.bEnableSceneChangeDetect = false;
	param.bEnableLongTermReference = false;
	/* every frame the camera delivers is encoded; dropping is done by the queue */
	param.bEnableFrameSkip = false;

	SSpatialLayerConfig &layer = param.sSpatialLayers[0];
	layer.iVideoWidth = param.iPicWidth;
	layer.iVideoHeight = param.iPicHeight;
	layer.fFrameRate = param.fMaxFrameRate;
	layer.iSpatialBitrate = bitrate;
	layer.iMaxSpatialBitrate = UNSPECIFIED_BIT_RATE;
	layer.uiProfileIdc = PRO_BASELINE;
	layer.uiLevelIdc = LEVEL_UNKNOWN; /* chosen from size and frame rate */
	/* one slice per thread is what lets the encoder use several cores */
	layer.sSliceArgument.uiSliceMode = threads > 1 ? SM_FIXEDSLCNUM_SLICE : SM_SINGLE_SLICE;
	layer.sSliceArgument.uiSliceNum = static_cast<unsigned int>(threads);
	/* colours, as numbered by the H.264 standard (table E-3 to E-5) */
	layer.bVideoSignalTypePresent = true;
	layer.uiVideoFormat = 5; /* unspecified */
	layer.bFullRange = p.full_range;
	layer.bColorDescriptionPresent = true;
	if (p.full_range) {
		/* sYCC: sRGB primaries and transfer, BT.601 matrix */
		layer.uiColorPrimaries = 1;
		layer.uiTransferCharacteristics = 13;
		layer.uiColorMatrix = 6;
	} else if (p.rec709) {
		layer.uiColorPrimaries = 1;
		layer.uiTransferCharacteristics = 1;
		layer.uiColorMatrix = 1;
	} else {
		layer.uiColorPrimaries = 6;
		layer.uiTransferCharacteristics = 6;
		layer.uiColorMatrix = 6;
	}

	if (d.encoder->InitializeExt(&param) != cmResultSuccess) {
		error = "the software H.264 encoder (OpenH264) does not accept " + std::to_string(p.width) + "x" +
			std::to_string(p.height) + " at " + std::to_string(static_cast<int>(fps + 0.5)) + " fps";
		d.release();
		return false;
	}
	int format = videoFormatI420;
	d.encoder->SetOption(ENCODER_OPTION_DATAFORMAT, &format);

	d.params = p;
	d.output = std::move(output);
	d.stopping = false;
	d.failed = false;
	d.lost = 0;
	d.queue.clear();
	d.thread = std::thread([&d] { d.run(); });
	return true;
}

bool SoftH264Encoder::encodeFrame(const VideoFrame &frame, int64_t timestamp_us, std::shared_ptr<void> keepalive)
{
	Impl &d = *impl_;
	if (!d.encoder || !frame.y || !frame.u || !frame.v)
		return false;
	{
		std::lock_guard<std::mutex> lock(d.mutex);
		if (d.stopping || d.failed || d.queue.size() >= kMaxQueue)
			return false; /* the encoder is behind, or has failed: drop this frame */
		d.queue.push_back({ frame, timestamp_us, std::move(keepalive) });
	}
	d.cond.notify_one();
	return true;
}

void SoftH264Encoder::stop()
{
	Impl &d = *impl_;
	{
		std::lock_guard<std::mutex> lock(d.mutex);
		d.stopping = true;
	}
	d.cond.notify_one();
	if (d.thread.joinable())
		d.thread.join();
	d.queue.clear();
	d.release();
}

} /* namespace picam */

#else /* !PICAM_HAVE_OPENH264 */

namespace picam {

struct SoftH264Encoder::Impl {
};

bool soft_h264_supported()
{
	return false;
}

SoftH264Encoder::SoftH264Encoder() : impl_(std::make_unique<Impl>()) {}
SoftH264Encoder::~SoftH264Encoder() = default;

void SoftH264Encoder::onFailure(std::function<void()>) {}

uint64_t SoftH264Encoder::lostFrames() const
{
	return 0;
}

bool SoftH264Encoder::start(const H264Params &, OutputCallback, std::string &error)
{
	error = "libpicam was built without the software H.264 encoder (needs libopenh264-dev)";
	return false;
}

bool SoftH264Encoder::encodeFrame(const VideoFrame &, int64_t, std::shared_ptr<void>)
{
	return false;
}

void SoftH264Encoder::stop() {}

} /* namespace picam */

#endif
