/*
 * Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
 * source code is governed by a BSD-style license that can be found in the
 * LICENSE file.
 *
 * picam.h - C ABI of libpicam, a thin shim over libcamera for Dart FFI.
 *
 * Conventions
 *  - Every function returning int32_t returns PICAM_OK (0) or a negative
 *    PICAM_ERR_* code. A human readable message for the last failure is
 *    available from picam_last_error() / picam_global_last_error().
 *  - All structs use fixed width members only. Structs with a `struct_size`
 *    member must have it set to sizeof(the struct) by the caller.
 *  - All functions are thread safe. Calls on one handle are serialised.
 *  - Stale or closed handles are detected and rejected with
 *    PICAM_ERR_INVALID_ARG instead of crashing.
 */
#ifndef PICAM_H
#define PICAM_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(__GNUC__)
#define PICAM_API __attribute__((visibility("default")))
#else
#define PICAM_API
#endif

/* Bumped when bindings require new symbols or a layout/signature changes. */
#define PICAM_ABI_VERSION 3

typedef struct picam_handle picam_t;

/* ---- error codes -------------------------------------------------------- */
enum {
	PICAM_OK = 0,
	PICAM_ERR_INVALID_ARG = -1,
	PICAM_ERR_NO_CAMERA = -2,
	PICAM_ERR_BUSY = -3,
	PICAM_ERR_STATE = -4,
	PICAM_ERR_UNSUPPORTED = -5,
	PICAM_ERR_CONFIG = -6,
	PICAM_ERR_TIMEOUT = -7,
	PICAM_ERR_IO = -8,
	PICAM_ERR_ENCODER = -9,
	PICAM_ERR_NOMEM = -10,
	PICAM_ERR_LIBCAMERA = -11,
	PICAM_ERR_AGAIN = -12,
	PICAM_ERR_AUDIO = -13 /* event only: the microphone of a recording was lost */
};

/* ---- use cases ---------------------------------------------------------- */
enum {
	PICAM_USE_PREVIEW = 0, /* low latency frames for display            */
	PICAM_USE_VIDEO = 1,   /* H.264 recording, optional preview stream  */
	PICAM_USE_STILL = 2    /* best quality, full sensor resolution      */
};

/* ---- colour spaces reported by picam_configure() ------------------------ */
enum {
	PICAM_COLOUR_UNKNOWN = 0,
	PICAM_COLOUR_SYCC = 1,      /* BT.601 full range (JPEG)  */
	PICAM_COLOUR_SMPTE170M = 2, /* BT.601 limited range      */
	PICAM_COLOUR_REC709 = 3     /* BT.709 limited range      */
};

/* ---- events delivered to picam_event_cb --------------------------------- */
enum {
	PICAM_EVENT_FRAME = 1, /* a new preview frame is ready; arg = sequence */
	PICAM_EVENT_ERROR = 2  /* asynchronous failure; arg = PICAM_ERR_* code,
	                        * PICAM_ERR_NO_CAMERA when it was unplugged      */
};

