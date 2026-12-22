// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// The camera API.

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' show Rectangle;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import 'bindings.dart';
import 'camera_info.dart';
import 'exceptions.dart';
import 'frame.dart';
import 'library.dart';
import 'types.dart';

// PICAM_CTRL_* of native/include/picam.h
const int _ctrlBrightness = 1;
const int _ctrlContrast = 2;
const int _ctrlSaturation = 3;
const int _ctrlSharpness = 4;
const int _ctrlExposureTimeUs = 5;
const int _ctrlAnalogueGain = 6;
const int _ctrlExposureValue = 7;
const int _ctrlAeMeteringMode = 9;
const int _ctrlAeExposureMode = 10;
const int _ctrlAwbEnable = 12;
const int _ctrlAwbMode = 13;
const int _ctrlColourGains = 14;
const int _ctrlScalerCrop = 15;
const int _ctrlFrameRate = 16;
const int _ctrlAfMode = 18;
const int _ctrlLensPosition = 19;
const int _ctrlAfTrigger = 20;
const int _ctrlZoom = 21;
const int _ctrlAfPoint = 22;
const int _ctrlAdaptivePreview = 23;

// ---------------------------------------------------------------------------
// Blocking native calls run in a short lived helper isolate, so the calling
// isolate (the UI isolate in a Flutter app) never waits for the camera. The
// native library is thread safe and a camera handle is valid in every
// isolate of the process. Requests and responses contain plain values only.
// ---------------------------------------------------------------------------

enum _Op {
  open,
  configure,
  start,
  stop,
  captureFile,
  captureBytes,
  startRecording,
  pauseRecording,
  resumeRecording,
  stopRecording,
  close,
}

class _Request {
  _Request(this.libraryPath, this.handle, this.op);

  final String libraryPath;
  final int handle;
  final _Op op;

  int index = 0;
  String path = '';

  // configure
  int useCase = 0;
  int mainWidth = 0;
  int mainHeight = 0;
  int previewWidth = 0;
  int previewHeight = 0;
  int sensorWidth = 0;
  int sensorHeight = 0;
  int sensorBitDepth = 0;
  double fps = 0;
  bool hflip = false;
  bool vflip = false;
  int bufferCount = 0;

  // still
  int width = 0;
  int height = 0;
  int quality = 0;
  int settleTimeoutMs = 0;
  bool restore = true;

  // video
  int container = 0;
  int bitrate = 0;
  int intraPeriod = 0;
  int profile = 0;
  bool inlineHeaders = false;
  bool audio = false;
  String audioDevice = '';
  int audioBitrate = 0;
  int audioChannels = 0;
  int encoder = 0;
}

class _Response {
  int code = picamOk;
  String error = '';

  // open
  int handle = 0;
  String infoJson = '';

  // configure
  int mainWidth = 0;
  int mainHeight = 0;
  int previewWidth = 0;
  int previewHeight = 0;
  int stride = 0;
  int colourSpace = 0;

  // captureBytes
  int dataAddress = 0;
  int dataSize = 0;

  // stopRecording
  int frames = 0;
  int bytes = 0;
  int dropped = 0;
  int durationUs = 0;
  int audioDurationUs = 0;
  int audioGaps = 0;
  int encoder = 0;
}

_Response _execute(_Request r) {
  final b = bindingsFor(r.libraryPath);
  final h = Pointer<PicamHandle>.fromAddress(r.handle);
  final response = _Response();
  switch (r.op) {
    case _Op.open:
      final out = calloc<Pointer<PicamHandle>>();
      try {
        response.code = b.open(r.index, out);
        response.handle = out.value.address;
      } finally {
        calloc.free(out);
      }
      if (response.code == picamOk) {
        // read here too: it asks the system for encoders and microphones
        final json = calloc<Pointer<Utf8>>();
        try {
          response.code = b.cameraInfoJson(r.index, 1, json);
          if (response.code == picamOk) {
            response.infoJson = json.value.toDartString();
            b.free(json.value.cast());
          }
        } finally {
          calloc.free(json);
        }
      }
      if (response.code != picamOk) {
        response.error = b.globalLastError().toDartString();
        if (response.handle != 0) {
          // without its description the camera must not stay in use
          b.close(Pointer<PicamHandle>.fromAddress(response.handle));
        }
      }
      return response;
    case _Op.configure:
      final cfg = calloc<PicamConfig>();
      try {
        cfg.ref
          ..structSize = sizeOf<PicamConfig>()
          ..useCase = r.useCase
          ..mainWidth = r.mainWidth
          ..mainHeight = r.mainHeight
          ..previewWidth = r.previewWidth
          ..previewHeight = r.previewHeight
          ..sensorWidth = r.sensorWidth
          ..sensorHeight = r.sensorHeight
          ..sensorBitDepth = r.sensorBitDepth
          ..fps = r.fps
          ..hflip = r.hflip ? 1 : 0
          ..vflip = r.vflip ? 1 : 0
          ..bufferCount = r.bufferCount;
        response.code = b.configure(h, cfg);
        response
          ..mainWidth = cfg.ref.mainWidth
          ..mainHeight = cfg.ref.mainHeight
          ..previewWidth = cfg.ref.previewWidth
          ..previewHeight = cfg.ref.previewHeight
          ..stride = cfg.ref.outMainStride
          ..colourSpace = cfg.ref.outColourSpace;
      } finally {
        calloc.free(cfg);
      }
    case _Op.start:
      response.code = b.start(h);
    case _Op.stop:
      response.code = b.stop(h);
    case _Op.captureFile:
    case _Op.captureBytes:
      final opts = calloc<PicamStillOpts>();
      final path = r.path.toNativeUtf8();
      final data = calloc<Pointer<Uint8>>();
      final size = calloc<Uint32>();
      try {
        opts.ref
          ..structSize = sizeOf<PicamStillOpts>()
          ..width = r.width
          ..height = r.height
          ..quality = r.quality
          ..settleTimeoutMs = r.settleTimeoutMs
          ..restore = r.restore ? 1 : 0;
        if (r.op == _Op.captureFile) {
          response.code = b.captureJpegFile(h, path, opts);
        } else {
          response.code = b.captureJpeg(h, opts, data, size);
          response
            ..dataAddress = data.value.address
            ..dataSize = size.value;
        }
      } finally {
        calloc.free(opts);
        calloc.free(path);
        calloc.free(data);
        calloc.free(size);
      }
    case _Op.startRecording:
      final opts = calloc<PicamVideoOpts>();
      final path = r.path.toNativeUtf8();
      try {
        opts.ref
          ..structSize = sizeOf<PicamVideoOpts>()
          ..container = r.container
          ..bitrate = r.bitrate
          ..intraPeriod = r.intraPeriod
          ..profile = r.profile
          ..inlineHeaders = r.inlineHeaders ? 1 : 0
          ..audio = r.audio ? 1 : 0
          ..audioBitrate = r.audioBitrate
          ..audioChannels = r.audioChannels
          ..encoder = r.encoder;
        // calloc zeroed the struct, so the name ends with a 0
        final device = utf8.encode(r.audioDevice);
        for (var i = 0; i < device.length; i++) {
          opts.ref.audioDevice[i] = device[i];
        }
        response.code = b.startRecording(h, path, opts);
      } finally {
        calloc.free(opts);
        calloc.free(path);
      }
    case _Op.pauseRecording:
      response.code = b.pauseRecording(h);
    case _Op.resumeRecording:
      response.code = b.resumeRecording(h);
    case _Op.stopRecording:
      final stats = calloc<PicamRecordingStats>();
      try {
        response.code = b.stopRecording(h, stats);
        response
          ..frames = stats.ref.frames
          ..bytes = stats.ref.bytes
          ..dropped = stats.ref.dropped
          ..durationUs = stats.ref.durationUs
          ..audioDurationUs = stats.ref.audioDurationUs
          ..audioGaps = stats.ref.audioGaps
          ..encoder = stats.ref.encoder;
      } finally {
        calloc.free(stats);
      }
    case _Op.close:
      response.code = b.close(h);
  }
  if (response.code != picamOk) {
    response.error = b.lastError(h).toDartString();
  }
  return response;
}

