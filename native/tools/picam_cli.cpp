/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * picam_cli.cpp - command line tool exercising the C ABI of libpicam.
 *
 *   picam_cli info
 *   picam_cli still  <file.jpg> [--size WxH] [--quality N]
 *   picam_cli frames [--size WxH] [--count N] [--dump file.ppm]
 *   picam_cli video  <file.h264|file.mp4> [--size WxH] [--duration S]
 *                    [--fps N] [--preview WxH] [--audio [--mic DEVICE]]
 *                    [--encoder hw|soft]
 *   picam_cli mics
 */
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <thread>

#include "picam.h"

namespace {

struct Args {
	std::string command;
	std::string path;
	uint32_t width = 0;
	uint32_t height = 0;
	uint32_t preview_width = 0;
	uint32_t preview_height = 0;
	int quality = 0;
	int count = 100;
	double duration = 3.0;
	double fps = 0;
	std::string dump;
	int camera = 0;
	bool hflip = false;
	bool vflip = false;
	bool audio = false;
	std::string mic;
	int encoder = PICAM_ENCODER_AUTO;
};

bool parse_size(const char *text, uint32_t *w, uint32_t *h)
{
	return sscanf(text, "%ux%u", w, h) == 2;
}

int usage()
{
	fprintf(stderr, "usage: picam_cli info\n"
			"       picam_cli still  <file.jpg> [--size WxH] [--quality N]\n"
			"       picam_cli frames [--size WxH] [--preview WxH] [--count N]\n"
			"                        [--dump file.ppm]\n"
			"       picam_cli video  <file.h264|file.mp4> [--size WxH] [--duration S]\n"
			"                        [--fps N] [--preview WxH] [--audio [--mic DEVICE]]\n"
			"                        [--encoder hw|soft]\n"
			"       picam_cli mics\n"
			"options for still, frames and video: --camera N (default 0), --hflip, --vflip\n"
			"--audio records sound into an .mp4, from the microphone of the camera or --mic\n");
	return 2;
}

int check(picam_t *h, int ret, const char *what)
{
	if (ret != PICAM_OK) {
		const char *message = h ? picam_last_error(h) : picam_global_last_error();
		fprintf(stderr, "%s failed (%d): %s\n", what, ret, message);
	}
	return ret;
}

double now_seconds()
{
	using namespace std::chrono;
	return duration<double>(steady_clock::now().time_since_epoch()).count();
}

int cmd_info()
{
	printf("libpicam %s (ABI %d), libcamera %s\n", picam_version(), picam_abi_version(),
	       picam_libcamera_version());
	int count = picam_camera_count();
	if (count < 0)
		return check(nullptr, count, "picam_camera_count");
	printf("%d camera(s)\n", count);
	for (int i = 0; i < count; i++) {
		char *json = nullptr;
		if (check(nullptr, picam_camera_info_json(i, 1, &json), "picam_camera_info_json"))
			return 1;
		printf("%s\n", json);
		picam_free(json);
	}
	return 0;
}

int cmd_mics()
{
	char *json = nullptr;
	if (check(nullptr, picam_audio_devices_json(&json), "picam_audio_devices_json"))
		return 1;
	printf("%s\n", json);
	picam_free(json);
	return 0;
}

int cmd_still(const Args &a)
{
	picam_t *h = nullptr;
	if (check(nullptr, picam_open(a.camera, &h), "picam_open"))
		return 1;
	picam_still_opts_t opts = {};
	opts.struct_size = sizeof(opts);
	opts.width = a.width;
	opts.height = a.height;
	opts.quality = a.quality;
	double t0 = now_seconds();
	int ret = check(h, picam_capture_jpeg_file(h, a.path.c_str(), &opts), "picam_capture_jpeg_file");
	if (ret == PICAM_OK) {
		picam_metadata_t md = {};
		picam_get_metadata(h, &md);
		printf("wrote %s in %.2f s (exposure %d us, gain %.2f, ae_state %d)\n", a.path.c_str(),
		       now_seconds() - t0, md.exposure_us, md.analogue_gain, md.ae_state);
	}
	picam_close(h);
	return ret == PICAM_OK ? 0 : 1;
}

int cmd_frames(const Args &a)
{
	picam_t *h = nullptr;
	if (check(nullptr, picam_open(a.camera, &h), "picam_open"))
		return 1;
	picam_config_t cfg;
	picam_config_default(&cfg, PICAM_USE_PREVIEW);
	if (a.width) {
		cfg.main_width = a.width;
		cfg.main_height = a.height;
	}
	cfg.preview_width = a.preview_width;
	cfg.preview_height = a.preview_height;
	if (a.fps > 0)
		cfg.fps = static_cast<float>(a.fps);
	cfg.hflip = a.hflip;
	cfg.vflip = a.vflip;
	if (check(h, picam_configure(h, &cfg), "picam_configure") || check(h, picam_start(h), "picam_start")) {
		picam_close(h);
		return 1;
	}
	printf("main %ux%u, preview %ux%u, colour space %u\n", cfg.main_width, cfg.main_height, cfg.preview_width,
	       cfg.preview_height, cfg.out_colour_space);

	int got = 0;
	uint32_t dropped = 0;
	double t0 = 0;
	int result = 0;
	while (got < a.count) {
		picam_frame_t frame = {};
		int ret = picam_frame_wait(h, 2000, &frame);
		if (ret != PICAM_OK) {
			check(h, ret, "picam_frame_wait");
			result = 1;
			break;
		}
		if (got == 0)
			t0 = now_seconds();
		got++;
		dropped += frame.dropped;
		if (got == a.count && !a.dump.empty()) {
			FILE *f = fopen(a.dump.c_str(), "wb");
			if (f) {
				fprintf(f, "P6\n%u %u\n255\n", frame.width, frame.height);
				for (uint32_t i = 0; i < frame.width * frame.height; i++)
					fwrite(frame.data + 4 * i, 1, 3, f);
				fclose(f);
				printf("wrote %s\n", a.dump.c_str());
			}
		}
		if (got == a.count)
			printf("last frame: %ux%u stride %u seq %llu alpha 0x%02X\n", frame.width, frame.height,
			       frame.stride, static_cast<unsigned long long>(frame.sequence), frame.data[3]);
		picam_frame_release(h, &frame);
	}
	double elapsed = now_seconds() - t0;
	if (got > 1)
		printf("%d frames in %.2f s = %.1f fps, %u dropped\n", got, elapsed, (got - 1) / elapsed, dropped);
	picam_stop(h);
	picam_close(h);
	return result;
}

int cmd_video(const Args &a)
{
	picam_t *h = nullptr;
	if (check(nullptr, picam_open(a.camera, &h), "picam_open"))
		return 1;
	picam_config_t cfg;
	picam_config_default(&cfg, PICAM_USE_VIDEO);
	if (a.width) {
		cfg.main_width = a.width;
		cfg.main_height = a.height;
	}
	cfg.preview_width = a.preview_width;
	cfg.preview_height = a.preview_height;
	if (a.fps > 0)
		cfg.fps = static_cast<float>(a.fps);
	cfg.hflip = a.hflip;
	cfg.vflip = a.vflip;
	if (check(h, picam_configure(h, &cfg), "picam_configure") || check(h, picam_start(h), "picam_start")) {
		picam_close(h);
		return 1;
	}
	printf("video %ux%u stride %u, preview %ux%u, colour space %u\n", cfg.main_width, cfg.main_height,
	       cfg.out_main_stride, cfg.preview_width, cfg.preview_height, cfg.out_colour_space);

	picam_video_opts_t opts = {};
	opts.struct_size = sizeof(opts);
	opts.encoder = a.encoder;
	if (a.audio || !a.mic.empty()) {
		opts.audio = 1;
		snprintf(opts.audio_device, sizeof(opts.audio_device), "%s", a.mic.c_str());
	}
	if (check(h, picam_start_recording(h, a.path.c_str(), &opts), "picam_start_recording")) {
		picam_close(h);
		return 1;
	}

	/* consume preview frames while recording, as a display would */
	double end = now_seconds() + a.duration;
	int preview_frames = 0;
	while (now_seconds() < end) {
		if (cfg.preview_width) {
			picam_frame_t frame = {};
			if (picam_frame_wait(h, 200, &frame) == PICAM_OK) {
				preview_frames++;
				picam_frame_release(h, &frame);
			}
		} else {
			std::this_thread::sleep_for(std::chrono::milliseconds(50));
		}
	}

	picam_recording_stats_t stats = {};
	int ret = check(h, picam_stop_recording(h, &stats), "picam_stop_recording");
	printf("%s encoder: recorded %llu frames, %llu bytes, %llu dropped, %.2f s (%.1f fps), %d preview frames\n",
	       stats.encoder == PICAM_ENCODER_SOFTWARE ? "software" : "hardware",
	       static_cast<unsigned long long>(stats.frames), static_cast<unsigned long long>(stats.bytes),
	       static_cast<unsigned long long>(stats.dropped), stats.duration_us / 1e6,
	       stats.duration_us > 0 ? (stats.frames - 1) / (stats.duration_us / 1e6) : 0.0, preview_frames);
	if (opts.audio)
		printf("sound %.2f s, %llu gap(s)\n", stats.audio_duration_us / 1e6,
		       static_cast<unsigned long long>(stats.audio_gaps));
	picam_stop(h);
	picam_close(h);
	return ret == PICAM_OK ? 0 : 1;
}

} /* namespace */

