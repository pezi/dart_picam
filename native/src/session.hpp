/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * session.hpp - one open camera.
 */
#pragma once

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <map>
#include <memory>
#include <mutex>
#include <set>
#include <string>
#include <thread>
#include <vector>

#include <libcamera/libcamera.h>

#include "h264_encoder.hpp"
#include "soft_h264_encoder.hpp"
#include "picam.h"
#include "soft_frame.hpp"
#include "audio.hpp"
#include "video_sink.hpp"
#include "texture.hpp"
#include "preview.hpp"

namespace picam {

class Session;

/* One readout mode of the sensor. */
struct SensorMode {
	uint32_t width = 0;
	uint32_t height = 0;
	uint32_t bit_depth = 0;
	std::string format;
	double max_fps = 0; /* 0 = unknown */
	bool has_crop = false;
	int crop_x = 0;
	int crop_y = 0;
	uint32_t crop_width = 0;
	uint32_t crop_height = 0;
};

/*
 * A completed request. The frame buffers stay valid while an instance is
 * alive; destroying the last reference hands the request back to the camera.
 */
class CompletedRequest
{
public:
	CompletedRequest(Session *session, libcamera::Request *request, uint64_t generation)
		: session_(session), request_(request), generation_(generation)
	{
	}
	~CompletedRequest();
	libcamera::Request *request() const { return request_; }

private:
	Session *session_;
	libcamera::Request *request_;
	uint64_t generation_;
};

/* Planes of one mapped frame buffer. */
struct MappedBuffer {
	std::vector<std::pair<void *, size_t>> maps;
	std::vector<uint8_t *> planes;
	int fd = -1;      /* dmabuf of plane 0 */
	size_t total = 0; /* bytes of all planes */
};

struct StreamInfo {
	libcamera::Stream *stream = nullptr;
	uint32_t width = 0;
	uint32_t height = 0;
	uint32_t stride = 0;
};

/*
 * Small pool of RGBA frames. The producer always finds a slot to write to
 * and replaces the newest unconsumed frame when the consumer is slow.
 */
class FramePool
{
public:
	~FramePool();
	/* Changes the frame size. Frames held by the consumer stay valid. */
	void reset(uint32_t width, uint32_t height);
	void setAdaptive(bool enabled);
	/* Returns a buffer to convert into, or nullptr when all are in use. */
	uint8_t *beginWrite(bool &half);
	/* Publishes the buffer from beginWrite(). */
	bool endWrite(uint64_t sequence, int64_t timestamp_ns);
	bool acquire(picam_frame_t *out);
	bool waitAcquire(int timeout_ms, picam_frame_t *out);
	bool release(uint32_t slot);
	void wakeAll();
	uint32_t width() const { return width_; }
	uint32_t height() const { return height_; }

private:
	enum class State { Free, Writing, Ready, Held };
	struct Slot {
		uint32_t id = 0;
		State state = State::Free;
		uint8_t *data = nullptr;
		uint32_t width = 0;
		uint32_t height = 0;
		uint64_t sequence = 0;
		int64_t timestamp_ns = 0;
	};
	static constexpr int kSlots = 4;

	bool acquireLocked(picam_frame_t *out);

	std::mutex mutex_;
	std::condition_variable cond_;
	std::vector<std::unique_ptr<Slot>> slots_;
	std::vector<std::unique_ptr<Slot>> orphans_; /* held across a reset() */
	Slot *writing_ = nullptr;
	bool adaptive_ = false;
	PreviewPressure pressure_;
	uint32_t width_ = 0;
	uint32_t height_ = 0;
	uint32_t next_id_ = 1;
	uint32_t dropped_ = 0;
	uint64_t generation_ = 0;
};

class Session
{
public:
	Session(std::shared_ptr<libcamera::Camera> camera, int index, std::vector<SensorMode> modes);
	~Session();

	/*
	 * Stops everything and releases the camera. Returns the error of a
	 * recording that was in progress and could not be finished.
	 */
	int close();

	int configure(picam_config_t *cfg);
	int start();
	int stop();
	/* As the last finished operation left it. Never blocks. */
	int state() const;