/// Runs [request] in a helper isolate and throws if it failed.
Future<_Response> _run(_Request request) async {
  final response = await Isolate.run(() => _execute(request));
  if (response.code != picamOk) {
    throw PicamException(
        PicamErrorCode.fromValue(response.code),
        response.error.isEmpty
            ? 'native error ${response.code}'
            : response.error);
  }
  return response;
}

/// Focus behaviour of cameras with a lens motor.
enum AutofocusMode { manual, auto, continuous }

/// A Raspberry Pi camera.
///
/// ```dart
/// final camera = PiCamera.open();
/// await camera.takePhoto('photo.jpg');
/// await camera.recordVideo('video.mp4', duration: Duration(seconds: 5));
/// await camera.dispose();
/// ```
///
/// The camera configures and starts itself as needed: [takePhoto] switches
/// to full resolution and back, [startRecording] switches to a video
/// configuration and listening to [frames] starts a preview. Use
/// [configure], [start] and [stop] to take control of that.
///
/// All operations are queued and executed one after another.
class PiCamera {
  PiCamera._(this._handle, this.info);

  /// Opens the camera with the given [index] in [Picam.cameras].
  ///
  /// The first call in a process takes a few hundred milliseconds, because
  /// the sensor modes are probed. Use [openAsync] in a Flutter app.
  static PiCamera open([int index = 0]) {
    final out = calloc<Pointer<PicamHandle>>();
    try {
      final code = bindings.open(index, out);
      if (code != picamOk) {
        throwGlobalError(code);
      }
      try {
        return PiCamera._(out.value, _queryInfo(index));
      } catch (_) {
        // without its description the camera must not stay in use
        bindings.close(out.value);
        rethrow;
      }
    } finally {
      calloc.free(out);
    }
  }

  /// Like [open], without blocking the calling isolate.
  static Future<PiCamera> openAsync([int index = 0]) async {
    final request = _Request(loadedLibraryPath, 0, _Op.open)..index = index;
    final response = await _run(request);
    final handle = Pointer<PicamHandle>.fromAddress(response.handle);
    try {
      return PiCamera._(handle, CameraInfo.fromJson(response.infoJson));
    } catch (_) {
      bindings.close(handle);
      rethrow;
    }
  }

  static CameraInfo _queryInfo(int index) {
    final out = calloc<Pointer<Utf8>>();
    try {
      final code = bindings.cameraInfoJson(index, 1, out);
      if (code != picamOk) {
        throwGlobalError(code);
      }
      try {
        return CameraInfo.fromJson(out.value.toDartString());
      } finally {
        bindings.free(out.value.cast());
      }
    } finally {
      calloc.free(out);
    }
  }

  final Pointer<PicamHandle> _handle;

  /// Description of this camera.
  final CameraInfo info;

  bool _disposed = false;
  CameraConfig? _active;
  bool _hflip = false;
  bool _vflip = false;
  bool _userStarted = false;
  String? _recordingPath;

  /// Counts the recordings, so that [recordVideo] stops only its own.
  int _recordingId = 0;
  Future<void> _queue = Future<void>.value();

  ({
    StreamController<CameraFrame> controller,
    Resolution? requestedSize
  })? _frames;
  NativeCallable<PicamEventCallback>? _callable;
  bool _eventsOn = false;
  final Set<CameraFrame> _outstanding = {};
  final StreamController<PicamException> _errors = StreamController.broadcast();