int main(int argc, char **argv)
{
	if (argc < 2)
		return usage();
	Args a;
	a.command = argv[1];
	for (int i = 2; i < argc; i++) {
		std::string arg = argv[i];
		bool has_value = i + 1 < argc;
		if (arg == "--size" && has_value) {
			if (!parse_size(argv[++i], &a.width, &a.height))
				return usage();
		} else if (arg == "--preview" && has_value) {
			if (!parse_size(argv[++i], &a.preview_width, &a.preview_height))
				return usage();
		} else if (arg == "--quality" && has_value) {
			a.quality = atoi(argv[++i]);
		} else if (arg == "--count" && has_value) {
			a.count = atoi(argv[++i]);
		} else if (arg == "--duration" && has_value) {
			a.duration = atof(argv[++i]);
		} else if (arg == "--fps" && has_value) {
			a.fps = atof(argv[++i]);
		} else if (arg == "--dump" && has_value) {
			a.dump = argv[++i];
		} else if (arg == "--camera" && has_value) {
			a.camera = atoi(argv[++i]);
		} else if (arg == "--encoder" && has_value) {
			std::string value = argv[++i];
			if (value == "hw")
				a.encoder = PICAM_ENCODER_HARDWARE;
			else if (value == "soft")
				a.encoder = PICAM_ENCODER_SOFTWARE;
			else
				return usage();
		} else if (arg == "--audio") {
			a.audio = true;
		} else if (arg == "--mic" && has_value) {
			a.mic = argv[++i];
		} else if (arg == "--hflip") {
			a.hflip = true;
		} else if (arg == "--vflip") {
			a.vflip = true;
		} else if (arg.rfind("--", 0) == 0) {
			return usage();
		} else {
			a.path = arg;
		}
	}

	int result;
	if (a.command == "info")
		result = cmd_info();
	else if (a.command == "mics")
		result = cmd_mics();
	else if (a.command == "still" && !a.path.empty())
		result = cmd_still(a);
	else if (a.command == "frames")
		result = cmd_frames(a);
	else if (a.command == "video" && !a.path.empty())
		result = cmd_video(a);
	else
		return usage();
	picam_shutdown();
	return result;
}
