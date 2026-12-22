/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * session.cpp - one open camera: configuration, request flow, stills,
 * preview frames and recording.
 */
#include "session.hpp"

#include <algorithm>
#include <array>
#include <cctype>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <span>

#include <sys/mman.h>

#include "focus_window.hpp"
#include "jpeg_encoder.hpp"

using namespace libcamera;

namespace picam {

namespace {

int colour_space_code(const std::optional<ColorSpace> &cs)
{
	if (!cs)
		return PICAM_COLOUR_UNKNOWN;
	if (cs->ycbcrEncoding == ColorSpace::YcbcrEncoding::Rec709)
		return PICAM_COLOUR_REC709;
	if (cs->ycbcrEncoding == ColorSpace::YcbcrEncoding::Rec601)
		return cs->range == ColorSpace::Range::Full ? PICAM_COLOUR_SYCC : PICAM_COLOUR_SMPTE170M;
	return PICAM_COLOUR_UNKNOWN;
}

YuvMatrix matrix_for(int colour_space)
{
	switch (colour_space) {
	case PICAM_COLOUR_REC709:
		return YuvMatrix::Limited709;
	case PICAM_COLOUR_SMPTE170M:
		return YuvMatrix::Limited601;
	default:
		return YuvMatrix::Full601;
	}
}

bool ends_with(const std::string &s, const char *suffix)
{
	size_t n = strlen(suffix);
	if (s.size() < n)
		return false;
	for (size_t i = 0; i < n; i++)
		if (tolower(static_cast<unsigned char>(s[s.size() - n + i])) != suffix[i])
			return false;
	return true;
}

bool has_format(const std::vector<PixelFormat> &list, const PixelFormat &format)
{
	return std::find(list.begin(), list.end(), format) != list.end();
}

/*
 * The size a camera with fixed sizes should use for `want`: not larger, and
 * with as much of the wanted aspect ratio as possible. Without such a size,
 * the smallest one.
 */
Size best_size(const std::vector<Size> &sizes, const Size &want)
{
	Size best;
	uint64_t best_usable = 0;
	for (const Size &s : sizes) {
		if (s.width > want.width || s.height > want.height)
			continue;
		/* the part of `s` with the aspect ratio of `want` */
		uint64_t usable = static_cast<uint64_t>(s.width) * want.height > static_cast<uint64_t>(s.height) * want.width
					  ? static_cast<uint64_t>(s.height) * want.width / want.height * s.height
					  : static_cast<uint64_t>(s.width) * want.height / want.width * s.width;
		uint64_t area = static_cast<uint64_t>(s.width) * s.height;
		uint64_t best_area = static_cast<uint64_t>(best.width) * best.height;
		if (usable > best_usable || (usable == best_usable && area < best_area)) {
			best = s;
			best_usable = usable;
		}
	}
	if (!best.isNull())
		return best;
	for (const Size &s : sizes)
		if (best.isNull() || static_cast<uint64_t>(s.width) * s.height < static_cast<uint64_t>(best.width) * best.height)
			best = s;
	return best;
}

} /* namespace */

/* ---- CompletedRequest ---------------------------------------------------- */

CompletedRequest::~CompletedRequest()
{
	session_->requeue(request_, generation_);
}

/* ---- FramePool ----------------------------------------------------------- */

FramePool::~FramePool()
{
	for (auto &s : slots_)
		free(s->data);
	for (auto &s : orphans_)
		free(s->data);
}

void FramePool::reset(uint32_t width, uint32_t height)
{
	std::lock_guard<std::mutex> lock(mutex_);
	writing_ = nullptr;
	pressure_ = {};
	for (auto &s : slots_) {
		if (s->state == State::Held)
			orphans_.push_back(std::move(s));
		else
			free(s->data);
	}
	slots_.clear();
	width_ = width;
	height_ = height;
	dropped_ = 0;
	if (!width || !height)
		return;
	size_t bytes = (static_cast<size_t>(width) * height * 4 + 63) & ~static_cast<size_t>(63);
	for (int i = 0; i < kSlots; i++) {
		auto s = std::make_unique<Slot>();
		s->id = next_id_++;
		s->data = static_cast<uint8_t *>(aligned_alloc(64, bytes));
		s->width = width;
		s->height = height;
		if (s->data)
			slots_.push_back(std::move(s));
	}
}

void FramePool::setAdaptive(bool enabled)
{
	std::lock_guard<std::mutex> lock(mutex_);
	adaptive_ = enabled;
	pressure_ = {};
	if (!enabled) {
		for (auto &s : slots_)
			if (s->state == State::Ready && s->width != width_)
				s->state = State::Free;
	}
}

uint8_t *FramePool::beginWrite(bool &half)
{
	std::lock_guard<std::mutex> lock(mutex_);
	Slot *target = nullptr;
	for (auto &s : slots_)
		if (s->state == State::Free) {
			target = s.get();
			break;
		}
	if (!target) {
		/* consumer holds the rest: overwrite the frame nobody took yet */
		for (auto &s : slots_)
			if (s->state == State::Ready) {
				target = s.get();
				dropped_++;
				break;
			}
	}
	if (!target) {
		dropped_++;
		return nullptr;
	}
	half = adaptive_ && pressure_.reduced() && width_ >= 1280 && height_ >= 720 &&
	       width_ % 4 == 0 && height_ % 4 == 0;
	target->width = half ? width_ / 2 : width_;
	target->height = half ? height_ / 2 : height_;
	target->state = State::Writing;
	writing_ = target;
	return target->data;
}

bool FramePool::endWrite(uint64_t sequence, int64_t timestamp_ns)
{
	std::lock_guard<std::mutex> lock(mutex_);
	if (!writing_)
		return false;
	if (!adaptive_ && writing_->width != width_) {
		writing_->state = State::Free;
		writing_ = nullptr;
		return false;
	}
	for (auto &s : slots_)
		if (s->state == State::Ready) {
			s->state = State::Free;
			dropped_++;
		}
	writing_->sequence = sequence;
	writing_->timestamp_ns = timestamp_ns;
	writing_->state = State::Ready;
	writing_ = nullptr;
	cond_.notify_all();
	return true;
}

bool FramePool::acquireLocked(picam_frame_t *out)
{
	for (auto &s : slots_) {
		if (s->state != State::Ready)
			continue;
		s->state = State::Held;
		out->data = s->data;
		out->width = s->width;
		out->height = s->height;
		out->stride = s->width * 4;
		out->size = s->width * s->height * 4;
		out->sequence = s->sequence;
		out->timestamp_ns = s->timestamp_ns;
		out->dropped = dropped_;
		if (adaptive_)
			pressure_.observe(dropped_);
		out->slot = s->id;
		dropped_ = 0;
		return true;
	}
	return false;
}

bool FramePool::acquire(picam_frame_t *out)
{
	std::lock_guard<std::mutex> lock(mutex_);
	return acquireLocked(out);
}

bool FramePool::waitAcquire(int timeout_ms, picam_frame_t *out)
{
	std::unique_lock<std::mutex> lock(mutex_);
	uint64_t generation = generation_;
	auto deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(timeout_ms);
	while (true) {
		if (acquireLocked(out))
			return true;
		if (generation != generation_)
			return false; /* woken by wakeAll() */
		if (cond_.wait_until(lock, deadline) == std::cv_status::timeout)
			return acquireLocked(out);
	}
}

bool FramePool::release(uint32_t slot)
{
	std::lock_guard<std::mutex> lock(mutex_);
	for (auto &s : slots_)
		if (s->id == slot) {
			if (s->state != State::Held)
				return false;
			s->state = State::Free;
			return true;
		}
	for (auto it = orphans_.begin(); it != orphans_.end(); ++it)
		if ((*it)->id == slot) {
			free((*it)->data);
			orphans_.erase(it);
			return true;
		}
	return false;
}

void FramePool::wakeAll()
{
	std::lock_guard<std::mutex> lock(mutex_);
	generation_++;
	cond_.notify_all();
}

/* ---- Session: lifecycle -------------------------------------------------- */

namespace {
/*
 * Cameras whose last session ended with manual colour gains: as long as the
 * process lives, libcamera starts the next one from there.
 */
std::mutex manual_gains_mutex;
std::set<std::string> manual_gains_left;
} // namespace

Session::Session(std::shared_ptr<Camera> camera, int index, std::vector<SensorMode> modes)
	: camera_(std::move(camera)), index_(index), modes_(std::move(modes)),
	  pending_(controls::controls)
{
	/* snapshot, so that controls can be set without touching the camera */
	for (const auto &[id, info] : camera_->controls())
		supported_controls_.insert(id->id());
	/* crops are given relative to the active pixel area, as rpicam-apps shows them */
	if (auto areas = camera_->properties().get(properties::PixelArrayActiveAreas)) {
		if (!areas->empty()) {
			crop_origin_x_ = (*areas)[0].x;
			crop_origin_y_ = (*areas)[0].y;
		}
	}
	/* a camera that cannot deliver YUV420, such as a USB webcam? */
	std::unique_ptr<CameraConfiguration> probe = camera_->generateConfiguration({ StreamRole::Viewfinder });
	if (probe && !probe->empty()) {
		const std::vector<PixelFormat> formats = probe->at(0).formats().pixelformats();
		software_ = !formats.empty() && !has_format(formats, formats::YUV420) &&
			    (has_format(formats, formats::YUYV) || has_format(formats, formats::MJPEG));
	}
	{
		std::lock_guard<std::mutex> lock(manual_gains_mutex);
		awb_returning_ = manual_gains_left.erase(camera_->id()) > 0;
	}
	camera_->requestCompleted.connect(this, &Session::onRequestCompleted);
	camera_->disconnected.connect(this, &Session::onDisconnected);
}

Session::~Session()
{
	close();
}

int Session::fail(int code, const std::string &message)
{
	std::lock_guard<std::mutex> lock(error_mutex_);
	last_error_ = message;
	return code;
}

std::string Session::lastError()
{
	std::lock_guard<std::mutex> lock(error_mutex_);
	return last_error_;
}

int Session::close()
{
	ApiLock lock(*this);
	if (closed_)
		return PICAM_OK;
	/* a recording is finished first; that it failed is the result */
	int result = PICAM_OK;
	if (running_)
		result = stopLocked();
	releaseBuffers();
	config_.reset();
	configured_ = false;
	{
		std::lock_guard<std::mutex> cb(callback_mutex_);
		callback_ = nullptr;
	}
	camera_->requestCompleted.disconnect(this, &Session::onRequestCompleted);
	camera_->disconnected.disconnect(this, &Session::onDisconnected);
	{
		std::scoped_lock locks(control_mutex_, manual_gains_mutex);
		if (manualWhiteBalance() || awb_returning_)
			manual_gains_left.insert(camera_->id());
	}
	camera_->release();
	camera_.reset();
	closed_ = true;
	pool_.wakeAll();
	return result;
}

/* With api_mutex_ held, at the end of every operation. */
void Session::publishState()
{
	int state = (configured_ ? 1 : 0) | (running_ ? 2 : 0);
	if (recording_) {
		std::lock_guard<std::mutex> rec(record_mutex_);
		state |= 4 | (record_clock_.paused() ? 8 : 0);
	}
	published_state_ = state;
}

int Session::state() const
{
	int state = published_state_;
	/* the encoder counts the frames of a recording between operations */
	if ((state & 4) && record_frames_ > 0)
		state |= 16;
	return state;
}

/* ---- Session: configuration ---------------------------------------------- */

int Session::configure(picam_config_t *cfg)
{
	ApiLock lock(*this);
	return configureLocked(cfg);
}

int Session::configureLocked(picam_config_t *c)
{
	if (closed_)
		return fail(PICAM_ERR_STATE, "the camera is closed");
	if (running_)
		return fail(PICAM_ERR_STATE, "the camera is running; stop it before configuring");
	if (c->use_case < PICAM_USE_PREVIEW || c->use_case > PICAM_USE_STILL)
		return fail(PICAM_ERR_INVALID_ARG, "unknown use case");

	releaseBuffers();
	configured_ = false;

	StreamRole role = c->use_case == PICAM_USE_STILL ? StreamRole::StillCapture
			: c->use_case == PICAM_USE_VIDEO ? StreamRole::VideoRecording
							 : StreamRole::Viewfinder;

	Size main_size(c->main_width, c->main_height);
	Size preview_size(c->preview_width, c->preview_height);
	if (main_size.width == 0 || main_size.height == 0) {
		if (c->use_case == PICAM_USE_PREVIEW && preview_size.width && preview_size.height) {
			main_size = preview_size;
		} else {
			auto probe = camera_->generateConfiguration({ role });
			if (!probe || probe->empty())
				return fail(PICAM_ERR_CONFIG, "the camera offers no configuration for this use case");
			main_size = probe->at(0).size;
			if (software_ && role == StreamRole::StillCapture) {
				/* the largest image of any format */
				const StreamFormats &formats = probe->at(0).formats();
				for (const PixelFormat &format : formats.pixelformats())
					for (const Size &size : formats.sizes(format))
						if (static_cast<uint64_t>(size.width) * size.height >
						    static_cast<uint64_t>(main_size.width) * main_size.height)
							main_size = size;
			}
		}
	}
	bool want_preview = (preview_size.width && preview_size.height) || c->use_case == PICAM_USE_PREVIEW;
	if (want_preview && (preview_size.width == 0 || preview_size.height == 0))
		preview_size = main_size;
	unsigned int buffers = c->buffer_count;
	if (!buffers)
		buffers = c->use_case == PICAM_USE_STILL ? 2 : c->use_case == PICAM_USE_VIDEO ? 6 : 4;
	if (software_) {
		int ret = configureSoftware(c, role, main_size, preview_size, want_preview, buffers);
		if (ret != PICAM_OK)
			return ret;
		return finishConfigure(c);
	}

	bool second = want_preview && preview_size != main_size;
	if (second && (preview_size.width > main_size.width || preview_size.height > main_size.height))
		return fail(PICAM_ERR_CONFIG, "the preview stream must not be larger than the main stream");

	std::vector<StreamRole> roles{ role };
	if (second)
		roles.push_back(StreamRole::Viewfinder);
	std::unique_ptr<CameraConfiguration> cfg = camera_->generateConfiguration(roles);
	if (!cfg || cfg->size() != roles.size())
		return fail(PICAM_ERR_CONFIG, "the camera cannot provide the requested streams");

	/* all streams share one colour space, see rpicam-apps for the choice */
	ColorSpace cs = ColorSpace::Sycc;
	if (c->use_case == PICAM_USE_VIDEO)
		cs = (main_size.width >= 1280 || main_size.height >= 720) ? ColorSpace::Rec709
									   : ColorSpace::Smpte170m;

	for (StreamConfiguration &sc : *cfg) {
		sc.pixelFormat = formats::YUV420;
		sc.colorSpace = cs;
		sc.bufferCount = buffers;
	}
	cfg->at(0).size = main_size;
	if (second)
		cfg->at(1).size = preview_size;

	Transform transform = Transform::Identity;
	if (c->hflip)
		transform |= Transform::HFlip;
	if (c->vflip)
		transform |= Transform::VFlip;
	cfg->orientation = Orientation::Rotate0 * transform;

	if (c->sensor_width && c->sensor_height) {
		SensorConfiguration sensor;
		sensor.outputSize = Size(c->sensor_width, c->sensor_height);
		sensor.bitDepth = c->sensor_bit_depth;
		if (!sensor.bitDepth) {
			sensor.bitDepth = 10;
			for (const SensorMode &m : modes_)
				if (m.width == c->sensor_width && m.height == c->sensor_height) {
					sensor.bitDepth = m.bit_depth;
					break;
				}
		}
		cfg->sensorConfig = sensor;
	}

	if (cfg->validate() == CameraConfiguration::Invalid)
		return fail(PICAM_ERR_CONFIG, "libcamera rejected the configuration");
	for (const StreamConfiguration &sc : *cfg)
		if (sc.pixelFormat != formats::YUV420)
			return fail(PICAM_ERR_CONFIG, "the camera cannot deliver YUV420 for this configuration");

	int ret = camera_->configure(cfg.get());
	if (ret < 0)
		return fail(PICAM_ERR_CONFIG, std::string("configuring the camera failed: ") + strerror(-ret));
	config_ = std::move(cfg);
	{
		/* the crop of this configuration, the base for PICAM_CTRL_ZOOM */
		std::lock_guard<std::mutex> ctl(control_mutex_);
		default_crop_ = Rectangle();
		focus_hflip_ = c->hflip != 0;
		focus_vflip_ = c->vflip != 0;
		const ControlInfoMap &info = camera_->controls();
		auto crop = info.find(&controls::ScalerCrop);
		if (crop != info.end() && crop->second.def().type() == ControlTypeRectangle)
			default_crop_ = crop->second.def().get<Rectangle>();
	}

	const StreamConfiguration &mc = config_->at(0);
	main_ = { mc.stream(), mc.size.width, mc.size.height, mc.stride };
	if (second) {
		const StreamConfiguration &pc = config_->at(1);
		preview_ = { pc.stream(), pc.size.width, pc.size.height, pc.stride };
	} else {
		preview_ = main_;
	}
	preview_enabled_ = want_preview;
	colour_space_ = colour_space_code(mc.colorSpace);
	c->out_main_stride = mc.stride;
	c->out_main_frame_size = mc.frameSize;
	return finishConfigure(c);
}

/* Buffers, requests and the values reported back, for every kind of camera. */
int Session::finishConfigure(picam_config_t *c)
{
	allocator_ = std::make_unique<FrameBufferAllocator>(camera_);
	size_t request_count = SIZE_MAX;
	for (const StreamConfiguration &sc : *config_) {
		if (allocator_->allocate(sc.stream()) < 0 || !mapBuffers(sc.stream())) {
			releaseBuffers();
			return fail(PICAM_ERR_NOMEM, "cannot allocate frame buffers");
		}
		request_count = std::min(request_count, allocator_->buffers(sc.stream()).size());
	}
	for (size_t i = 0; i < request_count; i++) {
		std::unique_ptr<Request> request = camera_->createRequest();
		if (!request) {
			releaseBuffers();
			return fail(PICAM_ERR_LIBCAMERA, "cannot create a request");
		}
		for (const StreamConfiguration &sc : *config_)
			if (request->addBuffer(sc.stream(), allocator_->buffers(sc.stream())[i].get()) < 0) {
				releaseBuffers();
				return fail(PICAM_ERR_LIBCAMERA, "cannot attach a buffer to a request");
			}
		requests_.push_back(std::move(request));
	}

	texture_supported_ = preview_enabled_ && (!software_ || (soft_pool_.dmabuf() && !scaled_.data));
	pool_.reset(preview_enabled_ ? preview_.width : 0, preview_enabled_ ? preview_.height : 0);
	fps_ = c->fps > 0 ? c->fps : (c->use_case == PICAM_USE_STILL ? 0.0 : 30.0);

	c->main_width = main_.width;
	c->main_height = main_.height;
	c->preview_width = preview_enabled_ ? preview_.width : 0;
	c->preview_height = preview_enabled_ ? preview_.height : 0;
	c->out_colour_space = colour_space_;
	current_ = *c;
	configured_ = true;
	return PICAM_OK;
}

/*
 * A camera without YUV420: one stream in YUYV or Motion JPEG at one of the
 * sizes the camera offers. Webcams send YUYV at full speed only for small
 * images, so larger ones are taken as Motion JPEG.
 */
int Session::configureSoftware(picam_config_t *c, StreamRole role, Size main_size, Size preview_size,
			       bool want_preview, unsigned int buffers)
{
	std::unique_ptr<CameraConfiguration> cfg = camera_->generateConfiguration({ role });
	if (!cfg || cfg->empty())
		return fail(PICAM_ERR_CONFIG, "the camera offers no configuration for this use case");
	StreamConfiguration &sc = cfg->at(0);
	const StreamFormats &formats = sc.formats();
	const std::vector<PixelFormat> list = formats.pixelformats();
	const bool yuyv = has_format(list, formats::YUYV);
	const bool mjpeg = has_format(list, formats::MJPEG);
	if (!yuyv && !mjpeg)
		return fail(PICAM_ERR_CONFIG, "the camera delivers neither YUV420, YUYV nor Motion JPEG");
	const bool large = static_cast<uint64_t>(main_size.width) * main_size.height > 640 * 480;
	PixelFormat format = mjpeg && (large || !yuyv) ? formats::MJPEG : formats::YUYV;
	Size size = best_size(formats.sizes(format), main_size);
	if (role == StreamRole::StillCapture && yuyv && mjpeg) {
		/* for a photo the larger image counts, not the frame rate */
		const PixelFormat other = format == formats::MJPEG ? formats::YUYV : formats::MJPEG;
		const Size other_size = best_size(formats.sizes(other), main_size);
		if (static_cast<uint64_t>(other_size.width) * other_size.height >
		    static_cast<uint64_t>(size.width) * size.height) {
			format = other;
			size = other_size;
		}
	}
	if (size.isNull())
		return fail(PICAM_ERR_CONFIG, "the camera offers no image size");

	sc.pixelFormat = format;
	sc.size = size;
	sc.bufferCount = buffers;
	if (cfg->validate() == CameraConfiguration::Invalid)
		return fail(PICAM_ERR_CONFIG, "libcamera rejected the configuration");
	if (sc.pixelFormat != format || sc.size != size)
		return fail(PICAM_ERR_CONFIG, "the camera cannot deliver " + size.toString() + " " + format.toString());
	int ret = camera_->configure(cfg.get());
	if (ret < 0)
		return fail(PICAM_ERR_CONFIG, std::string("configuring the camera failed: ") + strerror(-ret));
	config_ = std::move(cfg);
	{
		std::lock_guard<std::mutex> ctl(control_mutex_);
		default_crop_ = Rectangle();
	}

	const StreamConfiguration &mc = config_->at(0);
	source_format_ = format;
	source_stride_ = mc.stride;
	source_full_range_ = format == formats::MJPEG ||
			     (mc.colorSpace && mc.colorSpace->range == ColorSpace::Range::Full);
	soft_hflip_ = c->hflip != 0;
	soft_vflip_ = c->vflip != 0;

	main_ = { mc.stream(), size.width, size.height, i420_stride(size.width) };
	/* the camera may have chosen a smaller image than asked for */
	if (want_preview && (preview_size.width == 0 || preview_size.height == 0 ||
			     preview_size.width > size.width || preview_size.height > size.height))
		preview_size = size;
	preview_ = { nullptr, preview_size.width, preview_size.height, i420_stride(preview_size.width) };
	preview_enabled_ = want_preview;

	/* frames in flight: the preview, a still, and what the encoder holds */
	if (!soft_pool_.reset(size.width, size.height, c->use_case == PICAM_USE_VIDEO ? 10 : 3)) {
		releaseBuffers();
		return fail(PICAM_ERR_NOMEM, "cannot allocate the converted frames");
	}
	scaled_ = I420Buffer();
	scaled_storage_.clear();
	if (want_preview && preview_size != size) {
		scaled_.width = preview_size.width;
		scaled_.height = preview_size.height;
		scaled_.stride = i420_stride(preview_size.width);
		scaled_.size = static_cast<size_t>(scaled_.stride) * scaled_.height +
			       2 * static_cast<size_t>(scaled_.stride / 2) * ((scaled_.height + 1) / 2);
		scaled_storage_.resize(scaled_.size);
		scaled_.data = scaled_storage_.data();
	}

	/* the converted frames are always full range BT.601 */
	colour_space_ = PICAM_COLOUR_SYCC;
	c->out_main_stride = main_.stride;
	c->out_main_frame_size = static_cast<uint32_t>(static_cast<size_t>(main_.stride) * main_.height +
						       2 * static_cast<size_t>(main_.stride / 2) * ((main_.height + 1) / 2));
	return PICAM_OK;
}

bool Session::mapBuffers(Stream *stream)
{
	for (const std::unique_ptr<FrameBuffer> &buffer : allocator_->buffers(stream)) {
		MappedBuffer mb;
		std::map<int, size_t> extent; /* fd -> bytes to map */
		for (const FrameBuffer::Plane &plane : buffer->planes()) {
			size_t end = static_cast<size_t>(plane.offset) + plane.length;
			size_t &e = extent[plane.fd.get()];
			e = std::max(e, end);
			mb.total += plane.length;
		}
		std::map<int, uint8_t *> base;
		bool ok = true;
		for (const auto &[fd, length] : extent) {
			void *mem = mmap(nullptr, length, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
			if (mem == MAP_FAILED) {
				ok = false;
				break;
			}
			mb.maps.push_back({ mem, length });
			base[fd] = static_cast<uint8_t *>(mem);
		}
		if (!ok) {
			for (auto &[mem, length] : mb.maps)
				munmap(mem, length);
			return false;
		}
		for (const FrameBuffer::Plane &plane : buffer->planes())
			mb.planes.push_back(base[plane.fd.get()] + plane.offset);
		if (!buffer->planes().empty())
			mb.fd = buffer->planes()[0].fd.get();
		mapped_[buffer.get()] = std::move(mb);
	}
	return true;
}

void Session::releaseBuffers()
{
	requests_.clear();
	for (auto &[buffer, mb] : mapped_)
		for (auto &[mem, length] : mb.maps)
			munmap(mem, length);
	mapped_.clear();
	allocator_.reset();
	soft_pool_.clear();
	main_ = {};
	preview_ = {};
	preview_enabled_ = false;
	texture_supported_ = false;
}

/* ---- Session: start / stop ----------------------------------------------- */

int Session::start()
{
	ApiLock lock(*this);
	return startLocked();
}

int Session::startLocked()
{
	if (closed_)
		return fail(PICAM_ERR_STATE, "the camera is closed");
	if (!configured_)
		return fail(PICAM_ERR_STATE, "the camera is not configured");
	if (running_)
		return PICAM_OK;

	ControlList initial(controls::controls);
	/* The Pi pipeline can retain manual exposure across release/acquire.
	 * Start both controls in auto unless this session overrides them below. */
	if (supported_controls_.count(controls::ExposureTimeMode.id()) &&
	    supported_controls_.count(controls::AnalogueGainMode.id()))
		translateControl(initial, PICAM_CTRL_AE_ENABLE, { 1 });
	/* The same goes for manual colour gains. */
	if (supported_controls_.count(controls::AwbEnable.id()) &&
	    supported_controls_.count(controls::ColourGains.id()))
		translateControl(initial, PICAM_CTRL_AWB_ENABLE, { 1 });
	{
		std::lock_guard<std::mutex> lock(control_mutex_);
		for (const auto &[id, values] : control_values_) {
			/* a still may expose for longer than a video frame */
			if (id == PICAM_CTRL_ADAPTIVE_PREVIEW)
				continue;
			bool rate = id == PICAM_CTRL_FRAME_RATE || id == PICAM_CTRL_FRAME_DURATION_LIMITS;
			if (rate && current_.use_case == PICAM_USE_STILL)
				continue;
			translateControl(initial, id, values);
		}
		pending_.clear();
	}
	awb_frames_ = 0;
	if (fps_ > 0 && supported_controls_.count(controls::FrameDurationLimits.id()) &&
	    !initial.contains(controls::FrameDurationLimits.id())) {
		int64_t duration = static_cast<int64_t>(1e6 / fps_);
		std::array<int64_t, 2> limits{ duration, duration };
		initial.set(controls::FrameDurationLimits, std::span<const int64_t, 2>(limits));
	}

	{
		std::lock_guard<std::mutex> lock(queue_mutex_);
		queue_.clear();
		quit_ = false;
	}
	{
		std::lock_guard<std::mutex> lock(requeue_mutex_);
		generation_++;
		accepting_ = true;
	}
	{
		std::lock_guard<std::mutex> lock(metadata_mutex_);
		have_metadata_ = false;
	}
	frame_event_pending_ = false;
	last_frame_ns_ = 0;
	measured_fps_ = 0;
	process_thread_ = std::thread(&Session::processThread, this);

	auto abort_start = [&](int code, const std::string &message) {
		{
			std::lock_guard<std::mutex> lock(requeue_mutex_);
			accepting_ = false;
		}
		camera_->stop();
		{
			std::lock_guard<std::mutex> lock(queue_mutex_);
			quit_ = true;
		}
		queue_cond_.notify_all();
		process_thread_.join();
		return fail(code, message);
	};

	int ret = camera_->start(&initial);
	if (ret < 0)
		return abort_start(PICAM_ERR_LIBCAMERA, std::string("starting the camera failed: ") + strerror(-ret));

	for (std::unique_ptr<Request> &request : requests_) {
		request->reuse(Request::ReuseBuffers);
		ret = camera_->queueRequest(request.get());
		if (ret < 0)
			return abort_start(PICAM_ERR_LIBCAMERA,
					   std::string("queueing a request failed: ") + strerror(-ret));
	}
	running_ = true;
	return PICAM_OK;
}

int Session::stop()
{
	ApiLock lock(*this);
	if (closed_)
		return fail(PICAM_ERR_STATE, "the camera is closed");
	return stopLocked();
}

int Session::stopLocked()
{
	if (!running_)
		return PICAM_OK;
	int result = PICAM_OK;
	if (recording_)
		result = stopRecordingLocked(nullptr);

	{
		std::lock_guard<std::mutex> lock(requeue_mutex_);
		accepting_ = false;
	}
	camera_->stop();
	{
		std::lock_guard<std::mutex> lock(queue_mutex_);
		quit_ = true;
	}
	queue_cond_.notify_all();
	if (process_thread_.joinable())
		process_thread_.join();
	{
		std::lock_guard<std::mutex> lock(queue_mutex_);
		queue_.clear();
	}
	running_ = false;
	pool_.wakeAll();
	return result;
}

/* ---- Session: request flow ----------------------------------------------- */

void Session::onRequestCompleted(Request *request)
{
	if (request->status() == Request::RequestCancelled)
		return;
	{
		/* the time is taken here, before the frame waits for the process thread */
		std::lock_guard<std::mutex> lock(queue_mutex_);
		queue_.push_back({ request, boottime_ns() });
	}
	queue_cond_.notify_one();
}

/* A USB camera was unplugged. No frame arrives any more, so nothing else
 * would tell the application or a photo that waits for one. */
void Session::onDisconnected()
{
	{
		std::lock_guard<std::mutex> lock(still_mutex_);
		disconnected_ = true;
	}
	still_cond_.notify_all();
	postEvent(PICAM_EVENT_ERROR, PICAM_ERR_NO_CAMERA);
}

void Session::processThread()
{
	uint64_t generation;
	{
		std::lock_guard<std::mutex> lock(requeue_mutex_);
		generation = generation_;
	}
	while (true) {
		Request *request;
		int64_t arrival_ns;
		{
			std::unique_lock<std::mutex> lock(queue_mutex_);
			queue_cond_.wait(lock, [&] { return quit_ || !queue_.empty(); });
			if (quit_)
				return;
			request = queue_.front().first;
			arrival_ns = queue_.front().second;
			queue_.pop_front();
		}
		process(std::make_shared<CompletedRequest>(this, request, generation), arrival_ns);
	}
}

void Session::requeue(Request *request, uint64_t generation)
{
	std::lock_guard<std::mutex> lock(requeue_mutex_);
	if (!accepting_ || generation != generation_)
		return;
	request->reuse(Request::ReuseBuffers);
	{
		std::lock_guard<std::mutex> ctl(control_mutex_);
		if (!pending_.empty()) {
			request->controls().merge(pending_, ControlList::MergePolicy::OverwriteExisting);
			pending_.clear();
		}
	}
	camera_->queueRequest(request);
}

void Session::process(const std::shared_ptr<CompletedRequest> &cr, int64_t arrival_ns)
{
	Request *request = cr->request();
	FrameBuffer *buffer = request->findBuffer(main_.stream);
	if (!buffer || buffer->metadata().status != FrameMetadata::FrameSuccess)
		return; /* failed or start-up frame: hand it straight back */

	updateMetadata(request);

	/*
	 * How many frames in a row came without a pause, for the start of a
	 * recording. A pause is two and a half frame intervals, and at least a
	 * quarter of a second.
	 */
	double frame_rate = measured_fps_;
	if (frame_rate <= 0)
		frame_rate = fps_ > 0 ? fps_ : 30.0;
	const int64_t flowing_ns = std::max<int64_t>(250000000LL, static_cast<int64_t>(2.5e9 / frame_rate));
	flowing_frames_ = arrival_ns - last_frame_arrival_ns_ <= flowing_ns ? flowing_frames_ + 1 : 0;
	last_frame_arrival_ns_ = arrival_ns;

	std::shared_ptr<I420Buffer> soft;
	if (software_) {
		bool needed = preview_enabled_;
		if (!needed) {
			std::lock_guard<std::mutex> lock(still_mutex_);
			needed = still_wanted_;
		}
		if (!needed) {
			std::lock_guard<std::mutex> lock(record_mutex_);
			needed = recording_;
		}
		if (!needed)
			return;
		soft = decodeFrame(buffer);
		if (!soft)
			return; /* a damaged frame, or all converted frames are in use */
	}

	{
		std::lock_guard<std::mutex> lock(still_mutex_);
		if (still_wanted_) {
			still_frames_seen_++;
			int ae_state;
			{
				std::lock_guard<std::mutex> md(metadata_mutex_);
				ae_state = metadata_.ae_state;
			}
			const auto now = std::chrono::steady_clock::now();
			bool settled = (manual_exposure_ && manual_gain_) || ae_state == 2 ||
				       (ae_state < 0 && still_frames_seen_ >= 10) || now >= still_deadline_;
			if (awb_returning_ && now < still_awb_deadline_)
				settled = false;
			if (still_frames_seen_ >= 2 && settled) {
				still_result_ = cr;
				still_soft_ = soft;
				still_wanted_ = false;
				still_cond_.notify_all();
			}
		}
	}

	{
		std::lock_guard<std::mutex> lock(record_mutex_);
		if (recording_ && encoder_ && !record_clock_.paused()) {
			auto it = mapped_.find(buffer);
			if (it != mapped_.end()) {
				int64_t ts = static_cast<int64_t>(buffer->metadata().timestamp);
				if (auto v = request->metadata().get(controls::SensorTimestamp))
					ts = *v;
				/*
				 * A recording begins when the picture is flowing. Some webcams
				 * pause for a second or two after their first frames, or
				 * while their microphone is switched on, and may deliver an
				 * old frame first. Such frames are left out: the video would
				 * begin with a still picture, and its sound would start apart
				 * from it.
				 */
				int64_t real = frame_time_to_boottime(ts);
				bool stale = real < record_clock_.resumed_at;
				if (!stale && record_clock_.origin < 0) {
					bool old = (software_ || audio_) && arrival_ns - real > flowing_ns;
					bool paused = software_ && flowing_frames_ < 5;
					/* a camera that never gets there is recorded as it is */
					const int64_t patience_ns = 3000000000LL;
					if (arrival_ns < record_fresh_deadline_ns_)
						stale = old || paused;
					else if (arrival_ns < record_fresh_deadline_ns_ + patience_ns)
						stale = old;
					else if (old)
						real = arrival_ns;
					if (!stale) {
						record_clock_.origin = real;
						if (audio_)
							audio_->setClock(record_clock_);
					}
				}
				if (!stale) {
					int64_t ts_us = (real - record_clock_.origin) / 1000;
					VideoFrame frame;
					bool queued = false;
					if (soft) {
						frame.fd = soft->fd;
						frame.size = soft->size;
						frame.y = soft->y();
						frame.u = soft->u();
						frame.v = soft->v();
						frame.stride = soft->stride;
						frame.chroma_stride = soft->chromaStride();
						queued = encoder_->encodeFrame(frame, ts_us, soft);
					} else if (planesOf(request, main_, &frame.y, &frame.u, &frame.v)) {
						frame.fd = it->second.fd;
						frame.size = it->second.total;
						frame.stride = main_.stride;
						frame.chroma_stride = main_.stride / 2;
						queued = encoder_->encodeFrame(frame, ts_us, cr);
					}
					if (!queued)
						record_dropped_++;
				}
			}
		}
	}

	if (preview_enabled_ && !submitTexture(request, soft))
		convertPreview(request, soft);
}

/* The frame of a camera without YUV420 as YUV420, flipped as configured. */
std::shared_ptr<I420Buffer> Session::decodeFrame(FrameBuffer *buffer)
{
	auto it = mapped_.find(buffer);
	if (it == mapped_.end() || it->second.planes.empty())
		return nullptr;
	std::shared_ptr<I420Buffer> out = soft_pool_.acquire();
	if (!out)
		return nullptr;
	const uint8_t *data = it->second.planes[0];
	bool ok = true;
	out->beginWrite();
	if (source_format_ == formats::MJPEG) {
		const auto planes = buffer->metadata().planes();
		size_t used = planes.empty() ? 0 : planes[0].bytesused;
		std::string error;
		ok = used > 0 && mjpeg_to_i420(data, used, *out, error);
	} else {
		yuyv_to_i420(data, source_stride_, *out, source_full_range_);
	}
	if (ok && (soft_hflip_ || soft_vflip_))
		flip_i420(*out, soft_hflip_, soft_vflip_);
	out->endWrite();
	return ok ? out : nullptr;
}

void Session::updateMetadata(Request *request)
{
	const ControlList &md = request->metadata();
	picam_metadata_t m{};
	m.ae_state = -1;
	if (auto v = md.get(controls::SensorTimestamp))
		m.sensor_timestamp_ns = *v;
	if (auto v = md.get(controls::FrameDuration))
		m.frame_duration_us = *v;
	if (auto v = md.get(controls::ExposureTime))
		m.exposure_us = *v;
	if (auto v = md.get(controls::AnalogueGain))
		m.analogue_gain = *v;
	if (auto v = md.get(controls::DigitalGain))
		m.digital_gain = *v;
	if (auto v = md.get(controls::Lux))
		m.lux = *v;
	if (auto v = md.get(controls::ColourGains)) {
		m.colour_gain_r = (*v)[0];
		m.colour_gain_b = (*v)[1];
	}
	if (auto v = md.get(controls::ColourTemperature))
		m.colour_temperature = *v;
	if (auto v = md.get(controls::AeState))
		m.ae_state = *v;
	if (FrameBuffer *buffer = request->findBuffer(main_.stream)) {
		m.sequence = buffer->metadata().sequence;
		/* cameras without an ISP report little: take the time of the buffer */
		if (!m.sensor_timestamp_ns)
			m.sensor_timestamp_ns = static_cast<int64_t>(buffer->metadata().timestamp);
	}
	if (last_frame_ns_ > 0 && m.sensor_timestamp_ns > last_frame_ns_) {
		int64_t interval_us = (m.sensor_timestamp_ns - last_frame_ns_) / 1000;
		if (!m.frame_duration_us)
			m.frame_duration_us = interval_us;
		double fps = 1e6 / interval_us;
		double before = measured_fps_;
		measured_fps_ = before > 0 ? before * 0.9 + fps * 0.1 : fps;
	}
	last_frame_ns_ = m.sensor_timestamp_ns;

	std::lock_guard<std::mutex> lock(metadata_mutex_);
	if (awb_returning_) {
		/*
		 * The gains stay as they are for some ten frames, until the first
		 * result is there, and then approach it by a twentieth per frame.
		 */
		const int frames = ++awb_frames_;
		auto same = [](double a, double b) { return std::abs(a - b) <= 0.002 * std::abs(b); };
		bool stable = have_metadata_ && same(m.colour_gain_r, metadata_.colour_gain_r) &&
			      same(m.colour_gain_b, metadata_.colour_gain_b);
		awb_stable_ = stable ? awb_stable_ + 1 : 0;
		if (frames > 16 && awb_stable_ >= 3)
			awb_returning_ = false;
	}
	metadata_ = m;
	have_metadata_ = true;
}

bool Session::manualWhiteBalance() const
{
	auto gains = control_values_.find(PICAM_CTRL_COLOUR_GAINS);
	if (gains != control_values_.end())
		return gains->second[0] > 0 && gains->second[1] > 0;
	auto enable = control_values_.find(PICAM_CTRL_AWB_ENABLE);
	return enable != control_values_.end() && enable->second[0] == 0;
}

bool Session::planesOf(Request *request, const StreamInfo &info, const uint8_t **y, const uint8_t **u,
		       const uint8_t **v)
{
	FrameBuffer *buffer = request->findBuffer(info.stream);
	if (!buffer)
		return false;
	auto it = mapped_.find(buffer);
	if (it == mapped_.end() || it->second.planes.empty())
		return false;
	const MappedBuffer &mb = it->second;
	*y = mb.planes[0];
	if (mb.planes.size() >= 3) {
		*u = mb.planes[1];
		*v = mb.planes[2];
	} else {
		/* a single plane holding Y, U and V one after another */
		*u = *y + static_cast<size_t>(info.stride) * info.height;
		*v = *u + static_cast<size_t>(info.stride / 2) * ((info.height + 1) / 2);
	}
	return true;
}

int Session::previewTexture(int command, int64_t *id)
{
	// Release the registry and GL resources outside the session lock.
	std::shared_ptr<PreviewTexture> detached;
	std::lock_guard<std::mutex> guard(texture_mutex_);
	if (!id || closed_)
		return PICAM_ERR_INVALID_ARG;
	switch (command) {
	case 0:
		detached = std::move(texture_);
		break;
	case 1:
		if (!texture_ && texture_supported_) {
			texture_ = PreviewTexture::create();
			texture_frames_ = 0;
			texture_failed_ = texture_paused_ = texture_rgba_ = false;
		}
		break;
	case 2:
		break;
	case 3:
		*id = texture_ && !texture_failed_ ? texture_frames_ : -1;
		return PICAM_OK;
	case 4: case 5: case 6: case 7:
		texture_rgba_ = command & 1;
		texture_paused_ = command & 2;
		break;
	default:
		return PICAM_ERR_INVALID_ARG;
	}
	*id = texture_ && !texture_failed_ ? texture_->id() : -1;
	return PICAM_OK;
}

bool Session::submitTexture(Request *request, const std::shared_ptr<I420Buffer> &soft)
{
	using Result = PreviewTexture::Result;
	std::shared_ptr<PreviewTexture> texture;
	{
		std::lock_guard<std::mutex> guard(texture_mutex_);
		if (!texture_ || texture_failed_)
			return false;
		if (texture_paused_)
			return !texture_rgba_;
		texture = texture_;
	}

	// Only the process thread renders. Queries and mode changes must never
	// wait for the GPU. Ignore completion after a detach or replacement.
	auto finish = [&](Result result) {
		std::lock_guard<std::mutex> guard(texture_mutex_);
		if (texture != texture_)
			return false;
		texture_failed_ = result == Result::Failed;
		if (result == Result::Submitted)
			++texture_frames_;
		return !texture_failed_ && !texture_rgba_;
	};
	auto fallback = [&](const char *reason) {
		if (std::getenv("PICAM_TEXTURE_LOG"))
			std::fprintf(stderr, "picam: RGBA fallback: %s\n", reason);
		return finish(Result::Failed);
	};

	const int stride = preview_.stride;
	const int height = preview_.height;
	const int bytes = stride * height;
	DmaPlane planes[3]{};
	if (soft) {
		// A separately scaled USB preview lives in ordinary memory.
		if (soft->fd < 0 || scaled_.data)
			return fallback(scaled_.data ? "software-scaled preview" : "no USB DMA-BUF");
		planes[0] = { soft->fd, 0, stride };
	} else {
		auto *buffer = request->findBuffer(preview_.stream);
		if (!buffer || buffer->planes().empty())
			return true;
		const auto &source = buffer->planes();
		for (unsigned i = 0; i < 3 && i < source.size(); ++i)
			planes[i] = { source[i].fd.get(), int(source[i].offset), i ? stride / 2 : stride };
		if (source.size() != 3 && source.size() != 1)
			return fallback("unsupported DMA-BUF plane count");
	}
	if (!planes[1].pitch) {
		planes[1] = { planes[0].fd, planes[0].offset + bytes, stride / 2 };
		planes[2] = { planes[0].fd, planes[1].offset + stride / 2 * ((height + 1) / 2), stride / 2 };
	}
	return finish(texture->draw(planes, preview_.width, height, matrix_for(colour_space_)));
}

void Session::convertPreview(Request *request, const std::shared_ptr<I420Buffer> &soft)
{
	const uint8_t *y, *u, *v;
	if (soft) {
		const I420Buffer *src = soft.get();
		if (scaled_.data) {
			scale_i420(*soft, scaled_);
			src = &scaled_;
		}
		y = src->y();
		u = src->u();
		v = src->v();
	} else if (!planesOf(request, preview_, &y, &u, &v)) {
		return;
	}
	bool half;
	uint8_t *dst = pool_.beginWrite(half);
	if (!dst)
		return;
	const auto matrix = matrix_for(colour_space_);
	if (half) {
		/* The slot holds full-size RGBA. Use the space after the smaller
		 * RGBA image as scratch, without reallocating or changing the camera. */
		const auto w = preview_.width / 2, h = preview_.height / 2;
		const size_t pixels = static_cast<size_t>(w) * h;
		I420Buffer small{ dst + 4 * pixels, pixels * 3 / 2, -1, w, h, w };
		halve_i420(y, u, v, preview_.stride, small);
		preview_worker_.convert(small.y(), w, small.u(), small.v(), w, h, dst, matrix);
	} else {
		preview_worker_.convert(y, preview_.stride, u, v, preview_.width, preview_.height, dst, matrix);
	}

	uint64_t sequence;
	int64_t timestamp;
	{
		std::lock_guard<std::mutex> lock(metadata_mutex_);
		sequence = metadata_.sequence;
		timestamp = metadata_.sensor_timestamp_ns;
	}
	if (pool_.endWrite(sequence, timestamp) && !frame_event_pending_.exchange(true))
		postEvent(PICAM_EVENT_FRAME, static_cast<int64_t>(sequence));
}

void Session::postEvent(int32_t event, int64_t arg)
{
	std::lock_guard<std::mutex> lock(callback_mutex_);
	if (callback_)
		callback_(callback_user_data_, event, arg);
}

/* ---- Session: controls and metadata -------------------------------------- */

int Session::translateControl(ControlList &out, int id, const std::vector<double> &v)
{
	auto supported = [&](const ControlId &c) { return supported_controls_.count(c.id()) > 0; };
	auto need = [&](size_t n) { return v.size() == n; };
	const char *unsupported = "this camera does not support the control";

	switch (id) {
	case PICAM_CTRL_BRIGHTNESS:
		if (!need(1))
			return fail(PICAM_ERR_INVALID_ARG, "brightness takes one value");
		if (!supported(controls::Brightness))
			return fail(PICAM_ERR_UNSUPPORTED, unsupported);
		out.set(controls::Brightness, static_cast<float>(v[0]));
		return PICAM_OK;
	case PICAM_CTRL_CONTRAST:
		if (!need(1))
			return fail(PICAM_ERR_INVALID_ARG, "contrast takes one value");
		if (!supported(controls::Contrast))
			return fail(PICAM_ERR_UNSUPPORTED, unsupported);
		out.set(controls::Contrast, static_cast<float>(v[0]));
		return PICAM_OK;
	case PICAM_CTRL_SATURATION:
		if (!need(1))
			return fail(PICAM_ERR_INVALID_ARG, "saturation takes one value");
		if (!supported(controls::Saturation))
			return fail(PICAM_ERR_UNSUPPORTED, unsupported);
		out.set(controls::Saturation, static_cast<float>(v[0]));
		return PICAM_OK;
	case PICAM_CTRL_SHARPNESS:
		if (!need(1))
			return fail(PICAM_ERR_INVALID_ARG, "sharpness takes one value");
		if (!supported(controls::Sharpness))
			return fail(PICAM_ERR_UNSUPPORTED, unsupported);
		out.set(controls::Sharpness, static_cast<float>(v[0]));
		return PICAM_OK;
	case PICAM_CTRL_EXPOSURE_TIME_US:
		if (!need(1))
			return fail(PICAM_ERR_INVALID_ARG, "exposure time takes one value");
		if (!supported(controls::ExposureTime))
			return fail(PICAM_ERR_UNSUPPORTED, unsupported);
		/* libcamera ignores ExposureTime unless the mode is manual */
		if (v[0] > 0) {
			out.set(controls::ExposureTime, static_cast<int32_t>(v[0]));
			if (supported(controls::ExposureTimeMode))
				out.set(controls::ExposureTimeMode, static_cast<int32_t>(controls::ExposureTimeModeManual));
		} else if (supported(controls::ExposureTimeMode)) {
			out.set(controls::ExposureTimeMode, static_cast<int32_t>(controls::ExposureTimeModeAuto));
		}
		return PICAM_OK;
	case PICAM_CTRL_ANALOGUE_GAIN:
		if (!need(1))
			return fail(PICAM_ERR_INVALID_ARG, "analogue gain takes one value");
		if (!supported(controls::AnalogueGain))
			return fail(PICAM_ERR_UNSUPPORTED, unsupported);
		if (v[0] > 0) {
			out.set(controls::AnalogueGain, static_cast<float>(v[0]));
			if (supported(controls::AnalogueGainMode))
				out.set(controls::AnalogueGainMode, static_cast<int32_t>(controls::AnalogueGainModeManual));
		} else if (supported(controls::AnalogueGainMode)) {
			out.set(controls::AnalogueGainMode, static_cast<int32_t>(controls::AnalogueGainModeAuto));
		}
		return PICAM_OK;
	case PICAM_CTRL_EXPOSURE_VALUE:
		if (!need(1))
			return fail(PICAM_ERR_INVALID_ARG, "exposure value takes one value");
		if (!supported(controls::ExposureValue))
			return fail(PICAM_ERR_UNSUPPORTED, unsupported);
		out.set(controls::ExposureValue, static_cast<float>(v[0]));
		return PICAM_OK;
	case PICAM_CTRL_AE_ENABLE:
		if (!need(1))
			return fail(PICAM_ERR_INVALID_ARG, "AE enable takes one value");
		if (supported(controls::ExposureTimeMode) && supported(controls::AnalogueGainMode)) {
			out.set(controls::ExposureTimeMode,
				static_cast<int32_t>(v[0] != 0 ? controls::ExposureTimeModeAuto
							       : controls::ExposureTimeModeManual));
			out.set(controls::AnalogueGainMode,
				static_cast<int32_t>(v[0] != 0 ? controls::AnalogueGainModeAuto
							       : controls::AnalogueGainModeManual));
		} else if (supported(controls::AeEnable)) {
			out.set(controls::AeEnable, v[0] != 0);
		} else {
			return fail(PICAM_ERR_UNSUPPORTED, unsupported);
		}
		return PICAM_OK;
	case PICAM_CTRL_AE_METERING_MODE:
		if (!need(1))
			return fail(PICAM_ERR_INVALID_ARG, "metering mode takes one value");
		if (!supported(controls::AeMeteringMode))
			return fail(PICAM_ERR_UNSUPPORTED, unsupported);
		out.set(controls::AeMeteringMode, static_cast<int32_t>(v[0]));
		return PICAM_OK;
	case PICAM_CTRL_AE_EXPOSURE_MODE:
		if (!need(1))
			return fail(PICAM_ERR_INVALID_ARG, "exposure mode takes one value");
		if (!supported(controls::AeExposureMode))
			return fail(PICAM_ERR_UNSUPPORTED, unsupported);
		out.set(controls::AeExposureMode, static_cast<int32_t>(v[0]));
		return PICAM_OK;
	case PICAM_CTRL_AE_CONSTRAINT_MODE:
		if (!need(1))
			return fail(PICAM_ERR_INVALID_ARG, "constraint mode takes one value");
		if (!supported(controls::AeConstraintMode))
			return fail(PICAM_ERR_UNSUPPORTED, unsupported);
		out.set(controls::AeConstraintMode, static_cast<int32_t>(v[0]));
		return PICAM_OK;
	case PICAM_CTRL_AWB_ENABLE:
		if (!need(1))
			return fail(PICAM_ERR_INVALID_ARG, "AWB enable takes one value");
		if (!supported(controls::AwbEnable))
			return fail(PICAM_ERR_UNSUPPORTED, unsupported);
		out.set(controls::AwbEnable, v[0] != 0);
		return PICAM_OK;
	case PICAM_CTRL_AWB_MODE:
		if (!need(1))
			return fail(PICAM_ERR_INVALID_ARG, "AWB mode takes one value");
		if (!supported(controls::AwbMode))
			return fail(PICAM_ERR_UNSUPPORTED, unsupported);
		out.set(controls::AwbMode, static_cast<int32_t>(v[0]));
		return PICAM_OK;
	case PICAM_CTRL_COLOUR_GAINS: {
		if (!need(2))
			return fail(PICAM_ERR_INVALID_ARG, "colour gains take two values");
		if (!supported(controls::ColourGains))
			return fail(PICAM_ERR_UNSUPPORTED, unsupported);
		std::array<float, 2> gains{ static_cast<float>(v[0]), static_cast<float>(v[1]) };
		out.set(controls::ColourGains, std::span<const float, 2>(gains));
		return PICAM_OK;
	}
	case PICAM_CTRL_SCALER_CROP:
		if (!need(4))
			return fail(PICAM_ERR_INVALID_ARG, "scaler crop takes four values");
		if (!supported(controls::ScalerCrop))
			return fail(PICAM_ERR_UNSUPPORTED, unsupported);
		if (v[2] < 1 || v[3] < 1)
			return fail(PICAM_ERR_INVALID_ARG, "the crop is empty");
		out.set(controls::ScalerCrop,
			Rectangle(static_cast<int>(v[0]) + crop_origin_x_, static_cast<int>(v[1]) + crop_origin_y_,
				  static_cast<unsigned int>(v[2]), static_cast<unsigned int>(v[3])));
		return PICAM_OK;
	case PICAM_CTRL_ZOOM: {
		if (!need(1) || v[0] < 1)
			return fail(PICAM_ERR_INVALID_ARG, "zoom takes one value of at least 1");
		if (!supported(controls::ScalerCrop))
			return fail(PICAM_ERR_UNSUPPORTED, unsupported);
		/*
		 * Relative to the crop the pipeline chose for the configuration,
		 * which already has the aspect ratio of the image. Before the
		 * first configuration the value is only remembered.
		 */
		if (default_crop_.isNull())
			return PICAM_OK;
		unsigned int width = std::max(1u, static_cast<unsigned int>(default_crop_.width / v[0]));
		unsigned int height = std::max(1u, static_cast<unsigned int>(default_crop_.height / v[0]));
		out.set(controls::ScalerCrop,
			Rectangle(default_crop_.x + static_cast<int>((default_crop_.width - width) / 2),
				  default_crop_.y + static_cast<int>((default_crop_.height - height) / 2),
				  width, height));
		return PICAM_OK;
	}
	case PICAM_CTRL_FRAME_RATE: {
		if (!need(1) || v[0] <= 0)
			return fail(PICAM_ERR_INVALID_ARG, "frame rate takes one positive value");
		if (!supported(controls::FrameDurationLimits))
			return fail(PICAM_ERR_UNSUPPORTED, unsupported);
		int64_t duration = static_cast<int64_t>(1e6 / v[0]);
		std::array<int64_t, 2> limits{ duration, duration };
		out.set(controls::FrameDurationLimits, std::span<const int64_t, 2>(limits));
		return PICAM_OK;
	}
	case PICAM_CTRL_FRAME_DURATION_LIMITS: {
		if (!need(2))
			return fail(PICAM_ERR_INVALID_ARG, "frame duration limits take two values");
		if (!supported(controls::FrameDurationLimits))
			return fail(PICAM_ERR_UNSUPPORTED, unsupported);
		std::array<int64_t, 2> limits{ static_cast<int64_t>(v[0]), static_cast<int64_t>(v[1]) };
		out.set(controls::FrameDurationLimits, std::span<const int64_t, 2>(limits));
		return PICAM_OK;
	}
	case PICAM_CTRL_AF_POINT: {
		if (!supported(controls::AfMode) || !supported(controls::AfMetering) || !supported(controls::AfWindows))
			return fail(PICAM_ERR_UNSUPPORTED, "this camera has no autofocus windows");
		if (need(1) && v[0] == 0) {
			out.set(controls::AfMetering, static_cast<int32_t>(controls::AfMeteringAuto));
			return PICAM_OK;
		}
		if (!need(2) || !(v[0] >= 0 && v[0] <= 1 && v[1] >= 0 && v[1] <= 1))
			return fail(PICAM_ERR_INVALID_ARG, "focus point must be in the unit square");

		/* Recompute from the sticky crop even when it has already been
		 * delivered to the camera. All these controls use sensor pixels. */
		ControlList crop(controls::controls);
		for (int key : { PICAM_CTRL_SCALER_CROP, PICAM_CTRL_ZOOM }) {
			auto it = control_values_.find(key);
			if (it != control_values_.end())
				translateControl(crop, key, it->second);
		}
		Rectangle area = crop.get(controls::ScalerCrop).value_or(default_crop_);
		if (area.isNull())
			return PICAM_OK; /* computed again when the camera starts */
		std::array<Rectangle, 1> windows{
			focus_window(area, v[0], v[1], focus_hflip_, focus_vflip_)
		};
		out.set(controls::AfWindows, std::span<const Rectangle>(windows));
		out.set(controls::AfMetering, static_cast<int32_t>(controls::AfMeteringWindows));
		return PICAM_OK;
	}
	case PICAM_CTRL_AF_MODE:
		if (!need(1))
			return fail(PICAM_ERR_INVALID_ARG, "AF mode takes one value");
		if (!supported(controls::AfMode))
			return fail(PICAM_ERR_UNSUPPORTED, "this camera has no autofocus");
		out.set(controls::AfMode, static_cast<int32_t>(v[0]));
		return PICAM_OK;
	case PICAM_CTRL_LENS_POSITION:
		if (!need(1))
			return fail(PICAM_ERR_INVALID_ARG, "lens position takes one value");
		if (!supported(controls::LensPosition))
			return fail(PICAM_ERR_UNSUPPORTED, "this camera has no focus control");
		out.set(controls::LensPosition, static_cast<float>(v[0]));
		return PICAM_OK;
	case PICAM_CTRL_AF_TRIGGER:
		if (!need(1))
			return fail(PICAM_ERR_INVALID_ARG, "AF trigger takes one value");
		if (!supported(controls::AfTrigger))
			return fail(PICAM_ERR_UNSUPPORTED, "this camera has no autofocus");
		out.set(controls::AfTrigger, static_cast<int32_t>(v[0]));
		return PICAM_OK;
	default:
		return fail(PICAM_ERR_INVALID_ARG, "unknown control id");
	}
}

int Session::setControl(int id, const double *values, int count)
{
	/* deliberately not serialised with api_mutex_: never blocks on a capture */
	if (closed_)
		return fail(PICAM_ERR_STATE, "the camera is closed");
	if (!values || count < 1 || count > 8)
		return fail(PICAM_ERR_INVALID_ARG, "invalid control values");
	std::vector<double> v(values, values + count);

	std::lock_guard<std::mutex> ctl(control_mutex_);

	if (id == PICAM_CTRL_ADAPTIVE_PREVIEW) {
		if (count != 1 || (v[0] != 0 && v[0] != 1))
			return fail(PICAM_ERR_INVALID_ARG, "adaptive preview expects 0 or 1");
		pool_.setAdaptive(v[0] != 0);
		control_values_[id] = v;
		return PICAM_OK;
	}

	/* frame rate 0 returns to the rate of the configuration */
	if (id == PICAM_CTRL_FRAME_RATE && count == 1 && v[0] <= 0) {
		control_values_.erase(PICAM_CTRL_FRAME_RATE);
		if (fps_ > 0 && control_values_.count(PICAM_CTRL_FRAME_DURATION_LIMITS) == 0)
			translateControl(pending_, PICAM_CTRL_FRAME_RATE, { fps_ });
		return PICAM_OK;
	}

	ControlList translated(controls::controls);
	int ret = translateControl(translated, id, v);
	if (ret != PICAM_OK)
		return ret;
	pending_.merge(translated, ControlList::MergePolicy::OverwriteExisting);
	if (id == PICAM_CTRL_AF_TRIGGER)
		return PICAM_OK; /* a one-shot action */

	if (id == PICAM_CTRL_FRAME_RATE)
		control_values_.erase(PICAM_CTRL_FRAME_DURATION_LIMITS);
	if (id == PICAM_CTRL_FRAME_DURATION_LIMITS)
		control_values_.erase(PICAM_CTRL_FRAME_RATE);
	if (id == PICAM_CTRL_ZOOM)
		control_values_.erase(PICAM_CTRL_SCALER_CROP);
	if (id == PICAM_CTRL_SCALER_CROP)
		control_values_.erase(PICAM_CTRL_ZOOM);
	const bool manual_wb = manualWhiteBalance();
	control_values_[id] = v;
	if (id == PICAM_CTRL_ZOOM || id == PICAM_CTRL_SCALER_CROP) {
		auto point = control_values_.find(PICAM_CTRL_AF_POINT);
		if (point != control_values_.end())
			translateControl(pending_, PICAM_CTRL_AF_POINT, point->second);
	}
	if (id == PICAM_CTRL_EXPOSURE_TIME_US)
		manual_exposure_ = v[0] > 0;
	if (id == PICAM_CTRL_ANALOGUE_GAIN)
		manual_gain_ = v[0] > 0;
	if (id == PICAM_CTRL_AE_ENABLE && v[0] != 0) {
		/* auto exposure overrides manual values */
		control_values_.erase(PICAM_CTRL_EXPOSURE_TIME_US);
		control_values_.erase(PICAM_CTRL_ANALOGUE_GAIN);
		manual_exposure_ = false;
		manual_gain_ = false;
	}
	if (id == PICAM_CTRL_AWB_ENABLE && v[0] != 0) {
		/* auto white balance overrides manual gains, also after a restart */
		control_values_.erase(PICAM_CTRL_COLOUR_GAINS);
		/* gains still waiting for a request would win over it; 0 is auto */
		if (pending_.contains(controls::ColourGains.id()))
			translateControl(pending_, PICAM_CTRL_COLOUR_GAINS, { 0, 0 });
	}
	if (manualWhiteBalance()) {
		awb_returning_ = false;
	} else if (manual_wb && supported_controls_.count(controls::ColourGains.id())) {
		awb_frames_ = 0;
		awb_returning_ = true;
	}
	return PICAM_OK;
}

int Session::getControl(int id, double *values, int capacity, int *count)
{
	if (!values || !count || capacity < 0)
		return fail(PICAM_ERR_INVALID_ARG, "invalid arguments");
	std::lock_guard<std::mutex> ctl(control_mutex_);
	auto it = control_values_.find(id);
	if (it == control_values_.end()) {
		*count = 0;
		return PICAM_OK;
	}
	if (static_cast<size_t>(capacity) < it->second.size())
		return fail(PICAM_ERR_INVALID_ARG, "the value buffer is too small");
	std::copy(it->second.begin(), it->second.end(), values);
	*count = static_cast<int>(it->second.size());
	return PICAM_OK;
}

int Session::getMetadata(picam_metadata_t *out)
{
	if (!out)
		return fail(PICAM_ERR_INVALID_ARG, "invalid arguments");
	std::lock_guard<std::mutex> lock(metadata_mutex_);
	if (!have_metadata_)
		return PICAM_ERR_AGAIN;
	*out = metadata_;
	return PICAM_OK;
}

/* ---- Session: stills ------------------------------------------------------ */

std::shared_ptr<CompletedRequest> Session::waitStill(int timeout_ms, std::shared_ptr<I420Buffer> *soft)
{
	/*
	 * With a long manual exposure every frame takes that long, and the
	 * camera discards some after a start before it delivers two good ones.
	 */
	std::chrono::microseconds exposure{ 0 };
	{
		std::lock_guard<std::mutex> ctl(control_mutex_);
		auto it = control_values_.find(PICAM_CTRL_EXPOSURE_TIME_US);
		if (it != control_values_.end() && it->second[0] > 0)
			exposure = std::chrono::microseconds(static_cast<int64_t>(it->second[0]));
	}
	std::unique_lock<std::mutex> lock(still_mutex_);
	still_result_.reset();
	still_soft_.reset();
	still_frames_seen_ = 0;
	still_deadline_ = std::chrono::steady_clock::now() + std::chrono::milliseconds(timeout_ms);
	/* a snapshot of a recording (0) does not wait; else see awb_returning_ */
	const std::chrono::milliseconds awb_ms{ timeout_ms > 0 && awb_returning_ ? 4000 : 0 };
	still_awb_deadline_ = still_deadline_ + awb_ms;
	still_wanted_ = true;
	/* on top of the settle time, allow for a slow first frame */
	still_cond_.wait_for(lock,
			     std::chrono::milliseconds(timeout_ms) + awb_ms + std::chrono::seconds(5) + 10 * exposure,
			     [&] { return still_result_ != nullptr || disconnected_; });
	still_wanted_ = false;
	*soft = std::move(still_soft_);
	return std::move(still_result_);
}

int Session::captureJpeg(const picam_still_opts_t *opts, uint8_t **data, uint32_t *size)
{
	ApiLock lock(*this);
	if (closed_)
		return fail(PICAM_ERR_STATE, "the camera is closed");
	if (!data || !size)
		return fail(PICAM_ERR_INVALID_ARG, "invalid arguments");
	*data = nullptr;
	*size = 0;

	uint32_t width = opts ? opts->width : 0;
	uint32_t height = opts ? opts->height : 0;
	int quality = opts ? opts->quality : 0;
	int settle_ms = opts && opts->settle_timeout_ms > 0 ? opts->settle_timeout_ms : 2000;
	bool restore = opts ? opts->restore != 0 : true;

	const bool was_configured = configured_;
	const bool was_running = running_;
	picam_config_t previous = current_;

	/* already running a suitable still configuration? */
	bool matches = (!width && !height) || (width == main_.width && height == main_.height);
	if (recording_ && !matches)
		return fail(PICAM_ERR_BUSY, "a snapshot must match the video resolution");
	bool direct = recording_ || (running_ && current_.use_case == PICAM_USE_STILL && matches);

	int result = PICAM_OK;
	/* handed out at the very end, when nothing can fail any more */
	uint8_t *jpeg = nullptr;
	unsigned long length = 0;
	if (!direct) {
		if (running_)
			stopLocked();
		picam_config_t still{};
		still.struct_size = sizeof(still);
		still.use_case = PICAM_USE_STILL;
		still.main_width = width;
		still.main_height = height;
		if (was_configured) {
			still.hflip = previous.hflip;
			still.vflip = previous.vflip;
		}
		result = configureLocked(&still);
		if (result == PICAM_OK)
			result = startLocked();
	}

	if (result == PICAM_OK) {
		std::shared_ptr<I420Buffer> soft;
		std::shared_ptr<CompletedRequest> cr = waitStill(recording_ ? 0 : settle_ms, &soft);
		const uint8_t *y = nullptr, *u = nullptr, *v = nullptr;
		if (soft) {
			y = soft->y();
			u = soft->u();
			v = soft->v();
		}
		if (!cr) {
			result = disconnected_ ? fail(PICAM_ERR_NO_CAMERA, "the camera was disconnected")
					       : fail(PICAM_ERR_TIMEOUT, "the camera delivered no frame");
		} else if (!soft && !planesOf(cr->request(), main_, &y, &u, &v)) {
			result = fail(PICAM_ERR_LIBCAMERA, "the frame buffer is not mapped");
		} else {
			std::string error;
			if (!encode_jpeg_yuv420(y, main_.stride, u, v, main_.stride / 2, main_.width, main_.height,
						quality, &jpeg, &length, error))
				result = fail(PICAM_ERR_ENCODER, error);
		}
	}

	if (!direct) {
		/* keep the reason of a failed capture when restoring works */
		std::string capture_error = result != PICAM_OK ? lastError() : std::string();
		stopLocked();
		if (restore && was_configured) {
			int ret = configureLocked(&previous);
			if (ret == PICAM_OK && was_running)
				ret = startLocked();
			if (result == PICAM_OK)
				result = ret;
			else if (ret == PICAM_OK)
				fail(result, capture_error);
		}
	}
	if (result != PICAM_OK) {
		/* also a photo that was taken, when the camera could not be restored */
		free(jpeg);
		return result;
	}
	*data = jpeg;
	*size = static_cast<uint32_t>(length);
	return PICAM_OK;
}

/* ---- Session: recording --------------------------------------------------- */

int Session::startRecording(const char *path, const picam_video_opts_t *opts)
{
	ApiLock lock(*this);
	if (closed_)
		return fail(PICAM_ERR_STATE, "the camera is closed");
	if (!path || !*path)
		return fail(PICAM_ERR_INVALID_ARG, "no output path");
	if (!running_)
		return fail(PICAM_ERR_STATE, "the camera is not running");
	if (recording_)
		return fail(PICAM_ERR_BUSY, "a recording is already in progress");
	if (current_.use_case != PICAM_USE_VIDEO)
		return fail(PICAM_ERR_STATE, "recording needs a video configuration (PICAM_USE_VIDEO)");

	/* which encoder: the hardware one where it exists and can take the frames */
	int wanted = opts ? opts->encoder : PICAM_ENCODER_AUTO;
	if (wanted < PICAM_ENCODER_AUTO || wanted > PICAM_ENCODER_SOFTWARE)
		return fail(PICAM_ERR_INVALID_ARG, "unknown encoder");
	bool hardware = !H264Encoder::findDevice().empty();
	/*
	 * The hardware encoder takes the picture area of 1920x1080, upright or on
	 * its side: 8160 macroblocks. Beyond that it writes a damaged stream
	 * (1920x1152) or does not start at all (1920x1200).
	 */
	const uint32_t macroblocks = ((main_.width + 15) / 16) * ((main_.height + 15) / 16);
	bool too_large = main_.width > 1920 || main_.height > 1920 || macroblocks > 8160;
	bool no_dmabuf = software_ && !soft_pool_.dmabuf();
	bool use_software;
	if (wanted == PICAM_ENCODER_SOFTWARE) {
		use_software = true;
	} else if (wanted == PICAM_ENCODER_HARDWARE) {
		use_software = false;
	} else {
		use_software = soft_h264_supported() && (!hardware || too_large || no_dmabuf);
	}
	if (use_software) {
		if (!soft_h264_supported())
			return fail(PICAM_ERR_UNSUPPORTED,
				    "libpicam was built without the software H.264 encoder (needs libopenh264-dev)");
	} else {
		if (!hardware)
			return fail(PICAM_ERR_UNSUPPORTED,
				    "no H.264 hardware encoder (bcm2835-codec-encode) on this system, and "
				    "libpicam was built without the software encoder (needs libopenh264-dev)");
		if (too_large)
			return fail(PICAM_ERR_UNSUPPORTED, "the hardware encoder is limited to 1920x1080");
		if (no_dmabuf)
			return fail(PICAM_ERR_UNSUPPORTED,
				    "recording from this camera needs a DMA heap (/dev/dma_heap, group video)");
	}

	std::string file(path);
	int container = opts ? opts->container : PICAM_CONTAINER_AUTO;
	if (container == PICAM_CONTAINER_AUTO)
		container = (ends_with(file, ".mp4") || ends_with(file, ".m4v") || ends_with(file, ".mov"))
				    ? PICAM_CONTAINER_MP4
				    : PICAM_CONTAINER_H264;

	double fps = fps_ > 0 ? fps_ : 30.0;
	{
		std::lock_guard<std::mutex> ctl(control_mutex_);
		auto it = control_values_.find(PICAM_CTRL_FRAME_RATE);
		if (it != control_values_.end() && it->second[0] > 0)
			fps = it->second[0];
	}
	/* a webcam chooses its frame rate itself */
	if (software_ && measured_fps_ > 0)
		fps = std::round(measured_fps_ * 10) / 10;

	/* the microphone is opened first: it is the part most likely to fail */
	std::unique_ptr<AudioRecorder> audio;
	if (opts && opts->audio) {
		if (container != PICAM_CONTAINER_MP4)
			return fail(PICAM_ERR_INVALID_ARG, "sound needs an MP4 file, a raw H.264 stream has none");
		if (!audio_supported())
			return fail(PICAM_ERR_UNSUPPORTED,
				    "libpicam was built without sound (needs libasound2-dev and libopus-dev)");
		if (opts->audio_channels < 0 || opts->audio_channels > 2)
			return fail(PICAM_ERR_INVALID_ARG, "sound has 1 or 2 channels");
		AudioParams ap;
		ap.device.assign(opts->audio_device, strnlen(opts->audio_device, sizeof(opts->audio_device)));
		if (ap.device.empty())
			ap.device = find_camera_microphone(camera_->id());
		if (ap.device.empty())
			return fail(PICAM_ERR_INVALID_ARG,
				    "this camera has no microphone of its own; name one of "
				    "picam_audio_devices_json() in audio_device");
		ap.channels = opts->audio_channels;
		ap.bitrate = opts->audio_bitrate;
		audio = std::make_unique<AudioRecorder>();
		std::string audio_error;
		bool audio_started = audio->start(
			ap,
			[this](const uint8_t *bytes, size_t length, uint32_t samples) {
				if (record_failed_)
					return false;
				if (!sink_->writeAudio(bytes, length, samples)) {
					record_failed_ = true;
					postEvent(PICAM_EVENT_ERROR, PICAM_ERR_IO);
					return false;
				}
				return true;
			},
			[this] {
				/* the video goes on without sound */
				postEvent(PICAM_EVENT_ERROR, PICAM_ERR_AUDIO);
			},
			audio_error);
		if (!audio_started)
			return fail(PICAM_ERR_IO, audio_error);
	}

	std::unique_ptr<VideoSink> sink;
	if (container == PICAM_CONTAINER_MP4) {
		auto mp4 = std::make_unique<Mp4Sink>(main_.width, main_.height, fps);
		if (!mp4->open(file))
			return fail(PICAM_ERR_IO, mp4->error());
		if (audio)
			mp4->enableAudio(audio->channels(), audio->preSkip());
		sink = std::move(mp4);
	} else {
		auto raw = std::make_unique<RawFileSink>();
		if (!raw->open(file))
			return fail(PICAM_ERR_IO, raw->error());
		sink = std::move(raw);
	}

	H264Params params;
	params.width = main_.width;
	params.height = main_.height;
	params.stride = main_.stride;
	params.fps = fps;
	params.bitrate = opts ? opts->bitrate : 0;
	if (params.bitrate <= 0) {
		double bits = 0.16 * main_.width * main_.height * fps;
		params.bitrate = static_cast<int>(std::clamp(bits, 1.0e6, 25.0e6));
	}
	params.intra_period = opts && opts->intra_period > 0 ? opts->intra_period
							      : static_cast<int>(std::lround(fps));
	params.profile = opts ? opts->profile : 0;
	params.inline_headers = opts && opts->inline_headers;
	params.rec709 = colour_space_ == PICAM_COLOUR_REC709;
	params.full_range = software_;

	sink_ = std::move(sink);
	record_dropped_ = 0;
	record_frames_ = 0;
	record_first_us_ = -1;
	record_last_us_ = -1;
	record_failed_ = false;
	record_encoder_failed_ = false;
	record_clock_ = {};
	record_fresh_deadline_ns_ = boottime_ns() + 3000000000LL;

	std::unique_ptr<VideoEncoder> encoder;
	if (use_software) {
		auto soft = std::make_unique<SoftH264Encoder>();
		soft->onFailure([this] {
			/* the video ends here: said now, not only when it is stopped */
			record_encoder_failed_ = true;
			postEvent(PICAM_EVENT_ERROR, PICAM_ERR_ENCODER);
		});
		encoder = std::move(soft);
	} else {
		encoder = std::make_unique<H264Encoder>();
	}
	record_encoder_ = use_software ? PICAM_ENCODER_SOFTWARE : PICAM_ENCODER_HARDWARE;
	std::string error;
	bool started = encoder->start(
		params,
		[this](const uint8_t *bytes, size_t length, int64_t timestamp_us, bool keyframe) {
			if (record_failed_)
				return;
			if (!sink_->write(bytes, length, timestamp_us, keyframe)) {
				record_failed_ = true;
				postEvent(PICAM_EVENT_ERROR, PICAM_ERR_IO);
				return;
			}
			/* The hardware encoder can deliver SPS/PPS separately. */
			if (!sink_->hasPicture())
				return;
			record_frames_++;
			if (record_first_us_ < 0)
				record_first_us_ = timestamp_us;
			record_last_us_ = timestamp_us;
		},
		error);
	if (!started) {
		audio.reset();
		sink_->finish();
		sink_.reset();
		remove(file.c_str());
		return fail(PICAM_ERR_ENCODER, error);
	}

	std::lock_guard<std::mutex> rec(record_mutex_);
	encoder_ = std::move(encoder);
	audio_ = std::move(audio);
	recording_ = true;
	return PICAM_OK;
}

int Session::setRecordingPaused(bool paused)
{
	ApiLock lock(*this);
	if (closed_ || !recording_)
		return fail(PICAM_ERR_STATE, "no recording is in progress");
	std::lock_guard<std::mutex> rec(record_mutex_);
	record_clock_.setPaused(paused, boottime_ns());
	if (audio_)
		audio_->setClock(record_clock_);
	return PICAM_OK;
}

int Session::stopRecording(picam_recording_stats_t *out)
{
	ApiLock lock(*this);
	if (closed_)
		return fail(PICAM_ERR_STATE, "the camera is closed");
	return stopRecordingLocked(out);
}

int Session::stopRecordingLocked(picam_recording_stats_t *out)
{
	if (!recording_)
		return fail(PICAM_ERR_STATE, "no recording is in progress");

	std::unique_ptr<VideoEncoder> encoder;
	std::unique_ptr<AudioRecorder> audio;
	{
		std::lock_guard<std::mutex> rec(record_mutex_);
		recording_ = false;
		encoder = std::move(encoder_);
		audio = std::move(audio_);
	}
	/* both end now; the encoder then delivers the frames it still holds */
	uint64_t audio_samples = 0;
	uint64_t audio_gaps = 0;
	if (audio) {
		audio->stop();
		audio_samples = audio->samples();
		audio_gaps = audio->gaps();
		audio.reset();
	}
	encoder->stop();
	/* frames the encoder took and then left out */
	record_dropped_ += encoder->lostFrames();
	encoder.reset();

	bool ok = sink_->finish();
	std::string error = sink_->error();
	uint64_t bytes = sink_->bytesWritten();
	sink_.reset();

	if (out) {
		out->frames = record_frames_;
		out->bytes = bytes;
		out->dropped = record_dropped_;
		out->duration_us = record_first_us_ >= 0 ? record_last_us_ - record_first_us_ : 0;
		out->audio_duration_us = static_cast<int64_t>(audio_samples * 1000000ULL / kAudioRate);
		out->audio_gaps = audio_gaps;
		out->encoder = record_encoder_;
		out->reserved = 0;
	}
	/* If the first frame failed, the empty file is a consequence of that failure. */
	if (record_encoder_failed_ && !record_failed_)
		return fail(PICAM_ERR_ENCODER, "the H.264 encoder failed during the recording; the video ends early");
	if (!ok || record_failed_)
		return fail(PICAM_ERR_IO, error.empty() ? "writing the recording failed" : error);
	return PICAM_OK;
}

/* ---- Session: preview frames ---------------------------------------------- */

int Session::setEventCallback(picam_event_cb cb, int64_t user_data)
{
	std::lock_guard<std::mutex> lock(callback_mutex_);
	callback_ = cb;
	callback_user_data_ = user_data;
	frame_event_pending_ = false;
	return PICAM_OK;
}

int Session::frameAcquire(picam_frame_t *out)
{
	if (!out)
		return PICAM_ERR_INVALID_ARG;
	/* cleared first, so a frame arriving from now on raises a new event */
	frame_event_pending_ = false;
	return pool_.acquire(out) ? PICAM_OK : PICAM_ERR_AGAIN;
}

int Session::frameWait(int timeout_ms, picam_frame_t *out)
{
	if (!out)
		return PICAM_ERR_INVALID_ARG;
	frame_event_pending_ = false;
	if (pool_.waitAcquire(timeout_ms < 0 ? 0 : timeout_ms, out))
		return PICAM_OK;
	return fail(PICAM_ERR_TIMEOUT, "no frame arrived in time");
}

int Session::frameRelease(const picam_frame_t *frame)
{
	if (!frame)
		return PICAM_ERR_INVALID_ARG;
	return pool_.release(frame->slot) ? PICAM_OK : fail(PICAM_ERR_INVALID_ARG, "unknown frame");
}

} /* namespace picam */
