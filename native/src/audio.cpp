/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * audio.cpp - microphones (ALSA) and Opus encoding.
 */
#include "audio.hpp"

#include <algorithm>
#include <atomic>
#include <cerrno>
#include <cstdio>
#include <cstring>
#include <mutex>
#include <thread>
#include <time.h>
#include <unistd.h>

#include "json.hpp"

#ifdef PICAM_HAVE_AUDIO
#include <alsa/asoundlib.h>
#include <opus.h>
#endif

namespace picam {

namespace {

int64_t clock_ns(clockid_t id)
{
	struct timespec ts;
	clock_gettime(id, &ts);
	return static_cast<int64_t>(ts.tv_sec) * 1000000000LL + ts.tv_nsec;
}

#ifdef PICAM_HAVE_AUDIO

std::string read_line(const std::string &path)
{
	std::string line;
	FILE *f = fopen(path.c_str(), "r");
	if (!f)
		return line;
	char buf[128];
	if (fgets(buf, sizeof(buf), f))
		line = buf;
	fclose(f);
	while (!line.empty() && (line.back() == '\n' || line.back() == '\r' || line.back() == ' '))
		line.pop_back();
	return line;
}

/* "1-1.3:1.2" (sysfs name of a USB interface) -> "1.3" */
std::string usb_port_of_card(int card)
{
	char link[64];
	snprintf(link, sizeof(link), "/sys/class/sound/card%d/device", card);
	char target[512];
	ssize_t n = readlink(link, target, sizeof(target) - 1);
	if (n <= 0)
		return "";
	target[n] = 0;
	std::string name(target);
	size_t slash = name.rfind('/');
	if (slash != std::string::npos)
		name = name.substr(slash + 1);
	size_t dash = name.find('-');
	size_t colon = name.find(':');
	if (dash == std::string::npos || colon == std::string::npos || colon < dash)
		return "";
	return name.substr(dash + 1, colon - dash - 1);
}

#endif /* PICAM_HAVE_AUDIO */

} /* namespace */

int64_t boottime_ns()
{
	return clock_ns(CLOCK_BOOTTIME);
}

int64_t frame_time_to_boottime(int64_t timestamp_ns)
{
	const int64_t limit = 10000000000LL; /* a frame is never older than this */
	int64_t boot = clock_ns(CLOCK_BOOTTIME);
	int64_t age = boot - timestamp_ns;
	if (age >= 0 && age < limit)
		return timestamp_ns;
	int64_t mono = clock_ns(CLOCK_MONOTONIC);
	age = mono - timestamp_ns;
	if (age >= 0 && age < limit)
		return boot - age;
	return boot;
}

std::string audio_devices_json()
{
	JsonWriter w;
	w.beginArray();
	for (const AudioDevice &d : list_audio_devices()) {
		w.beginObject();
		w.key("device");
		w.value(d.device);
		w.key("card");
		w.value(d.card);
		w.key("name");
		w.value(d.name);
		w.key("usbId");
		if (d.usb_id.empty())
			w.null();
		else
			w.value(d.usb_id);
		w.key("usbPort");
		if (d.usb_port.empty())
			w.null();
		else
			w.value(d.usb_port);
		w.endObject();
	}
	w.endArray();
	return w.str();
}

std::string find_camera_microphone(const std::string &camera_id)
{
	/* libcamera names a UVC camera "<controller>-<port>:<interface>-<vid>:<pid>" */
	size_t dash = camera_id.rfind('-');
	if (dash == std::string::npos || dash == 0)
		return "";
	std::string usb_id = camera_id.substr(dash + 1);
	if (usb_id.size() != 9 || usb_id[4] != ':')
		return "";
	std::string port;
	size_t colon = camera_id.rfind(':', dash - 1);
	size_t port_dash = colon == std::string::npos ? std::string::npos : camera_id.rfind('-', colon);
	if (port_dash != std::string::npos)
		port = camera_id.substr(port_dash + 1, colon - port_dash - 1);

	std::string by_id;
	int same_id = 0;
	for (const AudioDevice &d : list_audio_devices()) {
		if (d.usb_id != usb_id)
			continue;
		if (!port.empty() && !d.usb_port.empty()) {
			if (d.usb_port == port)
				return d.device;
			continue; /* the same model on another port: another camera's */
		}
		by_id = d.device;
		same_id++;
	}
	/* where a port is unknown, by the model, and only when there is no doubt */
	return same_id == 1 ? by_id : "";
}

#ifdef PICAM_HAVE_AUDIO

bool audio_supported()
{
	return true;
}

std::vector<AudioDevice> list_audio_devices()
{
	std::vector<AudioDevice> result;
	int card = -1;
	while (snd_card_next(&card) == 0 && card >= 0) {
		char hw[32];
		snprintf(hw, sizeof(hw), "hw:%d", card);
		snd_ctl_t *ctl = nullptr;
		if (snd_ctl_open(&ctl, hw, 0) < 0)
			continue;
		snd_ctl_card_info_t *info;
		snd_ctl_card_info_alloca(&info);
		if (snd_ctl_card_info(ctl, info) < 0) {
			snd_ctl_close(ctl);
			continue;
		}
		int dev = -1;
		while (snd_ctl_pcm_next_device(ctl, &dev) == 0 && dev >= 0) {
			snd_pcm_info_t *pcm;
			snd_pcm_info_alloca(&pcm);
			snd_pcm_info_set_device(pcm, dev);
			snd_pcm_info_set_subdevice(pcm, 0);
			snd_pcm_info_set_stream(pcm, SND_PCM_STREAM_CAPTURE);
			if (snd_ctl_pcm_info(ctl, pcm) < 0)
				continue; /* playback only */
			AudioDevice d;
			d.card = snd_ctl_card_info_get_id(info);
			d.name = snd_ctl_card_info_get_name(info);
			d.device = "plughw:CARD=" + d.card + ",DEV=" + std::to_string(dev);
			char path[64];
			snprintf(path, sizeof(path), "/proc/asound/card%d/usbid", card);
			d.usb_id = read_line(path);
			if (!d.usb_id.empty())
				d.usb_port = usb_port_of_card(card);
			result.push_back(d);
		}
		snd_ctl_close(ctl);
	}
	return result;
}

struct AudioRecorder::Impl {
	snd_pcm_t *pcm = nullptr;
	OpusEncoder *encoder = nullptr;
	int channels = 1;
	int pre_skip = 0;
	PacketFn fn;
	FailureFn on_failure;
	std::thread thread;
	std::atomic<bool> stop{ false };
	RecordingClock clock; /* guarded by mutex */
	std::atomic<uint64_t> samples{ 0 };
	std::atomic<uint64_t> gaps{ 0 };
	mutable std::mutex mutex;
	std::string failure;