	int setControl(int id, const double *values, int count);
	int getControl(int id, double *values, int capacity, int *count);
	int getMetadata(picam_metadata_t *out);

	int captureJpeg(const picam_still_opts_t *opts, uint8_t **data, uint32_t *size);

	int startRecording(const char *path, const picam_video_opts_t *opts);
	int setRecordingPaused(bool paused);
	int stopRecording(picam_recording_stats_t *out);

	int previewTexture(int command, int64_t *id);
	int setEventCallback(picam_event_cb cb, int64_t user_data);
	int frameAcquire(picam_frame_t *out);
	int frameWait(int timeout_ms, picam_frame_t *out);
	int frameRelease(const picam_frame_t *frame);

	std::string lastError();
	/* Records `message` as the last error and returns `code`. */
	int reportError(int code, const std::string &message) { return fail(code, message); }
	int index() const { return index_; }

private:
	friend class CompletedRequest;

	int fail(int code, const std::string &message);
	int translateControl(libcamera::ControlList &out, int id, const std::vector<double> &values);

	int configureLocked(picam_config_t *cfg);
	int finishConfigure(picam_config_t *cfg);
	int startLocked();
	int stopLocked();
	int stopRecordingLocked(picam_recording_stats_t *out);
	void releaseBuffers();
	bool mapBuffers(libcamera::Stream *stream);

	void onRequestCompleted(libcamera::Request *request);
	void onDisconnected();
	void processThread();
	void process(const std::shared_ptr<CompletedRequest> &cr, int64_t arrival_ns);
	void requeue(libcamera::Request *request, uint64_t generation);
	void updateMetadata(libcamera::Request *request);
	void convertPreview(libcamera::Request *request, const std::shared_ptr<I420Buffer> &soft);
	int configureSoftware(picam_config_t *c, libcamera::StreamRole role, libcamera::Size main_size,
			      libcamera::Size preview_size, bool want_preview, unsigned int buffers);
	std::shared_ptr<I420Buffer> decodeFrame(libcamera::FrameBuffer *buffer);
	void postEvent(int32_t event, int64_t arg);
	bool planesOf(libcamera::Request *request, const StreamInfo &info, const uint8_t **y,
		      const uint8_t **u, const uint8_t **v);
	std::shared_ptr<CompletedRequest> waitStill(int timeout_ms, std::shared_ptr<I420Buffer> *soft);

	std::shared_ptr<libcamera::Camera> camera_;
	int index_;
	std::vector<SensorMode> modes_;
	std::set<unsigned int> supported_controls_; /* libcamera control ids */
	std::atomic<bool> closed_{ false };
	std::atomic<bool> disconnected_{ false }; /* unplugged */

	std::mutex api_mutex_; /* serialises the public functions */
	/*
	 * Holds api_mutex_ for one operation and publishes the state it leaves
	 * behind, so that state() never waits for a photo or a mode switch.
	 */
	class ApiLock
	{
	public:
		explicit ApiLock(Session &session) : session_(session), lock_(session.api_mutex_) {}
		~ApiLock() { session_.publishState(); }

	private:
		Session &session_;
		std::lock_guard<std::mutex> lock_;
	};
	void publishState();
	std::atomic<int> published_state_{ 0 };

	std::mutex error_mutex_;
	std::string last_error_;

	/* configuration */
	std::unique_ptr<libcamera::CameraConfiguration> config_;
	picam_config_t current_{};
	bool configured_ = false;
	bool running_ = false;
	double fps_ = 0;
	int colour_space_ = PICAM_COLOUR_UNKNOWN;
	StreamInfo main_;
	StreamInfo preview_; /* stream preview frames are converted from */
	bool preview_enabled_ = false;
	std::unique_ptr<libcamera::FrameBufferAllocator> allocator_;
	std::vector<std::unique_ptr<libcamera::Request>> requests_;
	std::map<libcamera::FrameBuffer *, MappedBuffer> mapped_;

