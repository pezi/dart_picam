/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * picam_api.cpp - the exported C functions.
 */
#include "picam.h"

#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <exception>
#include <string>

#include "manager.hpp"
#include "session.hpp"

using picam::Manager;
using picam::Session;

namespace {

thread_local std::string g_last_error;
thread_local std::string g_error_buffer;

int global_fail(int code, const std::string &message)
{
	g_last_error = message;
	return code;
}

/* Runs `body` on the session behind `h`, translating exceptions to codes. */
template<typename F>
int with_session(picam_t *h, F body)
{
	std::shared_ptr<Session> session = Manager::instance().find(h);
	if (!session)
		return global_fail(PICAM_ERR_INVALID_ARG, "invalid or closed camera handle");
	try {
		return body(*session);
	} catch (const std::exception &e) {
		return global_fail(PICAM_ERR_LIBCAMERA, e.what());
	} catch (...) {
		return global_fail(PICAM_ERR_LIBCAMERA, "unknown error");
	}
}

template<typename F>
int guarded(F body)
{
	try {
		return body();
	} catch (const std::exception &e) {
		return global_fail(PICAM_ERR_LIBCAMERA, e.what());
	} catch (...) {
		return global_fail(PICAM_ERR_LIBCAMERA, "unknown error");
	}
}

} /* namespace */

