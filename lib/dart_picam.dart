// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

/// Raspberry Pi camera for Dart.
///
/// Photos, H.264/MP4 videos, camera information and a live RGBA frame
/// stream, through libcamera and dart:ffi.
///
/// ```dart
/// import 'package:dart_picam/dart_picam.dart';
///
/// Future<void> main() async {
///   print(Picam.cameras.first);
///   final camera = PiCamera.open();
///   await camera.takePhoto('photo.jpg');
///   await camera.recordVideo('video.mp4', duration: const Duration(seconds: 5));
///   await camera.dispose();
/// }
/// ```
library;

export 'src/camera.dart' show PiCamera, AutofocusMode;
export 'src/camera_info.dart'
    show CameraInfo, CameraLocation, ControlRange, SensorMode;
export 'src/exceptions.dart' show PicamErrorCode, PicamException;
export 'src/frame.dart' show CameraFrame;
export 'src/picam.dart' show Picam;
export 'src/types.dart'
    show
        AudioOptions,
        AutoExposureState,
        CameraConfig,
        CameraUseCase,
        ColourSpace,
        ExposureMode,
        FrameMetadata,
        H264Profile,
        MeteringMode,
        Microphone,
        PicamLogLevel,
        RecordingStats,
        Resolution,
        SensorModeSelection,
        VideoContainer,
        VideoEncoder,
        VideoOptions,
        WhiteBalance;