  // last values of the controls
  double _brightness = 0;
  double _contrast = 1;
  double _saturation = 1;
  double _sharpness = 1;
  double _exposureCompensation = 0;
  Duration? _exposureTime;
  double? _analogueGain;
  WhiteBalance _whiteBalance = WhiteBalance.auto;
  MeteringMode _meteringMode = MeteringMode.centreWeighted;
  ExposureMode _exposureMode = ExposureMode.normal;
  bool _greyscale = false;
  double _zoom = 1;
  double? _frameRate;

  // ---- state ---------------------------------------------------------------

  /// Whether [dispose] was called.
  bool get isDisposed => _disposed;

  /// Whether the camera is delivering frames.
  ///
  /// This and the other state getters never wait: while an operation such as
  /// [takePhoto] is in progress they tell the state from before it.
  bool get isRunning => _state & picamStateRunning != 0;

  /// Whether a recording is in progress.
  bool get isRecording => _state & picamStateRecording != 0;

  /// Whether [pauseRecording] has suspended the current recording.
  bool get isRecordingPaused => _state & picamStateRecordingPaused != 0;

  /// Whether the active recording has written at least one video frame.
  bool get recordingHasFrames => _state & picamStateHasVideo != 0;

  /// The configuration in use, with the sizes libcamera actually chose, or
  /// `null` before the first configuration.
  CameraConfig? get activeConfig => _active;

  /// Failures during a recording, e.g. a full disk or a lost microphone.
  /// They are reported whether or not [frames] is listened to.
  ///
  /// [PicamErrorCode.noCamera] means that a USB camera was unplugged during a
  /// recording or while [frames] was listened to. The frame stream then
  /// reports it as well and ends. Dispose the camera and open it again once
  /// it is back.
  Stream<PicamException> get errors => _errors.stream;

  int get _state {
    if (_disposed) {
      return 0;
    }
    final out = calloc<Int32>();
    try {
      return bindings.getState(_handle, out) == picamOk ? out.value : 0;
    } finally {
      calloc.free(out);
    }
  }

  void _check() {
    if (_disposed) {
      throw PicamException(PicamErrorCode.state, 'the camera was disposed');
    }
  }

  _Request _request(_Op op) => _Request(loadedLibraryPath, _handle.address, op);

  /// Runs [action] after all previously requested operations.
  Future<T> _synchronized<T>(Future<T> Function() action) {
    final previous = _queue;
    final done = Completer<void>();
    _queue = done.future;
    return previous.then((_) => action()).whenComplete(done.complete);
  }

  // ---- configuration -------------------------------------------------------

  /// Applies [config]. A running camera is restarted with the new
  /// configuration. Not possible while recording.
  ///
  /// When the camera refuses [config] the future completes with the error,
  /// and the camera goes on with the configuration it had before.
  Future<void> configure(CameraConfig config) => _synchronized(() async {
        _check();
        if (isRecording) {
          throw PicamException(PicamErrorCode.busy,
              'stop the recording before changing the configuration');
        }
        await _reconfigure(config);
        _hflip = config.hflip;
        _vflip = config.vflip;
      });

  /// Starts the camera, with a 640 x 480 preview configuration if it was
  /// never configured. The camera then keeps running until [stop].
  Future<void> start() => _synchronized(() async {
        _check();
        if (_active == null) {
          await _configure(CameraConfig(
              useCase: CameraUseCase.preview,
              size: Resolution.vga,
              hflip: _hflip,
              vflip: _vflip));
        }
        await _start();
        _userStarted = true;
      });

  /// Stops the camera. A recording in progress is finished first.
  Future<void> stop() => _synchronized(() async {
        _check();
        _userStarted = false;
        await _stop();
      });

  /// Mirrors the image. Reconfigures the camera, so it is not possible
  /// while recording.
  Future<void> flip({bool? horizontal, bool? vertical}) =>
      _synchronized(() async {
        _check();
        if (isRecording) {
          throw PicamException(
              PicamErrorCode.busy, 'cannot flip the image while recording');
        }
        final hflip = horizontal ?? _hflip;
        final vflip = vertical ?? _vflip;
        final active = _active;
        if (active != null) {
          await _reconfigure(active.copyWith(hflip: hflip, vflip: vflip));
        }
        _hflip = hflip;
        _vflip = vflip;
      });

  /// Switches to [config], and starts the camera if it was running or with
  /// [start]. If that fails, the previous configuration is restored, so that
  /// a running preview survives.
  Future<void> _reconfigure(CameraConfig config, {bool start = false}) async {
    final previous = _active;
    final wasRunning = isRunning;
    if (wasRunning) {
      await _stop();
    }
    try {
      await _configure(config);
      if (wasRunning || start) {
        await _start();
      }
    } catch (_) {
      if (previous != null) {
        try {
          await _configure(previous);
          if (wasRunning) {
            await _start();
          }
        } catch (_) {
          // the first error is the one that tells what went wrong
        }
      }
      rethrow;
    }
  }

  Future<void> _configure(CameraConfig config) async {
    final request = _request(_Op.configure)
      ..useCase = config.useCase.index
      ..mainWidth = config.size?.width ?? 0
      ..mainHeight = config.size?.height ?? 0
      ..previewWidth = config.previewSize?.width ?? 0
      ..previewHeight = config.previewSize?.height ?? 0
      ..sensorWidth = config.sensorMode?.size.width ?? 0
      ..sensorHeight = config.sensorMode?.size.height ?? 0
      ..sensorBitDepth = config.sensorMode?.bitDepth ?? 0
      ..fps = config.fps ?? 0
      ..hflip = config.hflip
      ..vflip = config.vflip
      ..bufferCount = config.bufferCount;
    // a failure leaves the camera without any configuration
    _active = null;
    final r = await _run(request);
    _active = CameraConfig(
      useCase: config.useCase,
      size: Resolution(r.mainWidth, r.mainHeight),
      previewSize: r.previewWidth > 0
          ? Resolution(r.previewWidth, r.previewHeight)
          : null,
      sensorMode: config.sensorMode,
      fps: config.fps ?? (config.useCase == CameraUseCase.still ? null : 30),
      hflip: config.hflip,
      vflip: config.vflip,
      bufferCount: config.bufferCount,
      stride: r.stride,
      colourSpace:
          r.colourSpace >= 0 && r.colourSpace < ColourSpace.values.length
              ? ColourSpace.values[r.colourSpace]
              : ColourSpace.unknown,
    );
  }

