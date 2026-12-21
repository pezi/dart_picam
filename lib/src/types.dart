// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// Value types of the camera API.

/// An image size in pixels.
///
/// Not called `Size` to avoid a clash with `dart:ui` in Flutter apps.
class Resolution {
  /// Creates a size of [width] x [height] pixels.
  const Resolution(this.width, this.height);

  /// 640 x 480
  static const Resolution vga = Resolution(640, 480);

  /// 1280 x 720
  static const Resolution hd = Resolution(1280, 720);

  /// 1920 x 1080
  static const Resolution fullHd = Resolution(1920, 1080);

  /// Width in pixels.
  final int width;

  /// Height in pixels.
  final int height;

  /// Width divided by height.
  double get aspectRatio => height == 0 ? 0 : width / height;

  @override
  bool operator ==(Object other) =>
      other is Resolution && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(width, height);

  @override
  String toString() => '${width}x$height';
}

/// What a camera configuration is optimised for.
enum CameraUseCase {
  /// Low latency frames for a display.
  preview,

  /// H.264 recording, optionally with a smaller preview stream.
  video,

  /// Best image quality at full sensor resolution.
  still,
}

/// The colour encoding of the camera streams.
enum ColourSpace {
  /// Not reported by the camera.
  unknown,

  /// BT.601 full range, as used by JPEG.
  sycc,

  /// BT.601 limited range (standard definition video).
  smpte170m,

  /// BT.709 limited range (high definition video).
  rec709,
}

/// White balance presets, see libcamera `AwbMode`.
enum WhiteBalance {
  auto,
  incandescent,
  tungsten,
  fluorescent,
  indoor,
  daylight,
  cloudy,
}

/// How the auto exposure measures the scene.
enum MeteringMode { centreWeighted, spot, matrix }

/// Auto exposure preference between shutter time and gain.
enum ExposureMode { normal, short, long }

/// State of the auto exposure algorithm.
enum AutoExposureState { unknown, idle, searching, converged }

/// File format of a recording.
enum VideoContainer {
  /// By file extension: `.mp4`, `.m4v` and `.mov` are MP4, anything else is
  /// a raw H.264 stream.
  auto,

  /// Raw H.264 elementary stream (Annex-B). Remains usable when the program
  /// is killed while recording.
  h264,

  /// MP4. Only playable after the recording was stopped properly.
  mp4,
}

/// H.264 profile of a recording. The software encoder always produces
/// [baseline].
enum H264Profile { high, main, baseline }

/// Which H.264 encoder records a video.
enum VideoEncoder {
  /// The hardware encoder where the system has one, otherwise the software
  /// encoder. Also the software encoder for a video larger than 1920x1080.
  auto,

  /// The hardware encoder of the Raspberry Pi 4 and earlier models. Uses
  /// almost no processor time; at most 1920x1080.
  hardware,

  /// The software encoder (OpenH264), the only one on a Raspberry Pi 5.
  /// Needs a `libpicam.so` built with `libopenh264-dev`. It uses several
  /// processor cores; frames it cannot keep up with are dropped and counted
  /// in [RecordingStats.dropped].
  software,
}

/// How much libcamera writes to stderr.
enum PicamLogLevel { error, warning, info, debug }

/// A camera configuration.
class CameraConfig {
  /// Creates a configuration; `null` and `0` select defaults.
  const CameraConfig({
    this.useCase = CameraUseCase.preview,
    this.size,
    this.previewSize,
    this.sensorMode,
    this.fps,
    this.hflip = false,
    this.vflip = false,
    this.bufferCount = 0,
    this.stride = 0,
    this.colourSpace = ColourSpace.unknown,
  });

  /// Frames for a display, by default 640 x 480 at 30 fps.
  const CameraConfig.preview({Resolution size = Resolution.vga, double? fps})
      : this(useCase: CameraUseCase.preview, size: size, fps: fps);

  /// Recording, by default 1280 x 720 at 30 fps. With [previewSize] a second,
  /// smaller stream feeds [PiCamera.frames] while recording.
  const CameraConfig.video(
      {Resolution size = Resolution.hd, Resolution? previewSize, double? fps})
      : this(
            useCase: CameraUseCase.video,
            size: size,
            previewSize: previewSize,
            fps: fps);