	/*
	 * Cameras without YUV420 output (USB webcams): one YUYV or Motion JPEG
	 * stream, converted to YUV420 in software. Flips and the smaller
	 * preview are done in software too.
	 */
	bool software_ = false;
	libcamera::PixelFormat source_format_;
	uint32_t source_stride_ = 0;
	bool source_full_range_ = true;
	bool soft_hflip_ = false;
	bool soft_vflip_ = false;
	I420Pool soft_pool_;
	std::vector<uint8_t> scaled_storage_;
	I420Buffer scaled_; /* the preview, when smaller than the main image */
	int64_t last_frame_ns_ = 0;
	std::atomic<double> measured_fps_{ 0 };

	/* request flow */
	std::mutex requeue_mutex_;
	bool accepting_ = false;
	uint64_t generation_ = 0;
	std::mutex queue_mutex_;
	std::condition_variable queue_cond_;
	std::deque<std::pair<libcamera::Request *, int64_t>> queue_; /* request, arrival time */
	bool quit_ = false;
	std::thread process_thread_;

	/* controls */
	std::mutex control_mutex_;
	std::map<int, std::vector<double>> control_values_; /* sticky, by PICAM_CTRL_* */
	libcamera::ControlList pending_;                    /* for the next request   */
	bool focus_hflip_ = false, focus_vflip_ = false;
	int crop_origin_x_ = 0; /* first active pixel of the sensor */
	int crop_origin_y_ = 0;
	libcamera::Rectangle default_crop_; /* of the configuration, native coordinates */
	std::atomic<bool> manual_exposure_{ false };
	std::atomic<bool> manual_gain_{ false };

	/* whether the colour gains in control_values_ are set by hand; needs control_mutex_ */
	bool manualWhiteBalance() const;
	/*
	 * Automatic again after manual colour gains: the camera then needs up to
	 * three seconds to find its way back, and a photo has to wait for that.
	 */
	std::atomic<bool> awb_returning_{ false };
	std::atomic<int> awb_frames_{ 0 }; /* since then, or since a start */
	int awb_stable_ = 0;               /* successive frames with hardly a change */

	/* metadata of the last frame */
	std::mutex metadata_mutex_;
	picam_metadata_t metadata_{};
	bool have_metadata_ = false;

	/* still capture hand-over */
	std::mutex still_mutex_;
	std::condition_variable still_cond_;
	bool still_wanted_ = false;
	int still_frames_seen_ = 0;
	std::chrono::steady_clock::time_point still_deadline_;
	std::chrono::steady_clock::time_point still_awb_deadline_;
	std::shared_ptr<CompletedRequest> still_result_;
	std::shared_ptr<I420Buffer> still_soft_;

	/* preview frames */
	bool submitTexture(libcamera::Request *request, const std::shared_ptr<I420Buffer> &soft);
	std::mutex texture_mutex_;
	std::atomic<bool> texture_supported_{ false };
	std::shared_ptr<PreviewTexture> texture_;
	int64_t texture_frames_ = 0;
	bool texture_failed_ = false, texture_paused_ = false, texture_rgba_ = false;
	FramePool pool_;
	PreviewWorker preview_worker_;
	std::mutex callback_mutex_;
	picam_event_cb callback_ = nullptr;
	int64_t callback_user_data_ = 0;
	std::atomic<bool> frame_event_pending_{ false };

	/* recording */
	std::mutex record_mutex_; /* guards encoder_ against the process thread */
	std::unique_ptr<VideoEncoder> encoder_;
	int record_encoder_ = 0; /* PICAM_ENCODER_* of the last recording */
	std::unique_ptr<VideoSink> sink_;
	std::unique_ptr<AudioRecorder> audio_; /* guarded by record_mutex_ */
	bool recording_ = false;
	std::atomic<uint64_t> record_dropped_{ 0 };
	std::atomic<uint64_t> record_frames_{ 0 };
	std::atomic<int64_t> record_first_us_{ -1 };
	std::atomic<int64_t> record_last_us_{ -1 };
	RecordingClock record_clock_;
	int64_t record_fresh_deadline_ns_ = 0; /* until then old frames are not recorded */
	int64_t last_frame_arrival_ns_ = 0;    /* process thread only */
	int flowing_frames_ = 0;               /* process thread only */
	std::atomic<bool> record_failed_{ false };
	std::atomic<bool> record_encoder_failed_{ false }; /* the encoder gave up */
};

} /* namespace picam */