/* ---- controls ----------------------------------------------------------- */
enum {
	PICAM_CTRL_BRIGHTNESS = 1,        /* 1 value, -1.0 .. 1.0, default 0      */
	PICAM_CTRL_CONTRAST = 2,          /* 1 value, 0.0 .. 32.0, default 1      */
	PICAM_CTRL_SATURATION = 3,        /* 1 value, 0.0 .. 32.0, 0 = greyscale  */
	PICAM_CTRL_SHARPNESS = 4,         /* 1 value, 0.0 .. 16.0, default 1      */
	PICAM_CTRL_EXPOSURE_TIME_US = 5,  /* 1 value, microseconds, 0 = auto      */
	PICAM_CTRL_ANALOGUE_GAIN = 6,     /* 1 value, 0 = auto                    */
	PICAM_CTRL_EXPOSURE_VALUE = 7,    /* 1 value, EV compensation in stops    */
	PICAM_CTRL_AE_ENABLE = 8,         /* 1 value, 0 / 1                       */
	PICAM_CTRL_AE_METERING_MODE = 9,  /* 1 value, 0 centre, 1 spot, 2 matrix  */
	PICAM_CTRL_AE_EXPOSURE_MODE = 10, /* 1 value, 0 normal, 1 short, 2 long   */
	PICAM_CTRL_AE_CONSTRAINT_MODE = 11, /* 1 value, 0 normal, 1 highlight, 2 shadows */
	PICAM_CTRL_AWB_ENABLE = 12,       /* 1 value, 0 / 1                       */
	PICAM_CTRL_AWB_MODE = 13,         /* 1 value, see libcamera AwbMode       */
	PICAM_CTRL_COLOUR_GAINS = 14,     /* 2 values, red and blue gain          */
	PICAM_CTRL_SCALER_CROP = 15,      /* 4 values, x, y, width, height in sensor
	                                   * pixels; 0,0 is the first active pixel */
	PICAM_CTRL_FRAME_RATE = 16,       /* 1 value, frames per second, 0 = auto */
	PICAM_CTRL_FRAME_DURATION_LIMITS = 17, /* 2 values, min and max microseconds */
	PICAM_CTRL_AF_MODE = 18,          /* 1 value, 0 manual, 1 auto, 2 continuous */
	PICAM_CTRL_LENS_POSITION = 19,    /* 1 value, dioptres                    */
	PICAM_CTRL_AF_TRIGGER = 20,       /* 1 value, 0 start, 1 cancel (not sticky) */
	PICAM_CTRL_ZOOM = 21,             /* 1 value >= 1, centre of the image;
	                                   * replaces PICAM_CTRL_SCALER_CROP       */
	PICAM_CTRL_AF_POINT = 22,          /* normalised x,y in the image, or one 0 to reset */
	PICAM_CTRL_ADAPTIVE_PREVIEW = 23 /* 1: allow half-size frames under consumer pressure, 0: fixed */
};

/* ---- global ------------------------------------------------------------- */

/* PICAM_ABI_VERSION the library was built with. */
PICAM_API int32_t picam_abi_version(void);
/* Version of libpicam, for example "0.5.1". */
PICAM_API const char *picam_version(void);
/* Version of the libcamera library in use. */
PICAM_API const char *picam_libcamera_version(void);
/*
 * libcamera's log level: 0 = errors only, 1 = warnings (default), 2 = info,
 * 3 = debug. Call it before any other function: libcamera has no way to
 * change all its log categories later, then only the main ones are changed.
 */
PICAM_API void picam_set_log_level(int32_t level);
/* Message of the last failed call without a handle, on the calling thread. */
PICAM_API const char *picam_global_last_error(void);
/* Number of cameras, or a negative error code. */
PICAM_API int32_t picam_camera_count(void);
/*
 * Describes camera `index` as a JSON document. With `with_modes` != 0 the
 * sensor modes are probed (the camera must not be in use by another
 * process). Release `*out_json` with picam_free().
 */
PICAM_API int32_t picam_camera_info_json(int32_t index, int32_t with_modes, char **out_json);
/*
 * Lists the microphones (ALSA capture devices) as a JSON array of objects
 * with `device` (the name for picam_video_opts_t.audio_device), `card`,
 * `name`, `usbId` and `usbPort`. Release `*out_json` with picam_free().
 * PICAM_ERR_UNSUPPORTED when the library was built without sound.
 */
PICAM_API int32_t picam_audio_devices_json(char **out_json);
/* Releases memory handed out by this library. */
PICAM_API void picam_free(void *p);
/*
 * Closes every open camera and stops the camera manager. All handles become
 * invalid. The library can be used again afterwards.
 */
PICAM_API void picam_shutdown(void);

/* ---- lifecycle ---------------------------------------------------------- */

PICAM_API int32_t picam_open(int32_t index, picam_t **out);
/*
 * Closes the camera. A recording in progress is finished first; if that
 * fails, its error is returned (message: picam_global_last_error()) and the
 * camera is closed all the same.
 */
PICAM_API int32_t picam_close(picam_t *h);
/* Message of the last failed call on `h`, valid until the next call on the
 * calling thread. */
PICAM_API const char *picam_last_error(picam_t *h);

typedef struct {
	uint32_t struct_size;
	int32_t use_case;          /* PICAM_USE_*                                 */
	uint32_t main_width;       /* 0 = default of the use case                 */
	uint32_t main_height;
	uint32_t preview_width;    /* 0 = no preview frames (PREVIEW: main size)  */
	uint32_t preview_height;
	uint32_t sensor_width;     /* 0 = choose the sensor mode automatically    */
	uint32_t sensor_height;
	uint32_t sensor_bit_depth; /* 0 = automatic                               */
	float fps;                 /* 0 = default (30 for preview/video)          */
	int32_t hflip;
	int32_t vflip;
	uint32_t buffer_count;     /* 0 = default                                 */
	/* filled in by picam_configure() */
	uint32_t out_main_stride;
	uint32_t out_main_frame_size;
	uint32_t out_colour_space; /* PICAM_COLOUR_*                              */
} picam_config_t;