  Future<void> _start() => _run(_request(_Op.start));

  Future<void> _stop() async {
    try {
      await _run(_request(_Op.stop));
    } finally {
      // stopping the camera ends a recording, also when finishing it failed
      _recordingPath = null;
      _syncEvents();
    }
  }

  /// Stops a camera nobody needs any more, unless [start] asked for it.
  Future<void> _stopIfIdle() async {
    if (!_userStarted && _frames == null && !isRecording && isRunning) {
      await _stop();
    }
  }

  // ---- photos --------------------------------------------------------------

  /// Takes a photo and writes it as JPEG to [path]. Returns [path].
  ///
  /// By default the photo has the full resolution of the sensor; [size]
  /// selects a smaller one. The camera waits up to [settleTimeout] for the
  /// auto exposure to settle; the time a long [exposureTime] needs is added
  /// to that. The first photo after manual colour gains were switched back to
  /// automatic also waits for the white balance, up to 4 seconds more. A running preview pauses for the capture and
  /// continues afterwards. During a recording (even while paused), this
  /// instead saves a live frame without stopping the video. Omit [size]
  /// or specify the actual video resolution. Other sizes fail with
  /// [PicamErrorCode.busy].
  Future<String> takePhoto(
    String path, {
    Resolution? size,
    int quality = 93,
    Duration settleTimeout = const Duration(seconds: 2),
  }) =>
      _synchronized(() async {
        _check();
        await _prepareStill(size);
        final recording = _recordingPath;
        if (recording != null &&
            (p.equals(p.absolute(path), p.absolute(recording)) ||
                (await File(path).exists() &&
                    await FileSystemEntity.identical(path, recording)))) {
          throw PicamException(PicamErrorCode.busy,
              'cannot overwrite the recording with a photo');
        }
        await _run(_request(_Op.captureFile)
          ..path = path
          ..width = size?.width ?? 0
          ..height = size?.height ?? 0
          ..quality = quality
          ..settleTimeoutMs = settleTimeout.inMilliseconds
          ..restore = true);
        await _stopIfIdle();
        return path;
      });

  /// Takes a photo and returns the JPEG data. See [takePhoto].
  Future<Uint8List> capturePhoto({
    Resolution? size,
    int quality = 93,
    Duration settleTimeout = const Duration(seconds: 2),
  }) =>
      _synchronized(() async {
        _check();
        await _prepareStill(size);
        final r = await _run(_request(_Op.captureBytes)
          ..width = size?.width ?? 0
          ..height = size?.height ?? 0
          ..quality = quality
          ..settleTimeoutMs = settleTimeout.inMilliseconds
          ..restore = true);
        // the native buffer is freed when the list is garbage collected
        final data = Pointer<Uint8>.fromAddress(r.dataAddress)
            .asTypedList(r.dataSize, finalizer: bindings.freePointer.cast());
        await _stopIfIdle();
        return data;
      });

  /// The native mode switch keeps the flips of the current configuration;
  /// give it one when there is none yet.
  Future<void> _prepareStill(Resolution? size) async {
    if (_active == null && (_hflip || _vflip)) {
      await _configure(CameraConfig(
          useCase: CameraUseCase.still,
          size: size,
          hflip: _hflip,
          vflip: _vflip));
    }
  }

  /// Takes [count] photos, one every [interval], and returns their paths.
  ///
  /// The files are numbered: `shot.jpg` becomes `shot-0001.jpg`,
  /// `shot-0002.jpg`, and so on. The camera stays in still mode for the
  /// whole sequence, and other operations wait until it has finished.
  Future<List<String>> captureSequence(
    String path, {
    required int count,
    Duration interval = const Duration(seconds: 1),
    Resolution? size,
    int quality = 93,
  }) =>
      _synchronized(() async {
        _check();
        if (isRecording) {
          throw PicamException(
              PicamErrorCode.busy, 'cannot capture a sequence while recording');
        }
        final previous = _active;
        final wasRunning = isRunning;
        if (wasRunning) {
          await _stop();
        }
        final paths = <String>[];
        try {
          await _configure(CameraConfig(
              useCase: CameraUseCase.still,
              size: size,
              hflip: _hflip,
              vflip: _vflip));
          await _start();
          for (var i = 0; i < count; i++) {
            final started = DateTime.now();
            final file = numberedPath(path, i + 1);
            // size 0: use the still configuration that is already running
            await _run(_request(_Op.captureFile)
              ..path = file
              ..quality = quality
              ..settleTimeoutMs = 2000
              ..restore = false);
            paths.add(file);
            final remaining = interval - DateTime.now().difference(started);
            if (i + 1 < count && remaining > Duration.zero) {
              await Future<void>.delayed(remaining);
            }
          }
        } finally {
          await _stop();
          if (previous != null) {
            await _configure(previous);
            if (wasRunning) {
              await _start();
            }
          }
        }
        return paths;
      });

  /// `dir/shot.jpg`, 7 -> `dir/shot-0007.jpg`
  static String numberedPath(String path, int number) {
    final extension = p.extension(path);
    final base = path.substring(0, path.length - extension.length);
    return '$base-${number.toString().padLeft(4, '0')}$extension';
  }

  // ---- video ---------------------------------------------------------------

