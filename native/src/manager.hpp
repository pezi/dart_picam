/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * manager.hpp - process wide state: the libcamera CameraManager, the open
 * sessions and the cached sensor modes.
 */
#pragma once

#include <cstdint>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include <libcamera/libcamera.h>

#include "picam.h"
#include "session.hpp"

namespace picam {

class Manager
{
public:
	static Manager &instance();

	int cameraCount(std::string &error);
	int cameraInfoJson(int index, bool with_modes, std::string &json, std::string &error);
	int open(int index, picam_t **out, std::string &error);
	/* The camera is closed in any case; an error is that of its last recording. */
	int close(picam_t *handle, std::string &error);
	/* nullptr for unknown, closed or stale handles */
	std::shared_ptr<Session> find(picam_t *handle);
	void shutdown();
	void setLogLevel(int level);

private:
	Manager() = default;

	int ensureStarted(std::string &error);
	std::vector<std::shared_ptr<libcamera::Camera>> cameras();
	const std::vector<SensorMode> &probeModes(libcamera::Camera *camera);

	std::mutex lifecycle_mutex_; /* open, close, info, shutdown */
	std::mutex map_mutex_;       /* sessions_ */
	std::unique_ptr<libcamera::CameraManager> manager_;
	std::map<picam_t *, std::shared_ptr<Session>> sessions_;
	uintptr_t last_handle_ = 0; /* handles are numbers, never used twice */
	std::map<std::string, std::vector<SensorMode>> modes_; /* by camera id */
	int log_level_ = 1;
	bool atexit_registered_ = false;
};

} /* namespace picam */