	/* Ends the sound track early; `notify` tells the owner about it. */
	void fail(const std::string &message, bool notify)
	{
		{
			std::lock_guard<std::mutex> lock(mutex);
			if (failure.empty())
				failure = message;
		}
		if (notify && on_failure)
			on_failure();
	}

	void release()
	{
		if (pcm) {
			snd_pcm_close(pcm);
			pcm = nullptr;
		}
		if (encoder) {
			opus_encoder_destroy(encoder);
			encoder = nullptr;
		}
	}

	void run();
};

void AudioRecorder::Impl::run()
{
	/* the sound track may differ this much from real time before it is corrected */
	const int64_t max_drift = kAudioRate / 10;
	/* sound kept from before the first video frame is known */
	const size_t pre_roll_frames = kAudioRate / 2;
	const size_t frame_values = static_cast<size_t>(kAudioFrame) * channels;
	std::vector<int16_t> chunk(frame_values);
	std::vector<int16_t> pre_roll;
	std::vector<int16_t> fifo;
	uint8_t packet[4000];
	bool synced = false;
	bool after_loss = false; /* the gap of an overrun is counted once */
	int64_t produced = 0;    /* samples put into the track, silence included */
	int64_t trim = 0;        /* samples still to leave out, the track is ahead */
	int idle_ms = 0;
	int64_t last_resume = -1;

	while (!stop) {
		/* never wait long, so that stop() is not held up by a silent device */
		int ready = snd_pcm_wait(pcm, 200);
		if (ready == 0) {
			idle_ms += 200;
			if (idle_ms >= 3000) {
				fail("the microphone delivers no sound", true);
				return;
			}
			continue;
		}
		snd_pcm_sframes_t n = ready < 0 ? ready : snd_pcm_readi(pcm, chunk.data(), kAudioFrame);
		if (n < 0) {
			/* overrun: the data in between is lost, time goes on */
			int ret = snd_pcm_recover(pcm, static_cast<int>(n), 1);
			if (ret < 0) {
				fail(std::string("reading the microphone failed: ") + snd_strerror(ret), true);
				return;
			}
			/* a stream that was stopped by the overrun must be started again */
			if (snd_pcm_state(pcm) == SND_PCM_STATE_PREPARED)
				snd_pcm_start(pcm);
			gaps++;
			after_loss = true;
			pre_roll.clear();
			continue;
		}
		idle_ms = 0;
		if (n == 0)
			continue;

		/* when the first sample of this chunk was recorded */
		snd_pcm_sframes_t delay = 0;
		if (snd_pcm_delay(pcm, &delay) < 0 || delay < 0)
			delay = 0;
		int64_t chunk_ns = boottime_ns() - (static_cast<int64_t>(n) + delay) * 1000000000LL / kAudioRate;

		RecordingClock timeline;
		{
			std::lock_guard<std::mutex> lock(mutex);
			timeline = clock;
		}
		if (timeline.paused()) {
			pre_roll.clear();
			continue; /* keep draining ALSA, without feeding Opus */
		}
		/* A queued chunk may straddle resume. Discard its paused prefix.
		 * Re-align to the adjusted video clock once, even for brief pauses
		 * that passed entirely between two reads. Keep partial Opus packets. */
		if (last_resume != timeline.resumed_at) {
			pre_roll.clear();
			trim = 0;
			synced = false;
			last_resume = timeline.resumed_at;
		}
		int64_t skipped = 0;
		if (chunk_ns < timeline.resumed_at) {
			skipped = ((timeline.resumed_at - chunk_ns) * kAudioRate + 999999999LL) / 1000000000LL;
			if (skipped >= n)
				continue;
			n -= skipped;
			chunk_ns += skipped * 1000000000LL / kAudioRate;
		}
		const int16_t *data = chunk.data() + skipped * channels;
		int64_t start = timeline.origin;
		if (start < 0) {
			/* the video has not begun: keep the most recent sound for its start */
			pre_roll.insert(pre_roll.end(), data, data + n * channels);
			size_t limit = pre_roll_frames * channels;
			if (pre_roll.size() > limit)
				pre_roll.erase(pre_roll.begin(), pre_roll.end() - limit);
			continue;
		}

		int64_t count = n;
		int64_t silence = 0;
		if (!synced) {
			/* the kept sound and this chunk are one span, ending now */
			int64_t kept = static_cast<int64_t>(pre_roll.size() / channels);
			pre_roll.insert(pre_roll.end(), data, data + n * channels);
			data = pre_roll.data();
			count = kept + n;
			int64_t span_ns = chunk_ns - kept * 1000000000LL / kAudioRate;
			/* its position on the time line of the video, in samples */
			int64_t position = (span_ns - start) / 1000 * kAudioRate / 1000000 - produced;
			if (position + count <= 0) {
				pre_roll.clear();
				continue; /* all of it is older than the first frame */
			}
			if (position < 0) {
				data += -position * channels;
				count += position;
			} else {
				silence = std::min<int64_t>(position, 2 * kAudioRate);
			}
			synced = true;
		} else {
			int64_t position = (chunk_ns - start) / 1000 * kAudioRate / 1000000;
			int64_t diff = position - produced;
			if (diff > max_drift) {
				/* behind real time: fill up with silence */
				silence = std::min<int64_t>(diff, 10 * kAudioRate);
				if (!after_loss)
					gaps++;
			} else if (diff < -max_drift && trim == 0) {
				/* ahead of real time: leave that much out */
				trim = -diff;
				gaps++;
			}
			if (trim > 0) {
				int64_t cut = std::min(trim, count);
				data += cut * channels;
				count -= cut;
				trim -= cut;
			}
		}
		after_loss = false;
		if (silence > 0) {
			fifo.insert(fifo.end(), static_cast<size_t>(silence) * channels, 0);
			produced += silence;
		}
		fifo.insert(fifo.end(), data, data + count * channels);
		produced += count;
		pre_roll.clear();

		size_t used = 0;
		while (fifo.size() - used >= frame_values) {
			opus_int32 len = opus_encode(encoder, fifo.data() + used, kAudioFrame, packet, sizeof(packet));
			if (len < 0) {
				fail(std::string("Opus encoding failed: ") + opus_strerror(len), true);
				return;
			}
			if (!fn(packet, static_cast<size_t>(len), kAudioFrame)) {
				/* the writer has reported this itself */
				fail("writing the sound track failed", false);
				return;
			}
			samples += kAudioFrame;
			used += frame_values;
		}
		fifo.erase(fifo.begin(), fifo.begin() + used);
	}
}

AudioRecorder::AudioRecorder() : impl_(std::make_unique<Impl>()) {}

AudioRecorder::~AudioRecorder()
{
	stop();
}

bool AudioRecorder::start(const AudioParams &params, PacketFn fn, FailureFn on_failure, std::string &error)
{
	Impl &d = *impl_;
	if (d.pcm) {
		error = "the sound recording is already running";
		return false;
	}
	d.channels = params.channels == 2 ? 2 : 1;

	/*
	 * Opened without blocking: a device that another program records from
	 * then fails at once, instead of making this call wait for it.
	 */
	int ret = snd_pcm_open(&d.pcm, params.device.c_str(), SND_PCM_STREAM_CAPTURE, SND_PCM_NONBLOCK);
	if (ret < 0) {
		d.pcm = nullptr;
		error = ret == -EBUSY ? "the microphone " + params.device + " is in use by another program"
				      : "cannot open the microphone " + params.device + ": " + snd_strerror(ret);
		return false;
	}
	snd_pcm_nonblock(d.pcm, 0);
	/*
	 * 16 bit, 48 kHz (converted by ALSA if needed), delivered every 20 ms.
	 * The buffer of half a second rides out a slow write to the SD card; it
	 * adds no delay, the time of every sample is taken from the fill level.
	 */
	snd_pcm_hw_params_t *hw;
	snd_pcm_hw_params_alloca(&hw);
	unsigned int rate = kAudioRate;
	unsigned int buffer_us = 500000;
	unsigned int period_us = 20000;
	ret = snd_pcm_hw_params_any(d.pcm, hw);
	if (ret >= 0)
		ret = snd_pcm_hw_params_set_rate_resample(d.pcm, hw, 1);
	if (ret >= 0)
		ret = snd_pcm_hw_params_set_access(d.pcm, hw, SND_PCM_ACCESS_RW_INTERLEAVED);
	if (ret >= 0)
		ret = snd_pcm_hw_params_set_format(d.pcm, hw, SND_PCM_FORMAT_S16_LE);
	if (ret >= 0)
		ret = snd_pcm_hw_params_set_channels(d.pcm, hw, d.channels);
	if (ret >= 0)
		ret = snd_pcm_hw_params_set_rate_near(d.pcm, hw, &rate, nullptr);
	if (ret >= 0 && rate != static_cast<unsigned int>(kAudioRate))
		ret = -EINVAL;
	if (ret >= 0)
		ret = snd_pcm_hw_params_set_buffer_time_near(d.pcm, hw, &buffer_us, nullptr);
	if (ret >= 0)
		ret = snd_pcm_hw_params_set_period_time_near(d.pcm, hw, &period_us, nullptr);
	if (ret >= 0)
		ret = snd_pcm_hw_params(d.pcm, hw);
	if (ret < 0) {
		error = "the microphone " + params.device + " does not record 48 kHz, 16 bit, " +
			std::to_string(d.channels) + " channel(s): " + snd_strerror(ret) +
			" (a plughw: device converts)";
		d.release();
		return false;
	}

	int opus_error = 0;
	d.encoder = opus_encoder_create(kAudioRate, d.channels, OPUS_APPLICATION_AUDIO, &opus_error);
	if (!d.encoder) {
		error = std::string("cannot create the Opus encoder: ") + opus_strerror(opus_error);
		d.release();
		return false;
	}
	int bitrate = params.bitrate > 0 ? params.bitrate : (d.channels == 2 ? 96000 : 64000);
	opus_encoder_ctl(d.encoder, OPUS_SET_BITRATE(bitrate));
	/* leaves the processor of a small Pi to the video */
	opus_encoder_ctl(d.encoder, OPUS_SET_COMPLEXITY(5));
	opus_int32 lookahead = 0;
	opus_encoder_ctl(d.encoder, OPUS_GET_LOOKAHEAD(&lookahead));
	d.pre_skip = lookahead;

	ret = snd_pcm_start(d.pcm);
	if (ret < 0) {
		error = std::string("cannot start the microphone: ") + snd_strerror(ret);
		d.release();
		return false;
	}

	d.fn = std::move(fn);
	d.on_failure = std::move(on_failure);
	d.stop = false;
	d.clock = {};
	d.samples = 0;
	d.gaps = 0;
	d.failure.clear();
	d.thread = std::thread([&d] { d.run(); });
	return true;
}

void AudioRecorder::setClock(const RecordingClock &clock)
{
	std::lock_guard<std::mutex> lock(impl_->mutex);
	impl_->clock = clock;
}

void AudioRecorder::stop()
{
	Impl &d = *impl_;
	d.stop = true;
	if (d.thread.joinable())
		d.thread.join();
	d.release();
}

int AudioRecorder::channels() const
{
	return impl_->channels;
}

int AudioRecorder::preSkip() const
{
	return impl_->pre_skip;
}

uint64_t AudioRecorder::samples() const
{
	return impl_->samples;
}

uint64_t AudioRecorder::gaps() const
{
	return impl_->gaps;
}

std::string AudioRecorder::failure() const
{
	std::lock_guard<std::mutex> lock(impl_->mutex);
	return impl_->failure;
}

#else /* !PICAM_HAVE_AUDIO */

bool audio_supported()
{
	return false;
}

std::vector<AudioDevice> list_audio_devices()
{
	return {};
}

struct AudioRecorder::Impl {
};

AudioRecorder::AudioRecorder() : impl_(std::make_unique<Impl>()) {}
AudioRecorder::~AudioRecorder() = default;

bool AudioRecorder::start(const AudioParams &, PacketFn, FailureFn, std::string &error)
{
	error = "libpicam was built without sound (needs libasound2-dev and libopus-dev)";
	return false;
}

void AudioRecorder::setClock(const RecordingClock &) {}
void AudioRecorder::stop() {}
int AudioRecorder::channels() const { return 0; }
int AudioRecorder::preSkip() const { return 0; }
uint64_t AudioRecorder::samples() const { return 0; }
uint64_t AudioRecorder::gaps() const { return 0; }
std::string AudioRecorder::failure() const { return ""; }

#endif

} /* namespace picam */