/* Fills `cfg` with the defaults of `use_case`. */
PICAM_API void picam_config_default(picam_config_t *cfg, int32_t use_case);
/*
 * Applies a configuration. The camera must be stopped. Values libcamera had
 * to adjust (sizes) are written back to `cfg`.
 */
PICAM_API int32_t picam_configure(picam_t *h, picam_config_t *cfg);
PICAM_API int32_t picam_start(picam_t *h);
/* Stops the camera. An active recording is finished first. */
PICAM_API int32_t picam_stop(picam_t *h);
/* out: bit 0 = configured, bit 1 = running, bit 2 = recording,
 * bit 3 = recording paused, bit 4 = recording has encoded video. The state is
 * the one the last finished call left; this never waits for a running call. */
PICAM_API int32_t picam_get_state(picam_t *h, int32_t *out);

/* ---- controls and metadata ---------------------------------------------- */

/* Controls are sticky: they survive reconfiguration and mode switches. */
PICAM_API int32_t picam_set_control(picam_t *h, int32_t id, const double *values, int32_t count);
/* Last value set with picam_set_control(); *count is 0 when never set. */
PICAM_API int32_t picam_get_control(picam_t *h, int32_t id, double *values, int32_t capacity,
				    int32_t *count);

typedef struct {
	int64_t sensor_timestamp_ns;
	int64_t frame_duration_us;
	int32_t exposure_us;
	float analogue_gain;
	float digital_gain;
	float lux;
	float colour_gain_r;
	float colour_gain_b;
	int32_t colour_temperature;
	int32_t ae_state; /* -1 unknown, 0 idle, 1 searching, 2 converged */
	uint32_t sequence;
	uint32_t reserved;
} picam_metadata_t;

/* Metadata of the most recent frame; PICAM_ERR_AGAIN before the first one. */
PICAM_API int32_t picam_get_metadata(picam_t *h, picam_metadata_t *out);

/* ---- stills (blocking) --------------------------------------------------- */

typedef struct {
	uint32_t struct_size;
	uint32_t width;            /* 0 = full sensor resolution                  */
	uint32_t height;
	int32_t quality;           /* 1 .. 100, 0 = 93                            */
	int32_t settle_timeout_ms; /* max wait for auto exposure, 0 = 2000. The
	                            * time of a manual exposure comes on top, and
	                            * up to 4 s when the white balance returns
	                            * from manual gains to automatic              */
	int32_t restore;           /* != 0: return to the previous configuration  */
} picam_still_opts_t;

/*
 * Captures a JPEG. If the camera is not already running a matching still
 * configuration, it is switched to one, and switched back afterwards when
 * `restore` is set. During recording (also paused) a live frame is captured
 * at video resolution. Both dimensions must be zero or match the video.
 */
PICAM_API int32_t picam_capture_jpeg_file(picam_t *h, const char *path, const picam_still_opts_t *opts);
/* As above, into memory. Release `*data` with picam_free(). */
PICAM_API int32_t picam_capture_jpeg(picam_t *h, const picam_still_opts_t *opts, uint8_t **data,
				     uint32_t *size);

/* ---- video --------------------------------------------------------------- */

enum {
	PICAM_CONTAINER_AUTO = 0, /* by file extension: .mp4 / .m4v, else H.264 */
	PICAM_CONTAINER_H264 = 1, /* Annex-B elementary stream                  */
	PICAM_CONTAINER_MP4 = 2
};

enum {
	PICAM_ENCODER_AUTO = 0,     /* hardware when the system has it, else software */
	PICAM_ENCODER_HARDWARE = 1, /* bcm2835-codec (Raspberry Pi 4 and earlier)     */
	PICAM_ENCODER_SOFTWARE = 2  /* OpenH264, baseline profile                     */
};