extern "C" {

int32_t picam_abi_version(void)
{
	return PICAM_ABI_VERSION;
}

const char *picam_version(void)
{
	return "0.5.0";
}

const char *picam_libcamera_version(void)
{
	static const std::string version = libcamera::CameraManager::version();
	return version.c_str();
}

void picam_set_log_level(int32_t level)
{
	guarded([&] {
		Manager::instance().setLogLevel(level);
		return PICAM_OK;
	});
}

const char *picam_global_last_error(void)
{
	return g_last_error.c_str();
}

int32_t picam_camera_count(void)
{
	return guarded([&] {
		std::string error;
		int ret = Manager::instance().cameraCount(error);
		return ret < 0 ? global_fail(ret, error) : ret;
	});
}

int32_t picam_camera_info_json(int32_t index, int32_t with_modes, char **out_json)
{
	if (!out_json)
		return global_fail(PICAM_ERR_INVALID_ARG, "out_json is NULL");
	return guarded([&] {
		std::string json, error;
		int ret = Manager::instance().cameraInfoJson(index, with_modes != 0, json, error);
		if (ret != PICAM_OK)
			return global_fail(ret, error);
		char *copy = static_cast<char *>(malloc(json.size() + 1));
		if (!copy)
			return global_fail(PICAM_ERR_NOMEM, "out of memory");
		memcpy(copy, json.c_str(), json.size() + 1);
		*out_json = copy;
		return static_cast<int>(PICAM_OK);
	});
}

int32_t picam_audio_devices_json(char **out_json)
{
	if (!out_json)
		return global_fail(PICAM_ERR_INVALID_ARG, "out_json is NULL");
	return guarded([&] {
		if (!picam::audio_supported())
			return global_fail(PICAM_ERR_UNSUPPORTED,
					   "libpicam was built without sound (needs libasound2-dev and "
					   "libopus-dev)");
		std::string json = picam::audio_devices_json();
		char *copy = static_cast<char *>(malloc(json.size() + 1));
		if (!copy)
			return global_fail(PICAM_ERR_NOMEM, "out of memory");
		memcpy(copy, json.c_str(), json.size() + 1);
		*out_json = copy;
		return static_cast<int>(PICAM_OK);
	});
}

void picam_free(void *p)
{
	free(p);
}

void picam_shutdown(void)
{
	guarded([&] {
		Manager::instance().shutdown();
		return PICAM_OK;
	});
}

int32_t picam_open(int32_t index, picam_t **out)
{
	if (!out)
		return global_fail(PICAM_ERR_INVALID_ARG, "out is NULL");
	return guarded([&] {
		std::string error;
		int ret = Manager::instance().open(index, out, error);
		return ret != PICAM_OK ? global_fail(ret, error) : ret;
	});
}

int32_t picam_close(picam_t *h)
{
	return guarded([&] {
		std::string error;
		int ret = Manager::instance().close(h, error);
		return ret != PICAM_OK ? global_fail(ret, error) : ret;
	});
}

const char *picam_last_error(picam_t *h)
{
	std::shared_ptr<Session> session = Manager::instance().find(h);
	if (!session)
		return g_last_error.c_str();
	g_error_buffer = session->lastError();
	return g_error_buffer.c_str();
}

void picam_config_default(picam_config_t *cfg, int32_t use_case)
{
	if (!cfg)
		return;
	memset(cfg, 0, sizeof(*cfg));
	cfg->struct_size = sizeof(*cfg);
	cfg->use_case = use_case;
	switch (use_case) {
	case PICAM_USE_VIDEO:
		cfg->main_width = 1280;
		cfg->main_height = 720;
		cfg->fps = 30;
		break;
	case PICAM_USE_PREVIEW:
		cfg->main_width = 640;
		cfg->main_height = 480;
		cfg->fps = 30;
		break;
	default:
		break; /* still: full sensor resolution */
	}
}

int32_t picam_configure(picam_t *h, picam_config_t *cfg)
{
	if (!cfg || cfg->struct_size != sizeof(picam_config_t))
		return global_fail(PICAM_ERR_INVALID_ARG, "invalid picam_config_t");
	return with_session(h, [&](Session &s) { return s.configure(cfg); });
}

int32_t picam_start(picam_t *h)
{
	return with_session(h, [&](Session &s) { return s.start(); });
}

int32_t picam_stop(picam_t *h)
{
	return with_session(h, [&](Session &s) { return s.stop(); });
}

int32_t picam_get_state(picam_t *h, int32_t *out)
{
	if (!out)
		return global_fail(PICAM_ERR_INVALID_ARG, "out is NULL");
	return with_session(h, [&](Session &s) {
		*out = s.state();
		return static_cast<int>(PICAM_OK);
	});
}

int32_t picam_set_control(picam_t *h, int32_t id, const double *values, int32_t count)
{
	return with_session(h, [&](Session &s) { return s.setControl(id, values, count); });
}

int32_t picam_get_control(picam_t *h, int32_t id, double *values, int32_t capacity, int32_t *count)
{
	return with_session(h, [&](Session &s) { return s.getControl(id, values, capacity, count); });
}

int32_t picam_get_metadata(picam_t *h, picam_metadata_t *out)
{
	return with_session(h, [&](Session &s) { return s.getMetadata(out); });
}

int32_t picam_capture_jpeg(picam_t *h, const picam_still_opts_t *opts, uint8_t **data, uint32_t *size)
{
	if (opts && opts->struct_size != sizeof(picam_still_opts_t))
		return global_fail(PICAM_ERR_INVALID_ARG, "invalid picam_still_opts_t");
	return with_session(h, [&](Session &s) { return s.captureJpeg(opts, data, size); });
}

int32_t picam_capture_jpeg_file(picam_t *h, const char *path, const picam_still_opts_t *opts)
{
	if (!path || !*path)
		return global_fail(PICAM_ERR_INVALID_ARG, "no output path");
	uint8_t *data = nullptr;
	uint32_t size = 0;
	int ret = picam_capture_jpeg(h, opts, &data, &size);
	if (ret != PICAM_OK)
		return ret;
	FILE *file = fopen(path, "wb");
	bool ok = file && fwrite(data, 1, size, file) == size;
	int saved = errno;
	if (file && fclose(file) != 0 && ok) {
		ok = false;
		saved = errno;
	}
	free(data);
	if (!ok) {
		std::string message = std::string("cannot write ") + path + ": " + strerror(saved);
		/* report through the handle, where callers look first */
		return with_session(h, [&](Session &s) { return s.reportError(PICAM_ERR_IO, message); });
	}
	return PICAM_OK;
}

int32_t picam_start_recording(picam_t *h, const char *path, const picam_video_opts_t *opts)
{
	if (opts && opts->struct_size != sizeof(picam_video_opts_t))
		return global_fail(PICAM_ERR_INVALID_ARG, "invalid picam_video_opts_t");
	return with_session(h, [&](Session &s) { return s.startRecording(path, opts); });
}

int32_t picam_pause_recording(picam_t *h)
{
	return with_session(h, [](Session &s) { return s.setRecordingPaused(true); });
}

int32_t picam_resume_recording(picam_t *h)
{
	return with_session(h, [](Session &s) { return s.setRecordingPaused(false); });
}

int32_t picam_stop_recording(picam_t *h, picam_recording_stats_t *out)
{
	return with_session(h, [&](Session &s) { return s.stopRecording(out); });
}

int32_t picam_preview_texture(picam_t *h, int32_t command, int64_t *id)
{
	return with_session(h, [&](Session &s) { return s.previewTexture(command, id); });
}

int32_t picam_set_event_callback(picam_t *h, picam_event_cb cb, int64_t user_data)
{
	return with_session(h, [&](Session &s) { return s.setEventCallback(cb, user_data); });
}

int32_t picam_frame_acquire(picam_t *h, picam_frame_t *out)
{
	return with_session(h, [&](Session &s) { return s.frameAcquire(out); });
}

int32_t picam_frame_wait(picam_t *h, int32_t timeout_ms, picam_frame_t *out)
{
	return with_session(h, [&](Session &s) { return s.frameWait(timeout_ms, out); });
}

int32_t picam_frame_release(picam_t *h, const picam_frame_t *frame)
{
	return with_session(h, [&](Session &s) { return s.frameRelease(frame); });
}

} /* extern "C" */