  /// Starts recording H.264 video to [path].
  ///
  /// The extension selects the format: `.mp4` for MP4, anything else (by
  /// convention `.h264`) for a raw H.264 stream. Without [size] the video is
  /// 1280 x 720; the hardware encoder takes at most 1920 x 1080. If [frames]
  /// is being listened to, it keeps delivering frames during the recording.
  /// A USB webcam can scale the video to the requested preview size even
  /// when the preview alone had to use a smaller native mode.
  ///
  /// With [VideoOptions.audio] the sound of a microphone is recorded into the
  /// MP4 file as well, see [AudioOptions].
  ///
  /// Needs an H.264 encoder, see [CameraInfo.hasH264Encoder]: the hardware
  /// encoder of the Raspberry Pi 4 and earlier, or the software encoder
  /// (Raspberry Pi 5), see [VideoOptions.encoder].
  Future<void> startRecording(
    String path, {
    Resolution? size,
    double? fps,
    VideoOptions options = const VideoOptions(),
  }) async {
    await _startRecording(path, size: size, fps: fps, options: options);
  }

  /// Starts a recording and returns its number, see [_recordingId].
  Future<int> _startRecording(
    String path, {
    required Resolution? size,
    required double? fps,
    required VideoOptions options,
  }) =>
      _synchronized(() async {
        _check();
        if (isRecording) {
          throw PicamException(
              PicamErrorCode.busy, 'a recording is already in progress');
        }
        final audio = options.audio;
        final audioDevice = audio?.device ?? '';
        if (utf8.encode(audioDevice).length >= picamAudioDeviceLength) {
          throw PicamException(PicamErrorCode.invalidArgument,
              'the name of the microphone is too long');
        }
        final active = _active;
        final running = isRunning;
        final isVideo = active != null && active.useCase == CameraUseCase.video;
        final suitable = running &&
            isVideo &&
            (size == null || active.size == size) &&
            (fps == null || active.fps == fps) &&
            (_frames == null || active.previewSize != null);
        if (!suitable) {
          final videoSize = size ?? (isVideo ? active.size! : Resolution.hd);
          var previewSize = active?.previewSize;
          if (_frames != null) {
            // A standalone USB preview may have fallen back to a native
            // mode. The video stream can be scaled to the original request.
            if (info.isUsb) {
              previewSize = _frames?.requestedSize ?? previewSize;
            }
            previewSize ??= Resolution.vga;
          } else if (!isVideo) {
            previewSize = null;
          }
          if (previewSize != null &&
              (previewSize.width > videoSize.width ||
                  previewSize.height > videoSize.height)) {
            previewSize = videoSize;
          }
          // what configure() chose for videos stays as it is
          await _reconfigure(
              CameraConfig(
                useCase: CameraUseCase.video,
                size: videoSize,
                previewSize: previewSize,
                sensorMode: isVideo ? active.sensorMode : null,
                fps: fps ?? (isVideo ? active.fps : null),
                hflip: _hflip,
                vflip: _vflip,
                bufferCount: isVideo ? active.bufferCount : 0,
              ),
              start: true);
        }
        // set first, so that a failure right at the start reaches [errors]
        _recordingPath = path;
        _syncEvents();
        try {
          await _run(_request(_Op.startRecording)
            ..path = path
            ..container = options.container.index
            ..bitrate = options.bitrate
            ..intraPeriod = options.intraPeriod
            ..profile = options.profile.index
            ..inlineHeaders = options.inlineHeaders
            ..audio = audio != null
            ..audioDevice = audioDevice
            ..audioBitrate = audio?.bitrate ?? 0
            ..audioChannels = audio == null ? 0 : (audio.stereo ? 2 : 1)
            ..encoder = options.encoder.index);
        } catch (_) {
          _recordingPath = null;
          _syncEvents();
          await _stopIfIdle();
          rethrow;
        }
        return ++_recordingId;
      });

  /// Suspends video and audio while the live preview continues. Calling
  /// this again while paused has no effect. Stopping a recording before
  /// its first frame fails, so check [recordingHasFrames] for short clips.
  Future<void> pauseRecording() => _synchronized(() async {
        _check();
        await _run(_request(_Op.pauseRecording));
      });

  /// Continues the current recording in the same file, omitting paused
  /// time. Calling this when already recording normally has no effect.
  Future<void> resumeRecording() => _synchronized(() async {
        _check();
        await _run(_request(_Op.resumeRecording));
      });

  /// Stops the recording and finishes the file, even when paused.
  Future<RecordingStats> stopRecording() => _stopRecording(null);

  /// Stops the recording; with [id] only when it is still that one.
  Future<RecordingStats> _stopRecording(int? id) => _synchronized(() async {
        _check();
        final recording = isRecording;
        if (id != null && (!recording || id != _recordingId)) {
          throw PicamException(PicamErrorCode.state,
              'the recording was stopped before its time was over');
        }
        if (!recording) {
          throw PicamException(
              PicamErrorCode.state, 'no recording is in progress');
        }
        final path = _recordingPath ?? '';
        _Response r;
        try {
          r = await _run(_request(_Op.stopRecording));
        } finally {
          _recordingPath = null;
          _syncEvents();
          await _stopIfIdle();
        }
        return RecordingStats(
          path: path,
          frames: r.frames,
          bytes: r.bytes,
          dropped: r.dropped,
          duration: Duration(microseconds: r.durationUs),
          audioDuration: Duration(microseconds: r.audioDurationUs),
          audioGaps: r.audioGaps,
          encoder: r.encoder == VideoEncoder.software.index
              ? VideoEncoder.software
              : VideoEncoder.hardware,
        );
      });

