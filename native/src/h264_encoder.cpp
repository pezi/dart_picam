/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * h264_encoder.cpp - H.264 hardware encoder (V4L2 M2M, bcm2835-codec).
 *
 * The buffer handling follows rpicam-apps' encoder/h264_encoder.cpp
 * (BSD-2-Clause, Copyright (C) 2020 Raspberry Pi Ltd).
 */
#include "h264_encoder.hpp"

#include <algorithm>
#include <cerrno>
#include <chrono>
#include <cstring>
#include <fstream>

#include <dirent.h>
#include <fcntl.h>
#include <poll.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

#include <linux/videodev2.h>

namespace picam {

namespace {

int xioctl(int fd, unsigned long ctl, void *arg)
{
	int ret, tries = 10;
	do {
		ret = ioctl(fd, ctl, arg);
	} while (ret == -1 && errno == EINTR && tries-- > 0);
	return ret;
}

bool set_ctrl(int fd, uint32_t id, int value)
{
	v4l2_control ctrl = {};
	ctrl.id = id;
	ctrl.value = value;
	return xioctl(fd, VIDIOC_S_CTRL, &ctrl) == 0;
}

std::string sys_error(const std::string &what)
{
	return "H.264 encoder: " + what + ": " + std::strerror(errno);
}

} /* namespace */

H264Encoder::H264Encoder() = default;

H264Encoder::~H264Encoder()
{
	stop();
}

std::string H264Encoder::findDevice()
{
	std::string found;
	DIR *dir = opendir("/sys/class/video4linux");
	if (dir) {
		while (dirent *e = readdir(dir)) {
			std::string node = e->d_name;
			if (node.rfind("video", 0) != 0)
				continue;
			std::ifstream f("/sys/class/video4linux/" + node + "/name");
			std::string name;
			std::getline(f, name);
			if (name == "bcm2835-codec-encode") {
				found = "/dev/" + node;
				break;
			}
		}
		closedir(dir);
	}
	if (found.empty())
		return found;
	int fd = open(found.c_str(), O_RDWR | O_CLOEXEC);
	if (fd < 0)
		return std::string();
	v4l2_capability cap = {};
	bool ok = xioctl(fd, VIDIOC_QUERYCAP, &cap) == 0 &&
		  (cap.capabilities & (V4L2_CAP_VIDEO_M2M_MPLANE | V4L2_CAP_VIDEO_M2M));
	close(fd);
	return ok ? found : std::string();
}

bool H264Encoder::start(const H264Params &p, OutputCallback output, std::string &error)
{
	std::string device = findDevice();
	if (device.empty()) {
		error = "no H.264 hardware encoder (bcm2835-codec-encode) on this system";
		return false;
	}
	fd_ = open(device.c_str(), O_RDWR | O_NONBLOCK | O_CLOEXEC);
	if (fd_ < 0) {
		error = sys_error("cannot open " + device);
		return false;
	}
	output_ = std::move(output);

	auto fail = [&](const std::string &what) {
		error = sys_error(what);
		cleanup();
		return false;
	};

	if (p.bitrate > 0 && !set_ctrl(fd_, V4L2_CID_MPEG_VIDEO_BITRATE, p.bitrate))
		return fail("cannot set bitrate");

	int profile = p.profile == 2 ? V4L2_MPEG_VIDEO_H264_PROFILE_BASELINE
				     : p.profile == 1 ? V4L2_MPEG_VIDEO_H264_PROFILE_MAIN
						      : V4L2_MPEG_VIDEO_H264_PROFILE_HIGH;
	if (!set_ctrl(fd_, V4L2_CID_MPEG_VIDEO_H264_PROFILE, profile))
		return fail("cannot set profile");

	/* level 4.0 allows 245760 macroblocks per second (1080p30) */
	double mbps = ((p.width + 15) / 16) * ((p.height + 15) / 16) * p.fps;
	int level = mbps > 245760 ? V4L2_MPEG_VIDEO_H264_LEVEL_4_2 : V4L2_MPEG_VIDEO_H264_LEVEL_4_0;
	if (!set_ctrl(fd_, V4L2_CID_MPEG_VIDEO_H264_LEVEL, level))
		return fail("cannot set level");

	if (p.intra_period > 0 && !set_ctrl(fd_, V4L2_CID_MPEG_VIDEO_H264_I_PERIOD, p.intra_period))
		return fail("cannot set intra period");

	if (p.inline_headers && !set_ctrl(fd_, V4L2_CID_MPEG_VIDEO_REPEAT_SEQ_HEADER, 1))
		return fail("cannot enable inline headers");

	v4l2_format fmt = {};
	fmt.type = V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE;
	fmt.fmt.pix_mp.width = p.width;
	fmt.fmt.pix_mp.height = p.height;
	fmt.fmt.pix_mp.pixelformat = V4L2_PIX_FMT_YUV420;
	fmt.fmt.pix_mp.plane_fmt[0].bytesperline = p.stride;
	fmt.fmt.pix_mp.field = V4L2_FIELD_ANY;
	fmt.fmt.pix_mp.colorspace = p.full_range ? V4L2_COLORSPACE_JPEG
						  : p.rec709 ? V4L2_COLORSPACE_REC709 : V4L2_COLORSPACE_SMPTE170M;
	fmt.fmt.pix_mp.num_planes = 1;
	if (xioctl(fd_, VIDIOC_S_FMT, &fmt) < 0)
		return fail("cannot set input format");

	fmt = {};
	fmt.type = V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE;
	fmt.fmt.pix_mp.width = p.width;
	fmt.fmt.pix_mp.height = p.height;
	fmt.fmt.pix_mp.pixelformat = V4L2_PIX_FMT_H264;
	fmt.fmt.pix_mp.field = V4L2_FIELD_ANY;
	fmt.fmt.pix_mp.colorspace = V4L2_COLORSPACE_DEFAULT;
	fmt.fmt.pix_mp.num_planes = 1;
	fmt.fmt.pix_mp.plane_fmt[0].bytesperline = 0;
	fmt.fmt.pix_mp.plane_fmt[0].sizeimage = 512 << 10;
	if (xioctl(fd_, VIDIOC_S_FMT, &fmt) < 0)
		return fail("cannot set output format");

	if (p.fps > 0) {
		v4l2_streamparm parm = {};
		parm.type = V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE;
		parm.parm.output.timeperframe.numerator = static_cast<uint32_t>(90000.0 / p.fps);
		parm.parm.output.timeperframe.denominator = 90000;
		if (xioctl(fd_, VIDIOC_S_PARM, &parm) < 0)
			return fail("cannot set frame rate");
	}

	v4l2_requestbuffers reqbufs = {};
	reqbufs.count = kNumOutputBuffers;
	reqbufs.type = V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE;
	reqbufs.memory = V4L2_MEMORY_DMABUF;
	if (xioctl(fd_, VIDIOC_REQBUFS, &reqbufs) < 0)
		return fail("cannot request input buffers");
	{
		std::lock_guard<std::mutex> lock(input_mutex_);
		input_available_ = {};
		for (unsigned int i = 0; i < reqbufs.count && i < kNumOutputBuffers; i++)
			input_available_.push(i);
	}

	reqbufs = {};
	reqbufs.count = kNumCaptureBuffers;
	reqbufs.type = V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE;
	reqbufs.memory = V4L2_MEMORY_MMAP;
	if (xioctl(fd_, VIDIOC_REQBUFS, &reqbufs) < 0)
		return fail("cannot request output buffers");
	num_capture_ = std::min<int>(reqbufs.count, kNumCaptureBuffers);

	for (int i = 0; i < num_capture_; i++) {
		v4l2_plane planes[VIDEO_MAX_PLANES] = {};
		v4l2_buffer buffer = {};
		buffer.type = V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE;
		buffer.memory = V4L2_MEMORY_MMAP;
		buffer.index = i;
		buffer.length = 1;
		buffer.m.planes = planes;
		if (xioctl(fd_, VIDIOC_QUERYBUF, &buffer) < 0)
			return fail("cannot query output buffer");
		void *mem = mmap(nullptr, buffer.m.planes[0].length, PROT_READ | PROT_WRITE, MAP_SHARED, fd_,
				 buffer.m.planes[0].m.mem_offset);
		if (mem == MAP_FAILED)
			return fail("cannot map output buffer");
		capture_[i].mem = mem;
		capture_[i].size = buffer.m.planes[0].length;
		if (xioctl(fd_, VIDIOC_QBUF, &buffer) < 0)
			return fail("cannot queue output buffer");
	}

	v4l2_buf_type type = V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE;
	if (xioctl(fd_, VIDIOC_STREAMON, &type) < 0)
		return fail("cannot start input stream");
	type = V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE;
	if (xioctl(fd_, VIDIOC_STREAMON, &type) < 0)
		return fail("cannot start output stream");
	streaming_ = true;

	abort_poll_ = false;
	abort_output_ = false;
	frames_in_ = 0;
	frames_out_ = 0;
	output_thread_ = std::thread(&H264Encoder::outputThread, this);
	poll_thread_ = std::thread(&H264Encoder::pollThread, this);
	return true;
}

bool H264Encoder::encode(int fd, size_t size, int64_t timestamp_us, std::shared_ptr<void> keepalive)
{
	if (fd_ < 0 || abort_poll_)
		return false;
	int index;
	{
		std::lock_guard<std::mutex> lock(input_mutex_);
		if (input_available_.empty())
			return false; /* encoder is behind: drop this frame */
		index = input_available_.front();
		input_available_.pop();
		input_keepalive_[index] = std::move(keepalive);
	}

	v4l2_buffer buf = {};
	v4l2_plane planes[VIDEO_MAX_PLANES] = {};
	buf.type = V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE;
	buf.index = index;
	buf.field = V4L2_FIELD_NONE;
	buf.memory = V4L2_MEMORY_DMABUF;
	buf.length = 1;
	buf.timestamp.tv_sec = timestamp_us / 1000000;
	buf.timestamp.tv_usec = timestamp_us % 1000000;
	buf.m.planes = planes;
	buf.m.planes[0].m.fd = fd;
	buf.m.planes[0].bytesused = size;
	buf.m.planes[0].length = size;
	if (xioctl(fd_, VIDIOC_QBUF, &buf) < 0) {
		std::shared_ptr<void> drop;
		std::lock_guard<std::mutex> lock(input_mutex_);
		drop.swap(input_keepalive_[index]);
		input_available_.push(index);
		return false;
	}
	frames_in_++;
	return true;
}

void H264Encoder::pollThread()
{
	using clock = std::chrono::steady_clock;
	clock::time_point abort_seen{};
	while (true) {
		pollfd p = { fd_, POLLIN | POLLOUT, 0 };
		int ret = poll(&p, 1, abort_poll_ ? 100 : 200);
		if (ret == -1 && errno != EINTR)
			break;

		bool got_output = false;
		if (ret > 0) {
			/* an input buffer the encoder is done with */
			v4l2_buffer buf = {};
			v4l2_plane planes[VIDEO_MAX_PLANES] = {};
			buf.type = V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE;
			buf.memory = V4L2_MEMORY_DMABUF;
			buf.length = 1;
			buf.m.planes = planes;
			bool got_input = xioctl(fd_, VIDIOC_DQBUF, &buf) == 0;
			if (got_input) {
				std::shared_ptr<void> release;
				{
					std::lock_guard<std::mutex> lock(input_mutex_);
					if (buf.index < kNumOutputBuffers) {
						release.swap(input_keepalive_[buf.index]);
						input_available_.push(buf.index);
					}
				}
				/* `release` returns the frame to the camera here */
			}

			/* an encoded buffer */
			buf = {};
			memset(planes, 0, sizeof(planes));
			buf.type = V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE;
			buf.memory = V4L2_MEMORY_MMAP;
			buf.length = 1;
			buf.m.planes = planes;
			if (xioctl(fd_, VIDIOC_DQBUF, &buf) == 0) {
				got_output = true;
				int64_t ts = buf.timestamp.tv_sec * static_cast<int64_t>(1000000) +
					     buf.timestamp.tv_usec;
				OutputItem item = { capture_[buf.index].mem, buf.m.planes[0].bytesused,
						    buf.m.planes[0].length, buf.index,
						    !!(buf.flags & V4L2_BUF_FLAG_KEYFRAME), ts };
				std::lock_guard<std::mutex> lock(output_mutex_);
				output_queue_.push(item);
				output_cond_.notify_one();
			}

			if (!got_input && !got_output)
				std::this_thread::sleep_for(std::chrono::milliseconds(2));
		}

		if (abort_poll_) {
			if (abort_seen == clock::time_point{})
				abort_seen = clock::now();
			/*
			 * Done once every input came back and the encoder stayed
			 * quiet for one poll interval; give up after two seconds.
			 */
			if (clock::now() - abort_seen > std::chrono::seconds(2))
				break;
			std::lock_guard<std::mutex> lock(input_mutex_);
			if (ret == 0 && input_available_.size() == kNumOutputBuffers)
				break;
		}
	}
}

void H264Encoder::outputThread()
{
	while (true) {
		OutputItem item;
		{
			std::unique_lock<std::mutex> lock(output_mutex_);
			output_cond_.wait(lock, [&] { return abort_output_ || !output_queue_.empty(); });
			if (output_queue_.empty())
				return;
			item = output_queue_.front();
			output_queue_.pop();
		}

		if (output_ && item.bytes_used > 0)
			output_(static_cast<const uint8_t *>(item.mem), item.bytes_used, item.timestamp_us,
				item.keyframe);
		frames_out_++;

		v4l2_buffer buf = {};
		v4l2_plane planes[VIDEO_MAX_PLANES] = {};
		buf.type = V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE;
		buf.memory = V4L2_MEMORY_MMAP;
		buf.index = item.index;
		buf.length = 1;
		buf.m.planes = planes;
		buf.m.planes[0].bytesused = 0;
		buf.m.planes[0].length = item.length;
		xioctl(fd_, VIDIOC_QBUF, &buf);
	}
}

void H264Encoder::stop()
{
	if (fd_ < 0)
		return;
	if (poll_thread_.joinable()) {
		abort_poll_ = true;
		poll_thread_.join();
	}
	if (output_thread_.joinable()) {
		{
			std::lock_guard<std::mutex> lock(output_mutex_);
			abort_output_ = true;
		}
		output_cond_.notify_all();
		output_thread_.join();
	}
	cleanup();
}

void H264Encoder::cleanup()
{
	if (fd_ < 0)
		return;
	if (streaming_) {
		v4l2_buf_type type = V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE;
		xioctl(fd_, VIDIOC_STREAMOFF, &type);
		type = V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE;
		xioctl(fd_, VIDIOC_STREAMOFF, &type);
		streaming_ = false;
	}

	v4l2_requestbuffers reqbufs = {};
	reqbufs.count = 0;
	reqbufs.type = V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE;
	reqbufs.memory = V4L2_MEMORY_DMABUF;
	xioctl(fd_, VIDIOC_REQBUFS, &reqbufs);

	for (int i = 0; i < num_capture_; i++) {
		if (capture_[i].mem)
			munmap(capture_[i].mem, capture_[i].size);
		capture_[i] = {};
	}
	num_capture_ = 0;

	reqbufs = {};
	reqbufs.count = 0;
	reqbufs.type = V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE;
	reqbufs.memory = V4L2_MEMORY_MMAP;
	xioctl(fd_, VIDIOC_REQBUFS, &reqbufs);

	close(fd_);
	fd_ = -1;

	/* frames the encoder never gave back */
	std::array<std::shared_ptr<void>, kNumOutputBuffers> release;
	{
		std::lock_guard<std::mutex> lock(input_mutex_);
		release.swap(input_keepalive_);
		input_available_ = {};
	}
	output_ = nullptr;
}

} /* namespace picam */
