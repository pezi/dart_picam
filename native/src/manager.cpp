/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * manager.cpp - process wide state and camera information.
 */
#include "manager.hpp"

#include <cctype>
#include <cstdlib>
#include <cstring>
#include <span>

#include "h264_encoder.hpp"
#include "audio.hpp"
#include "json.hpp"

using namespace libcamera;

namespace picam {

namespace {

template<typename T, typename F>
void write_elements(JsonWriter &w, const ControlValue &value, F emit)
{
	if (value.isArray()) {
		w.beginArray();
		for (const T &element : value.get<std::span<const T>>())
			emit(element);
		w.endArray();
	} else {
		emit(value.get<T>());
	}
}

void write_value(JsonWriter &w, const ControlValue &value)
{
	switch (value.type()) {
	case ControlTypeBool:
		write_elements<bool>(w, value, [&](bool v) { w.value(v); });
		break;
	case ControlTypeByte:
		write_elements<uint8_t>(w, value, [&](uint8_t v) { w.value(static_cast<int64_t>(v)); });
		break;
	case ControlTypeUnsigned16:
		write_elements<uint16_t>(w, value, [&](uint16_t v) { w.value(static_cast<int64_t>(v)); });
		break;
	case ControlTypeUnsigned32:
		write_elements<uint32_t>(w, value, [&](uint32_t v) { w.value(static_cast<int64_t>(v)); });
		break;
	case ControlTypeInteger32:
		write_elements<int32_t>(w, value, [&](int32_t v) { w.value(static_cast<int64_t>(v)); });
		break;
	case ControlTypeInteger64:
		write_elements<int64_t>(w, value, [&](int64_t v) { w.value(v); });
		break;
	case ControlTypeFloat:
		write_elements<float>(w, value, [&](float v) { w.value(static_cast<double>(v)); });
		break;
	case ControlTypeString:
		/* strings are string views since libcamera 0.6 */
		w.value(std::string(value.get<std::string_view>()));
		break;
	case ControlTypeRectangle:
		write_elements<Rectangle>(w, value, [&](const Rectangle &r) {
			w.beginObject();
			w.key("x");
			w.value(r.x);
			w.key("y");
			w.value(r.y);
			w.key("width");
			w.value(r.width);
			w.key("height");
			w.value(r.height);
			w.endObject();
		});
		break;
	case ControlTypeSize:
		write_elements<Size>(w, value, [&](const Size &s) {
			w.beginObject();
			w.key("width");
			w.value(s.width);
			w.key("height");
			w.value(s.height);
			w.endObject();
		});
		break;
	case ControlTypePoint:
		write_elements<Point>(w, value, [&](const Point &p) {
			w.beginObject();
			w.key("x");
			w.value(p.x);
			w.key("y");
			w.value(p.y);
			w.endObject();
		});
		break;
	default:
		w.null();
		break;
	}
}

/* "SGBRG10_CSI2P" -> 10 */
uint32_t bit_depth_of(const std::string &format)
{
	size_t i = 0;
	while (i < format.size() && !isdigit(static_cast<unsigned char>(format[i])))
		i++;
	uint32_t depth = 0;
	while (i < format.size() && isdigit(static_cast<unsigned char>(format[i])))
		depth = depth * 10 + (format[i++] - '0');
	return depth;
}

const char *log_level_name(int level)
{
	switch (level) {
	case 0:
		return "ERROR";
	case 2:
		return "INFO";
	case 3:
		return "DEBUG";
	default:
		return "WARN";
	}
}

/*
 * libcamera has no call to set the level of all categories: logSetLevel()
 * takes one exact category name and only reaches categories that already
 * logged something. These are the ones that matter on a Raspberry Pi.
 */
const char *const kLogCategories[] = {
	"Camera", "CameraSensor", "CameraSensorHelper", "CameraSensorProperties", "Request", "Stream",
	"Buffer", "Allocator", "Controls", "Configuration", "DelayedControls", "DeviceEnumerator",
	"MediaDevice", "Pipeline", "V4L2", "Formats", "IPAManager", "IPAModule", "IPAProxy",
	"IPCPipe", "IPCUnixSocket", "Serialization", "Thread", "Event", "Timer", "Object",
	"SharedFD", "File", "SysFs", "YamlParser", "DmaBufAllocator", "Converter",
	"RPI", "RPISTREAM", "IPARPI", "RPiDelayedControls", "RPiController", "RPiAf", "RPiAgc",
	"RPiAlsc", "RPiAwb", "RPiBlackLevel", "RPiCac", "RPiCcm", "RPiContrast", "RPiDecompand",
	"RPiDenoise", "RPiDpc", "RPiGeq", "RPiHdr", "RPiLux", "RPiNoise", "RPiSaturation",
	"RPiSdn", "RPiSharpen", "RPiSync", "RPiTonemap", "IMX500",
};

/*
 * A logger that has not logged yet reads LIBCAMERA_LOG_LEVELS when it is
 * created, which covers every category; later changes go through the list.
 */
void apply_log_level(int level)
{
	const char *name = log_level_name(level);
	setenv("LIBCAMERA_LOG_LEVELS", (std::string("*:") + name).c_str(), 1);
	for (const char *category : kLogCategories)
		logSetLevel(category, name);
}

} /* namespace */

Manager &Manager::instance()
{
	/* never destroyed: must outlive the atexit() handler */
	static Manager *manager = new Manager();
	return *manager;
}

void Manager::setLogLevel(int level)
{
	std::lock_guard<std::mutex> lock(lifecycle_mutex_);
	log_level_ = level;
	apply_log_level(level);
}

int Manager::ensureStarted(std::string &error)
{
	if (manager_)
		return PICAM_OK;
	/* libcamera is chatty at INFO level; honour an explicit user choice */
	if (!getenv("LIBCAMERA_LOG_LEVELS"))
		apply_log_level(log_level_);
	auto manager = std::make_unique<CameraManager>();
	int ret = manager->start();
	if (ret < 0) {
		error = std::string("cannot start the libcamera camera manager: ") + strerror(-ret);
		return PICAM_ERR_LIBCAMERA;
	}
	manager_ = std::move(manager);
	if (!atexit_registered_) {
		atexit_registered_ = true;
		atexit([] { Manager::instance().shutdown(); });
	}
	return PICAM_OK;
}

std::vector<std::shared_ptr<Camera>> Manager::cameras()
{
	return manager_->cameras();
}

int Manager::cameraCount(std::string &error)
{
	std::lock_guard<std::mutex> lock(lifecycle_mutex_);
	int ret = ensureStarted(error);
	if (ret != PICAM_OK)
		return ret;
	return static_cast<int>(cameras().size());
}

/*
 * Lists the sensor modes with their maximum frame rate. There is no static
 * table for this: like rpicam-apps, every raw format is configured once and
 * the resulting frame duration limits are read back. The camera must be
 * acquired and stopped.
 */
const std::vector<SensorMode> &Manager::probeModes(Camera *camera)
{
	auto cached = modes_.find(camera->id());
	if (cached != modes_.end())
		return cached->second;

	/* crops are reported relative to the active pixel area, as rpicam-apps does */
	Point origin;
	if (auto areas = camera->properties().get(properties::PixelArrayActiveAreas)) {
		if (!areas->empty())
			origin = (*areas)[0].topLeft();
	}

	std::vector<SensorMode> modes;
	std::unique_ptr<CameraConfiguration> config = camera->generateConfiguration({ StreamRole::Raw });
	if (config && !config->empty()) {
		const StreamFormats formats = config->at(0).formats();
		for (const PixelFormat &format : formats.pixelformats()) {
			for (const Size &size : formats.sizes(format)) {
				SensorMode mode;
				mode.width = size.width;
				mode.height = size.height;
				mode.format = format.toString();
				mode.bit_depth = bit_depth_of(mode.format);

				config->at(0).size = size;
				config->at(0).pixelFormat = format;
				SensorConfiguration sensor;
				sensor.outputSize = size;
				sensor.bitDepth = mode.bit_depth;
				config->sensorConfig = sensor;
				if (config->validate() != CameraConfiguration::Invalid &&
				    camera->configure(config.get()) == 0) {
					const ControlInfoMap &info = camera->controls();
					auto limits = info.find(&controls::FrameDurationLimits);
					if (limits != info.end()) {
						int64_t shortest = limits->second.min().get<int64_t>();
						if (shortest > 0)
							mode.max_fps = 1e6 / shortest;
					}
					auto crop = info.find(&controls::ScalerCrop);
					if (crop != info.end()) {
						Rectangle r = crop->second.max().get<Rectangle>();
						mode.has_crop = true;
						mode.crop_x = r.x - origin.x;
						mode.crop_y = r.y - origin.y;
						mode.crop_width = r.width;
						mode.crop_height = r.height;
					}
				}
				modes.push_back(mode);
			}
		}
	}
	return modes_[camera->id()] = std::move(modes);
}

int Manager::cameraInfoJson(int index, bool with_modes, std::string &json, std::string &error)
{
	std::lock_guard<std::mutex> lock(lifecycle_mutex_);
	int ret = ensureStarted(error);
	if (ret != PICAM_OK)
		return ret;
	auto list = cameras();
	if (index < 0 || static_cast<size_t>(index) >= list.size()) {
		error = "no camera with index " + std::to_string(index);
		return PICAM_ERR_NO_CAMERA;
	}
	std::shared_ptr<Camera> camera = list[index];

	const std::vector<SensorMode> *modes = nullptr;
	auto cached = modes_.find(camera->id());
	if (cached != modes_.end()) {
		modes = &cached->second;
	} else if (with_modes && camera->acquire() == 0) {
		/* fails when another process uses the camera: then no modes */
		modes = &probeModes(camera.get());
		camera->release();
	}

	const ControlList &properties = camera->properties();
	JsonWriter w;
	w.beginObject();
	w.key("index");
	w.value(index);
	w.key("id");
	w.value(camera->id());
	w.key("model");
	if (auto model = properties.get(properties::Model))
		w.value(std::string(*model));
	else
		w.null();
	w.key("h264Encoder");
	w.value(!H264Encoder::findDevice().empty());
	/* whether this build of the library can encode H.264 without it */
	w.key("softwareH264Encoder");
	w.value(soft_h264_supported());

	w.key("properties");
	w.beginObject();
	const ControlIdMap *ids = properties.idMap();
	for (const auto &[id, value] : properties) {
		std::string name = "property_" + std::to_string(id);
		if (ids) {
			auto it = ids->find(id);
			if (it != ids->end())
				name = it->second->name();
		}
		w.key(name);
		write_value(w, value);
	}
	w.endObject();

	w.key("controls");
	w.beginObject();
	for (const auto &[id, info] : camera->controls()) {
		w.key(id->name());
		w.beginObject();
		w.key("min");
		write_value(w, info.min());
		w.key("max");
		write_value(w, info.max());
		w.key("default");
		write_value(w, info.def());
		w.endObject();
	}
	w.endObject();

	w.key("modes");
	if (modes) {
		w.beginArray();
		for (const SensorMode &m : *modes) {
			w.beginObject();
			w.key("width");
			w.value(m.width);
			w.key("height");
			w.value(m.height);
			w.key("bitDepth");
			w.value(m.bit_depth);
			w.key("format");
			w.value(m.format);
			w.key("maxFps");
			if (m.max_fps > 0)
				w.value(m.max_fps);
			else
				w.null();
			w.key("crop");
			if (m.has_crop) {
				w.beginObject();
				w.key("x");
				w.value(m.crop_x);
				w.key("y");
				w.value(m.crop_y);
				w.key("width");
				w.value(m.crop_width);
				w.key("height");
				w.value(m.crop_height);
				w.endObject();
			} else {
				w.null();
			}
			w.endObject();
		}
		w.endArray();
	} else {
		w.null();
	}
	/* the microphone built into a USB webcam, as an ALSA device name */
	w.key("microphone");
	std::string microphone = find_camera_microphone(camera->id());
	if (microphone.empty())
		w.null();
	else
		w.value(microphone);
	w.endObject();
	json = w.str();
	return PICAM_OK;
}

int Manager::open(int index, picam_t **out, std::string &error)
{
	std::lock_guard<std::mutex> lock(lifecycle_mutex_);
	int ret = ensureStarted(error);
	if (ret != PICAM_OK)
		return ret;
	auto list = cameras();
	if (index < 0 || static_cast<size_t>(index) >= list.size()) {
		error = list.empty() ? "no camera found" : "no camera with index " + std::to_string(index);
		return PICAM_ERR_NO_CAMERA;
	}
	{
		std::lock_guard<std::mutex> map(map_mutex_);
		for (const auto &[handle, session] : sessions_)
			if (session->index() == index) {
				error = "the camera is already open in this process";
				return PICAM_ERR_BUSY;
			}
	}
	std::shared_ptr<Camera> camera = list[index];
	ret = camera->acquire();
	if (ret < 0) {
		error = std::string("cannot acquire the camera (in use by another process?): ") + strerror(-ret);
		return PICAM_ERR_BUSY;
	}
	std::vector<SensorMode> modes = probeModes(camera.get());
	auto session = std::make_shared<Session>(camera, index, std::move(modes));
	/*
	 * Not the address of the session: a later session could get the same one,
	 * and a handle kept from before would then act on the wrong camera.
	 */
	picam_t *handle = reinterpret_cast<picam_t *>(++last_handle_);
	{
		std::lock_guard<std::mutex> map(map_mutex_);
		sessions_[handle] = session;
	}
	*out = handle;
	return PICAM_OK;
}

int Manager::close(picam_t *handle, std::string &error)
{
	std::lock_guard<std::mutex> lock(lifecycle_mutex_);
	std::shared_ptr<Session> session;
	{
		std::lock_guard<std::mutex> map(map_mutex_);
		auto it = sessions_.find(handle);
		if (it == sessions_.end()) {
			error = "invalid or closed camera handle";
			return PICAM_ERR_INVALID_ARG;
		}
		session = it->second;
		sessions_.erase(it);
	}
	int ret = session->close();
	if (ret != PICAM_OK)
		error = session->lastError();
	return ret;
}

std::shared_ptr<Session> Manager::find(picam_t *handle)
{
	std::lock_guard<std::mutex> map(map_mutex_);
	auto it = sessions_.find(handle);
	return it == sessions_.end() ? nullptr : it->second;
}

void Manager::shutdown()
{
	std::lock_guard<std::mutex> lock(lifecycle_mutex_);
	std::map<picam_t *, std::shared_ptr<Session>> sessions;
	{
		std::lock_guard<std::mutex> map(map_mutex_);
		sessions.swap(sessions_);
	}
	for (auto &[handle, session] : sessions)
		session->close();
	sessions.clear();
	if (manager_) {
		manager_->stop();
		manager_.reset();
	}
}

} /* namespace picam */