  /// Records for [duration] of wall-clock time, including any pauses.
  /// See [startRecording].
  ///
  /// It stops only the recording it started. If that one was stopped
  /// earlier, by [stopRecording] or [stop], the future completes with a
  /// [PicamException] ([PicamErrorCode.state]) when the [duration] is over,
  /// and a recording started in the meantime goes on.
  Future<RecordingStats> recordVideo(
    String path, {
    Duration duration = const Duration(seconds: 5),
    Resolution? size,
    double? fps,
    VideoOptions options = const VideoOptions(),
  }) async {
    final id =
        await _startRecording(path, size: size, fps: fps, options: options);
    await Future<void>.delayed(duration);
    return _stopRecording(id);
  }

  // ---- frame stream --------------------------------------------------------

  /// The live camera stream as RGBA frames, e.g. for display in a Flutter
  /// app running on flutter-pi.
  ///
  /// Listening starts the camera if necessary, with a preview of [size]
  /// (640 x 480 by default) at [fps]; cancelling the subscription stops it
  /// again, unless [start] was called or a recording is running. A camera
  /// that is already running keeps its preview when that has the [size] and
  /// [fps] asked for; otherwise it is restarted with them, which is not
  /// possible during a recording. If [fps] conflicts with an explicit
  /// [frameRate] override, the stream reports [PicamErrorCode.busy]. Set
  /// [frameRate] to `null` to use the configured rate again.
  ///
  /// Only the newest frame is delivered. Frames that arrive while the
  /// listener is busy are skipped and counted in [CameraFrame.dropped].
  ///
  /// Every frame must be released with [CameraFrame.release].
  ///
  /// The stream supports a single listener at a time.
  Stream<CameraFrame> frames({Resolution? size, double? fps}) {
    _check();
    late final StreamController<CameraFrame> controller;
    controller = StreamController<CameraFrame>(
      onListen: () => _startStream(controller, size, fps),
      onResume: _deliverFrame,
      onCancel: () => _stopStream(controller),
    );
    return controller.stream;
  }

  void _startStream(
      StreamController<CameraFrame> controller, Resolution? size, double? fps) {
    if (_disposed || _frames != null) {
      controller.addError(PicamException(
          PicamErrorCode.busy,
          _disposed
              ? 'the camera was disposed'
              : 'the frame stream already has a listener'));
      controller.close();
      return;
    }
    _frames = (controller: controller, requestedSize: size);
    _synchronized(() async {
      if (_frames?.controller != controller || _disposed) {
        return; // cancelled in the meantime
      }
      // The native control survives reconfiguration and takes precedence.
      final rate = _frameRate;
      if (fps != null && rate != null && fps != rate) {
        throw PicamException(PicamErrorCode.busy,
            'frameRate is set to $rate fps. Set frameRate to null before requesting $fps fps.');
      }
      final active = _active;
      final running = isRunning;
      final suitable = running &&
          active?.previewSize != null &&
          (size == null || active!.previewSize == size) &&
          (fps == null || (rate ?? active!.fps) == fps);
      if (!suitable) {
        if (isRecording) {
          throw PicamException(
              PicamErrorCode.busy,
              'the recording has no preview stream of that size and frame '
              'rate; listen to frames() before startRecording(), or '
              'configure a video with a previewSize');
        }
        // a running preview keeps its size when only the frame rate differs
        final previewSize =
            size ?? (running ? active?.previewSize : null) ?? Resolution.vga;
        await _reconfigure(
            CameraConfig(
              useCase: CameraUseCase.preview,
              size: previewSize,
              fps: fps,
              hflip: _hflip,
              vflip: _vflip,
            ),
            start: true);
      }
      _syncEvents();
      _deliverFrame();
    }).catchError((Object error, StackTrace stack) {
      if (_frames?.controller == controller) {
        _frames = null;
        _syncEvents();
        controller.addError(error, stack);
        controller.close();
      }
    });
  }

  Future<void> _stopStream(StreamController<CameraFrame> controller) {
    if (_frames?.controller != controller) {
      return Future<void>.value();
    }
    _frames = null;
    return _synchronized(() async {
      if (_disposed) {
        return;
      }
      _syncEvents();
      await _stopIfIdle();
    });
  }

  /// Installs the native event callback while it is needed and removes it
  /// otherwise. It is needed for the frames of a listener, and for the
  /// failures of a recording, which [errors] reports without a listener too.
  void _syncEvents() {
    if (_disposed) {
      return;
    }
    if (_frames == null && _recordingPath == null) {
      if (_eventsOn) {
        bindings.setEventCallback(_handle, nullptr, 0);
        _eventsOn = false;
      }
      return;
    }
    var callable = _callable;
    if (callable == null) {
      callable = NativeCallable<PicamEventCallback>.listener(_onEvent);
      // a recording alone does not keep the program running
      callable.keepIsolateAlive = false;
      _callable = callable;
    }
    if (_frames != null) {
      // a frame listener does, from the first one until dispose()
      callable.keepIsolateAlive = true;
    }
    if (!_eventsOn) {
      bindings.setEventCallback(_handle, callable.nativeFunction, 0);
      _eventsOn = true;
    }
  }

  void _onEvent(int userData, int event, int arg) {
    if (_disposed) {
      return;
    }
    if (event == picamEventFrame) {
      _deliverFrame();
    } else if (event == picamEventError) {
      final code = PicamErrorCode.fromValue(arg);
      if (code == PicamErrorCode.noCamera) {
        _onUnplugged();
        return;
      }
      _errors.add(PicamException(
          code,
          code == PicamErrorCode.audio
              ? 'the microphone stopped delivering sound; the video goes on '
                  'without it'
              : 'the recording failed; stop it for details'));
    }
  }

  /// No frame arrives any more: ends the frame stream with the reason.
  void _onUnplugged() {
    final error =
        PicamException(PicamErrorCode.noCamera, 'the camera was disconnected');
    _errors.add(error);
    final controller = _frames?.controller;
    if (controller == null) {
      return; // a recording: the application stops it
    }
    _frames = null;
    controller.addError(error);
    controller.close();
    _synchronized(() async {
      if (!_disposed) {
        _syncEvents();
        await _stopIfIdle();
      }
    }).ignore();
  }