  /// Stills, by default at the full resolution of the sensor.
  const CameraConfig.still({Resolution? size})
      : this(useCase: CameraUseCase.still, size: size);

  /// What the configuration is optimised for.
  final CameraUseCase useCase;

  /// Size of the main stream (photos, video). `null` is the default of the
  /// [useCase].
  final Resolution? size;

  /// Configured size for [PiCamera.frames]. With [PiCamera.adaptivePreview]
  /// the delivered dimensions may be halved. `null` means no
  /// frames, except for [CameraUseCase.preview] where it is [size]. Must not
  /// be larger than [size].
  final Resolution? previewSize;

  /// Forces a sensor mode, one of [CameraInfo.modes]. `null` lets libcamera
  /// choose.
  final SensorModeSelection? sensorMode;

  /// Frames per second, `null` for the default (30 for preview and video).
  final double? fps;

  /// Mirrors the image horizontally.
  final bool hflip;

  /// Mirrors the image vertically.
  final bool vflip;

  /// Number of frame buffers, 0 for the default.
  final int bufferCount;

  /// Bytes per line of the main stream. Set on [PiCamera.activeConfig] only.
  final int stride;

  /// Colour space of the streams. Set on [PiCamera.activeConfig] only.
  final ColourSpace colourSpace;

  /// A copy with some values replaced.
  CameraConfig copyWith({
    CameraUseCase? useCase,
    Resolution? size,
    Resolution? previewSize,
    double? fps,
    bool? hflip,
    bool? vflip,
  }) =>
      CameraConfig(
        useCase: useCase ?? this.useCase,
        size: size ?? this.size,
        previewSize: previewSize ?? this.previewSize,
        sensorMode: sensorMode,
        fps: fps ?? this.fps,
        hflip: hflip ?? this.hflip,
        vflip: vflip ?? this.vflip,
        bufferCount: bufferCount,
      );

  @override
  String toString() =>
      'CameraConfig(${useCase.name}, size: $size, previewSize: $previewSize, '
      'fps: $fps, hflip: $hflip, vflip: $vflip)';
}

/// Selects a sensor readout mode by its size and bit depth.
class SensorModeSelection {
  /// Selects the mode with output [size]; [bitDepth] 0 picks it automatically.
  const SensorModeSelection(this.size, {this.bitDepth = 0});

  /// Output size of the sensor mode.
  final Resolution size;

  /// Bits per pixel of the raw data, 0 for automatic.
  final int bitDepth;
}

/// A microphone, as listed by [Picam.microphones].
class Microphone {
  /// Creates a microphone description.
  const Microphone({
    required this.device,
    required this.card,
    required this.name,
    this.usbId,
    this.usbPort,
  });

  /// Creates a description from the JSON of the native library.
  factory Microphone.fromJson(Map<String, dynamic> json) => Microphone(
        device: json['device'] as String,
        card: json['card'] as String? ?? '',
        name: json['name'] as String? ?? '',
        usbId: json['usbId'] as String?,
        usbPort: json['usbPort'] as String?,
      );

  /// The ALSA device name for [AudioOptions.device], e.g.
  /// `plughw:CARD=C270,DEV=0`.
  final String device;

  /// ALSA's short name of the sound card.
  final String card;

  /// Readable name of the sound card.
  final String name;

  /// Vendor and product of a USB device, e.g. `046d:0825`; `null` for
  /// other microphones.
  final String? usbId;

  /// Where a USB device is plugged in, e.g. `1.3`.
  final String? usbPort;

  @override
  String toString() => '$name ($device)';
}

/// The sound track of a recording, see [VideoOptions.audio].
class AudioOptions {
  /// Records sound; without [device] from the microphone built into the
  /// camera.
  const AudioOptions({this.device, this.bitrate = 0, this.stereo = false});

  /// The microphone: [Microphone.device] of one of [Picam.microphones].
  /// `null` selects the microphone built into the camera
  /// ([CameraInfo.microphone]); recording fails when it has none, as with
  /// the Pi cameras.
  final String? device;

  /// Bits per second of the Opus stream, 0 for the default (64000, stereo
  /// 96000).
  final int bitrate;

  /// Two channels instead of one. Webcam microphones are mono.
  final bool stereo;
}

