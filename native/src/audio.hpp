/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * audio.hpp - microphones (ALSA) and Opus encoding for the sound track of a
 * recording. Without PICAM_HAVE_AUDIO everything here reports "unsupported".
 */
#pragma once

#include <cstdint>
#include <functional>
#include <memory>
#include <string>
#include <vector>

namespace picam {

/* Opus always works at 48 kHz; one packet holds 20 ms. */
constexpr int kAudioRate = 48000;
constexpr int kAudioFrame = 960;

struct AudioDevice {
	std::string device;   /* ALSA name, e.g. plughw:CARD=C270,DEV=0   */
	std::string card;     /* ALSA card id                             */
	std::string name;     /* human readable                           */
	std::string usb_id;   /* "046d:0825", empty if not a USB device   */
	std::string usb_port; /* "1.3", position on the USB bus           */
};

/* Whether the library was built with sound support. */
bool audio_supported();
/* Every ALSA device that can record. */
std::vector<AudioDevice> list_audio_devices();
std::string audio_devices_json();
/*
 * The microphone built into the USB camera with this libcamera id; an empty
 * string when it has none (or is not a USB camera).
 */
std::string find_camera_microphone(const std::string &camera_id);

/* CLOCK_BOOTTIME in nanoseconds, the clock of the audio time stamps. */
int64_t boottime_ns();
/*
 * Converts the time stamp of a camera frame (CLOCK_BOOTTIME or
 * CLOCK_MONOTONIC, depending on the camera) to CLOCK_BOOTTIME. Returns the
 * current time when the stamp fits neither clock.
 */
int64_t frame_time_to_boottime(int64_t timestamp_ns);

/* BOOTTIME clock shared by the two tracks. The session owns it and sends
 * snapshots to the audio thread on the first frame and at each transition.
 * Moving the origin on resume removes the pause without restarting codecs. */
struct RecordingClock {
	int64_t origin = -1;
	int64_t paused_at = -1;
	int64_t resumed_at = -1;

	bool paused() const { return paused_at >= 0; }

	void setPaused(bool pause, int64_t now)
	{
		if (pause == paused())
			return;
		if (pause) {
			paused_at = now;
		} else {
			if (origin >= 0)
				origin += now - paused_at;
			resumed_at = now;
			paused_at = -1;
		}
	}
};

struct AudioParams {
	std::string device;
	int channels = 0; /* 0 = mono      */
	int bitrate = 0;  /* 0 = default   */
};

/*
 * Reads a microphone and delivers Opus packets of kAudioFrame samples. The
 * device is opened by start(), but packets are only delivered once
 * setClock() has told when the first frame of the video was taken; the
 * sound track then begins at that moment, from sound kept in the meantime.
 */
class AudioRecorder
{
public:
	/* Called from the audio thread; returning false ends the recording. */
	using PacketFn = std::function<bool(const uint8_t *data, size_t size, uint32_t samples)>;
	using FailureFn = std::function<void()>;

	AudioRecorder();
	~AudioRecorder();

	/*
	 * `on_failure` is called once, from the audio thread, when the
	 * microphone stops delivering sound during the recording.
	 */
	bool start(const AudioParams &params, PacketFn fn, FailureFn on_failure, std::string &error);
	void setClock(const RecordingClock &clock);
	void stop();

	int channels() const;
	/* Samples a decoder has to discard at the start (Opus look-ahead). */
	int preSkip() const;
	uint64_t samples() const;
	/* Times the microphone data was lost or had to be padded. */
	uint64_t gaps() const;
	/* Not empty when the recording ended early. */
	std::string failure() const;

private:
	struct Impl;
	std::unique_ptr<Impl> impl_;
};

} /* namespace picam */