  void _deliverFrame() {
    final controller = _frames?.controller;
    if (_disposed ||
        controller == null ||
        controller.isClosed ||
        controller.isPaused) {
      return; // onResume asks again
    }
    final frame = tryAcquireFrame();
    if (frame != null) {
      controller.add(frame);
    }
  }

  /// Returns the newest frame if there is one that was not delivered yet,
  /// without waiting. An alternative to [frames] for polling, e.g. from a
  /// `Ticker`; the camera must be running with a preview.
  ///
  /// The frame must be released with [CameraFrame.release].
  CameraFrame? tryAcquireFrame() {
    _check();
    final native = calloc<PicamFrame>();
    final code = bindings.frameAcquire(_handle, native);
    if (code != picamOk) {
      calloc.free(native);
      if (code == picamErrAgain) {
        return null;
      }
      throw PicamException(PicamErrorCode.fromValue(code),
          bindings.lastError(_handle).toDartString());
    }
    final ref = native.ref;
    late final CameraFrame frame;
    frame = CameraFrame.internal(
      pixels: ref.data.asTypedList(ref.size),
      pointer: ref.data,
      width: ref.width,
      height: ref.height,
      sequence: ref.sequence,
      timestamp: Duration(microseconds: ref.timestampNs ~/ 1000),
      dropped: ref.dropped,
      onRelease: () {
        _outstanding.remove(frame);
        if (!_disposed) {
          bindings.frameRelease(_handle, native);
        }
        calloc.free(native);
      },
    );
    _outstanding.add(frame);
    return frame;
  }

  // ---- controls ------------------------------------------------------------

  void _setControl(int id, List<double> values) {
    _check();
    final native = calloc<Double>(values.length);
    try {
      for (var i = 0; i < values.length; i++) {
        native[i] = values[i];
      }
      final code = bindings.setControl(_handle, id, native, values.length);
      if (code != picamOk) {
        throw PicamException(PicamErrorCode.fromValue(code),
            bindings.lastError(_handle).toDartString());
      }
    } finally {
      calloc.free(native);
    }
  }

  int? _textureCommand(int command) {
    _check();
    final call = bindings.previewTexture;
    if (call == null) return null;
    final id = calloc<Int64>();
    try {
      return call(_handle, command, id) == picamOk && id.value >= 0
          ? id.value
          : null;
    } finally {
      calloc.free(id);
    }
  }

  /// Attach a flutter-pi texture to a configured preview. Returns null when
  /// unavailable. Call after receiving the first frame from [frames].
  /// Keep that subscription active. RGBA delivery pauses until [setTextureMode]
  /// requests it, [detachPreviewTexture] is called, or GPU import fails.
  /// The texture belongs to this camera and is released on [dispose].
  int? tryCreatePreviewTexture() => _textureCommand(1);

  /// The flutter-pi texture id, or null after fallback to CPU preview.
  int? get previewTextureId => _textureCommand(2);

  /// Frames submitted to flutter-pi since attachment, or null without a texture.
  int? get previewTextureFrames => _textureCommand(3);

  /// Keep sending RGBA frames for image analysis, or freeze the displayed
  /// texture while the camera continues capturing. Returns false on fallback.
  bool setTextureMode({bool deliverFrames = false, bool paused = false}) =>
      _textureCommand(4 | (deliverFrames ? 1 : 0) | (paused ? 2 : 0)) != null;

  /// Unregister the texture and resume normal RGBA delivery.
  void detachPreviewTexture() {
    _textureCommand(0);
  }

  /// Allows the preview to halve both dimensions when the consumer
  /// repeatedly misses frames. Off by default. Applies to [frames] and
  /// [tryAcquireFrame] for previews at least 1280×720 with both dimensions
  /// divisible by four. Use each frame's width and height for display.
  /// [activeConfig] retains the configured size. Recording is unaffected.
  bool get adaptivePreview => _adaptivePreview;
  bool _adaptivePreview = false;

  set adaptivePreview(bool enabled) {
    _setControl(_ctrlAdaptivePreview, [enabled ? 1 : 0]);
    _adaptivePreview = enabled;
  }

  /// Brightness from -1.0 to 1.0, default 0.
  double get brightness => _brightness;
  set brightness(double value) {
    _setControl(_ctrlBrightness, [value]);
    _brightness = value;
  }

  /// Contrast, default 1.0; larger values give more contrast.
  double get contrast => _contrast;
  set contrast(double value) {
    _setControl(_ctrlContrast, [value]);
    _contrast = value;
  }

  /// Colour saturation, default 1.0; 0 is greyscale.
  double get saturation => _saturation;
  set saturation(double value) {
    _setControl(_ctrlSaturation, [value]);
    _saturation = value;
    _greyscale = value == 0;
  }

  /// Sharpening, default 1.0; 0 switches it off.
  double get sharpness => _sharpness;
  set sharpness(double value) {
    _setControl(_ctrlSharpness, [value]);
    _sharpness = value;
  }

  /// Black and white images. Switching it off restores [saturation] 1.0.
  bool get greyscale => _greyscale;
  set greyscale(bool value) {
    saturation = value ? 0 : 1;
  }

  /// A fixed shutter time, or `null` for automatic exposure.
  Duration? get exposureTime => _exposureTime;
  set exposureTime(Duration? value) {
    _setControl(_ctrlExposureTimeUs, [(value?.inMicroseconds ?? 0).toDouble()]);
    _exposureTime = value;
  }

  /// A fixed sensor gain (1.0 = none), or `null` for automatic gain.
  double? get analogueGain => _analogueGain;
  set analogueGain(double? value) {
    _setControl(_ctrlAnalogueGain, [value ?? 0]);
    _analogueGain = value;
  }