/// Options of a recording.
class VideoOptions {
  /// Creates recording options; `0` selects defaults.
  const VideoOptions({
    this.container = VideoContainer.auto,
    this.bitrate = 0,
    this.intraPeriod = 0,
    this.profile = H264Profile.high,
    this.inlineHeaders = false,
    this.audio,
    this.encoder = VideoEncoder.auto,
  });

  /// File format.
  final VideoContainer container;

  /// Bits per second, 0 to choose it from the resolution.
  final int bitrate;

  /// Frames between two key frames, 0 for one key frame per second.
  final int intraPeriod;

  /// H.264 profile.
  final H264Profile profile;

  /// Repeats the stream headers with every key frame, which lets a raw
  /// H.264 stream be played from the middle.
  final bool inlineHeaders;

  /// Records sound with the video, as an Opus track in the MP4 file. `null`
  /// (the default) records no sound. Not possible with a raw H.264 stream.
  final AudioOptions? audio;

  /// The H.264 encoder to use.
  final VideoEncoder encoder;
}

/// Result of a finished recording.
class RecordingStats {
  /// Creates a result.
  const RecordingStats({
    required this.path,
    required this.frames,
    required this.bytes,
    required this.dropped,
    required this.duration,
    this.audioDuration = Duration.zero,
    this.audioGaps = 0,
    this.encoder = VideoEncoder.hardware,
  });

  /// The file that was written.
  final String path;

  /// Encoded frames.
  final int frames;

  /// Size of the file.
  final int bytes;

  /// Frames skipped because the encoder could not keep up.
  final int dropped;

  /// Time between the first and the last frame.
  final Duration duration;

  /// Length of the sound track; zero without one. Shorter than [duration]
  /// when the microphone was lost during the recording, which
  /// [PiCamera.errors] reports with [PicamErrorCode.audio].
  final Duration audioDuration;

  /// How often sound was lost or had to be padded with silence to stay in
  /// step with the picture. 0 for a clean recording.
  final int audioGaps;

  /// The encoder that was used: [VideoEncoder.hardware] or
  /// [VideoEncoder.software].
  final VideoEncoder encoder;

  /// Average frames per second.
  double get fps => duration.inMicroseconds > 0 && frames > 1
      ? (frames - 1) * 1e6 / duration.inMicroseconds
      : 0;

  @override
  String toString() =>
      'RecordingStats($path, $frames frames, $bytes bytes, $dropped dropped, '
      '${(duration.inMilliseconds / 1000).toStringAsFixed(2)} s, '
      '${encoder.name} encoder$_sound)';

  String get _sound => audioDuration > Duration.zero
      ? ', sound ${(audioDuration.inMilliseconds / 1000).toStringAsFixed(2)} s'
      : '';
}

/// What the camera reported for the most recent frame.
class FrameMetadata {
  /// Creates metadata.
  const FrameMetadata({
    required this.sequence,
    required this.sensorTimestamp,
    required this.frameDuration,
    required this.exposureTime,
    required this.analogueGain,
    required this.digitalGain,
    required this.lux,
    required this.colourGainRed,
    required this.colourGainBlue,
    required this.colourTemperature,
    required this.autoExposureState,
  });

  /// Frame counter of the sensor.
  final int sequence;

  /// When the frame was exposed, on the system's monotonic clock.
  final Duration sensorTimestamp;

  /// Time between this frame and the next.
  final Duration frameDuration;

  /// Shutter time.
  final Duration exposureTime;

  /// Gain applied by the sensor.
  final double analogueGain;

  /// Gain applied by the image processor.
  final double digitalGain;

  /// Estimated scene brightness.
  final double lux;

  /// White balance gain of the red channel.
  final double colourGainRed;

  /// White balance gain of the blue channel.
  final double colourGainBlue;

  /// Estimated colour temperature in Kelvin.
  final int colourTemperature;

  /// Whether the auto exposure has settled.
  final AutoExposureState autoExposureState;

  /// Current frame rate, derived from [frameDuration].
  double get fps =>
      frameDuration.inMicroseconds > 0 ? 1e6 / frameDuration.inMicroseconds : 0;

  @override
  String toString() =>
      'FrameMetadata(#$sequence, exposure ${exposureTime.inMicroseconds} us, '
      'gain ${analogueGain.toStringAsFixed(2)}, lux ${lux.toStringAsFixed(0)}, '
      '${colourTemperature}K, AE ${autoExposureState.name})';
}