typedef struct {
	uint32_t struct_size;
	int32_t container;      /* PICAM_CONTAINER_*                             */
	int32_t bitrate;        /* bits per second, 0 = chosen from resolution   */
	int32_t intra_period;   /* frames between key frames, 0 = one per second */
	int32_t profile;        /* 0 = high, 1 = main, 2 = baseline              */
	int32_t inline_headers; /* != 0: repeat SPS/PPS with every key frame     */
	int32_t audio;          /* != 0: record sound as Opus (MP4 only)         */
	int32_t audio_bitrate;  /* bits per second, 0 = 64000 (mono) or 96000
	                         * (stereo)                                      */
	int32_t audio_channels; /* 1 or 2, 0 = mono                              */
	char audio_device[128]; /* ALSA device, "" = the microphone built into
	                         * the camera (USB webcams)                      */
	int32_t encoder;        /* PICAM_ENCODER_*                               */
} picam_video_opts_t;

typedef struct {
	uint64_t frames;
	uint64_t bytes;
	uint64_t dropped;
	int64_t duration_us;
	int64_t audio_duration_us; /* length of the sound track, 0 without one;
	                            * shorter than the video if the microphone
	                            * was lost (PICAM_EVENT_ERROR, PICAM_ERR_AUDIO) */
	uint64_t audio_gaps;       /* times microphone data was lost or padded  */
	int32_t encoder;           /* PICAM_ENCODER_HARDWARE or _SOFTWARE       */
	int32_t reserved;
} picam_recording_stats_t;

/*
 * Starts recording the main stream. The camera must be running a
 * PICAM_USE_VIDEO configuration; the hardware encoder takes no more than
 * the picture area of 1920x1080. Without a hardware encoder (Raspberry Pi 5),
 * or for a larger video, the software encoder is used, if the library was
 * built with it. With `audio` set a
 * microphone is recorded into the same MP4 file; it stays in step with the
 * picture by the time stamps of both.
 */
PICAM_API int32_t picam_start_recording(picam_t *h, const char *path, const picam_video_opts_t *opts);
/* These keep the camera running. Paused time is omitted from both tracks. */
PICAM_API int32_t picam_pause_recording(picam_t *h);
PICAM_API int32_t picam_resume_recording(picam_t *h);
/* Blocking: flushes the encoder and finalises the file. `out` may be NULL. */
PICAM_API int32_t picam_stop_recording(picam_t *h, picam_recording_stats_t *out);

/* ---- preview frames ------------------------------------------------------ */

/* RGBA8888, tightly packed (stride == width * 4), alpha is always 0xFF. */
typedef struct {
	uint8_t *data;
	uint32_t width;
	uint32_t height;
	uint32_t stride;
	uint32_t size;
	uint64_t sequence;
	int64_t timestamp_ns;
	uint32_t dropped; /* frames replaced before anybody acquired them */
	uint32_t slot;    /* opaque, used by picam_frame_release()        */
} picam_frame_t;

/* May be invoked from any thread. Must not call back into the library. */
typedef void (*picam_event_cb)(int64_t user_data, int32_t event, int64_t arg);

/*
 * Installs (or with NULL removes) the event callback. PICAM_EVENT_FRAME is
 * coalesced: one event is sent, the next one only after
 * picam_frame_acquire() has been called. When this returns, no call to a
 * previously installed callback is in flight.
 */
/* Optional flutter-pi preview. 0 detach, 1 attach, 2 query,
 * 3 query submitted frame count, 4..7 set flags
 * (bit 0 also deliver RGBA, bit 1 freeze texture). id = -1 if unavailable. */
PICAM_API int32_t picam_preview_texture(picam_t *h, int32_t command, int64_t *id);

PICAM_API int32_t picam_set_event_callback(picam_t *h, picam_event_cb cb, int64_t user_data);
/* Non-blocking. PICAM_ERR_AGAIN when there is no new frame. */
PICAM_API int32_t picam_frame_acquire(picam_t *h, picam_frame_t *out);
/* Blocking variant, PICAM_ERR_TIMEOUT after `timeout_ms`. */
PICAM_API int32_t picam_frame_wait(picam_t *h, int32_t timeout_ms, picam_frame_t *out);
/* Every acquired frame must be released. The data pointer stays valid until
 * then, even across reconfiguration. */
PICAM_API int32_t picam_frame_release(picam_t *h, const picam_frame_t *frame);

#ifdef __cplusplus
}
#endif

#endif /* PICAM_H */