  /// Exposure compensation of the auto exposure in stops, default 0.
  double get exposureCompensation => _exposureCompensation;
  set exposureCompensation(double value) {
    _setControl(_ctrlExposureValue, [value]);
    _exposureCompensation = value;
  }

  /// How the auto exposure measures the scene.
  MeteringMode get meteringMode => _meteringMode;
  set meteringMode(MeteringMode value) {
    _setControl(_ctrlAeMeteringMode, [value.index.toDouble()]);
    _meteringMode = value;
  }

  /// Whether the auto exposure prefers short or long shutter times.
  ExposureMode get exposureMode => _exposureMode;
  set exposureMode(ExposureMode value) {
    _setControl(_ctrlAeExposureMode, [value.index.toDouble()]);
    _exposureMode = value;
  }

  /// White balance preset; [WhiteBalance.auto] also ends manual
  /// [setColourGains].
  WhiteBalance get whiteBalance => _whiteBalance;
  set whiteBalance(WhiteBalance value) {
    _setControl(_ctrlAwbEnable, [1]);
    _setControl(_ctrlAwbMode, [value.index.toDouble()]);
    _whiteBalance = value;
  }

  /// Manual white balance: gains of the red and blue channel.
  void setColourGains(double red, double blue) =>
      _setControl(_ctrlColourGains, [red, blue]);

  /// Digital zoom into the centre of the image; 1.0 is the full image.
  ///
  /// Replaces a [crop] and is kept when the camera changes its mode.
  double get zoom => _zoom;
  set zoom(double value) {
    final factor = value < 1 ? 1.0 : value;
    _setControl(_ctrlZoom, [factor]);
    _zoom = factor;
  }

  /// The part of the sensor that is used for the image, in pixels of
  /// [CameraInfo.pixelArraySize]. The area is limited to what the active
  /// sensor mode reads out, see [SensorMode.crop]; it should have the aspect
  /// ratio of the image. Replaces a [zoom].
  set crop(Rectangle<int> area) {
    _setControl(_ctrlScalerCrop, [
      area.left.toDouble(),
      area.top.toDouble(),
      area.width.toDouble(),
      area.height.toDouble()
    ]);
    _zoom = 1;
  }

  /// Frames per second while running, `null` for the rate of the
  /// configuration. Does not apply to stills.
  double? get frameRate => _frameRate;
  set frameRate(double? value) {
    _setControl(_ctrlFrameRate, [value ?? 0]);
    _frameRate = value != null && value > 0 ? value : null;
  }

  /// Focus mode of cameras with a lens motor (e.g. Camera Module 3). Throws
  /// a [PicamException] with [PicamErrorCode.unsupported] otherwise.
  set autofocusMode(AutofocusMode value) =>
      _setControl(_ctrlAfMode, [value.index.toDouble()]);

  /// Lens position in dioptres (1 / distance in metres) for
  /// [AutofocusMode.manual]; 0 focuses to infinity.
  set lensPosition(double value) => _setControl(_ctrlLensPosition, [value]);

  /// Sets the autofocus region around a point in the displayed image.
  /// Coordinates run from 0 to 1 from the top left. This respects zoom,
  /// crop and flips. Requires [CameraInfo.supportsFocusPoint]. Use
  /// [AutofocusMode.continuous] or call [triggerAutofocus] in auto mode.
  void setFocusPoint(double x, double y) {
    if (!(x >= 0 && x <= 1 && y >= 0 && y <= 1)) {
      throw ArgumentError('focus coordinates must be between 0 and 1');
    }
    _setControl(_ctrlAfPoint, [x, y]);
  }

  /// Restores the default autofocus metering region.
  void resetFocusPoint() => _setControl(_ctrlAfPoint, [0]);

  /// Starts one autofocus run in [AutofocusMode.auto].
  void triggerAutofocus() => _setControl(_ctrlAfTrigger, [0]);

  /// Exposure, gain, white balance etc. of the most recent frame, or `null`
  /// if the camera has not delivered one since it was started.
  FrameMetadata? get metadata {
    _check();
    final native = calloc<PicamMetadata>();
    try {
      if (bindings.getMetadata(_handle, native) != picamOk) {
        return null;
      }
      final m = native.ref;
      final ae = m.aeState + 1;
      return FrameMetadata(
        sequence: m.sequence,
        sensorTimestamp: Duration(microseconds: m.sensorTimestampNs ~/ 1000),
        frameDuration: Duration(microseconds: m.frameDurationUs),
        exposureTime: Duration(microseconds: m.exposureUs),
        analogueGain: m.analogueGain,
        digitalGain: m.digitalGain,
        lux: m.lux,
        colourGainRed: m.colourGainR,
        colourGainBlue: m.colourGainB,
        colourTemperature: m.colourTemperature,
        autoExposureState: ae >= 0 && ae < AutoExposureState.values.length
            ? AutoExposureState.values[ae]
            : AutoExposureState.unknown,
      );
    } finally {
      calloc.free(native);
    }
  }

  // ---- disposal ------------------------------------------------------------

  /// Stops the camera and releases it. A recording in progress is finished;
  /// if that fails, the camera is released all the same and the future
  /// completes with the error.
  ///
  /// Frames that were not released become invalid.
  Future<void> dispose() => _synchronized(() async {
        if (_disposed) {
          return;
        }
        final controller = _frames?.controller;
        _frames = null;
        for (final frame in _outstanding.toList()) {
          frame.release();
        }
        // returns only when no native callback is in flight any more
        bindings.setEventCallback(_handle, nullptr, 0);
        _eventsOn = false;
        _disposed = true;
        try {
          await _run(_request(_Op.close));
        } finally {
          _callable?.close();
          _callable = null;
          if (controller != null) {
            unawaited(controller.close());
          }
          unawaited(_errors.close());
        }
      });
}
