// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// Library level functions: versions, attached cameras, native library.

import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import 'bindings.dart';
import 'camera_info.dart';
import 'library.dart';
import 'types.dart';

List<String> _queryCameraJson(String libraryPath) {
  final b = bindingsFor(libraryPath);
  final count = b.cameraCount();
  if (count < 0) {
    throwGlobalError(count);
  }
  final result = <String>[];
  final out = calloc<Pointer<Utf8>>();
  try {
    for (var i = 0; i < count; i++) {
      final code = b.cameraInfoJson(i, 1, out);
      if (code != picamOk) {
        throwGlobalError(code);
      }
      result.add(out.value.toDartString());
      b.free(out.value.cast());
    }
  } finally {
    calloc.free(out);
  }
  return result;
}

/// Entry point for everything that is not tied to one open camera.
abstract final class Picam {
  /// Sets the full path of the native library `libpicam.so`.
  ///
  /// Only needed when the library is not found automatically. The search
  /// order is: this path, the `PICAM_LIBRARY` environment variable, the
  /// directory of the executable, the flutter-pi asset bundle, the
  /// `native/build` directory of the package, the working directory and
  /// finally the system library path.
  static void setCustomLibrary(String path) => setCustomLibraryPath(path);

  /// The path `libpicam.so` was loaded from.
  static String get libraryPath => loadedLibraryPath;

  /// Version of the native library.
  static String get libraryVersion => bindings.version().toDartString();

  /// Version of libcamera on this system.
  static String get libcameraVersion =>
      bindings.libcameraVersion().toDartString();

  /// Number of attached cameras.
  static int get cameraCount {
    final count = bindings.cameraCount();
    if (count < 0) {
      throwGlobalError(count);
    }
    return count;
  }

  /// Describes all attached cameras, including their sensor modes.
  ///
  /// The first call takes a few hundred milliseconds per camera, because
  /// every sensor mode is tried once to find its frame rate. Use
  /// [listCameras] in a Flutter app.
  static List<CameraInfo> get cameras =>
      _queryCameraJson(loadedLibraryPath).map(CameraInfo.fromJson).toList();

  /// Like [cameras], without blocking the calling isolate.
  static Future<List<CameraInfo>> listCameras() async {
    final path = loadedLibraryPath;
    final json = await Isolate.run(() => _queryCameraJson(path));
    return json.map(CameraInfo.fromJson).toList();
  }

  /// The microphones of this system (ALSA capture devices), for
  /// [AudioOptions.device]. A USB webcam with a microphone is listed here
  /// too; [CameraInfo.microphone] tells which one belongs to a camera.
  ///
  /// Throws [PicamErrorCode.unsupported] when `libpicam.so` was built
  /// without sound.
  static List<Microphone> get microphones {
    final out = calloc<Pointer<Utf8>>();
    try {
      final code = bindings.audioDevicesJson(out);
      if (code != picamOk) {
        throwGlobalError(code);
      }
      final json = out.value.toDartString();
      bindings.free(out.value.cast());
      return (jsonDecode(json) as List<dynamic>)
          .map((m) => Microphone.fromJson(m as Map<String, dynamic>))
          .toList();
    } finally {
      calloc.free(out);
    }
  }

  /// How much libcamera logs to stderr; the default is
  /// [PicamLogLevel.warning]. The `LIBCAMERA_LOG_LEVELS` environment
  /// variable takes precedence until this is called.
  ///
  /// Call it before the first use of a camera. libcamera cannot change the
  /// level of all its parts later, so a call after that reaches the main
  /// ones only.
  static void setLogLevel(PicamLogLevel level) =>
      bindings.setLogLevel(level.index);

  /// Closes every open camera and shuts libcamera down.
  ///
  /// All [PiCamera] objects and their frames become invalid. Call this
  /// first in the `main()` of a Flutter app: after a hot restart the native
  /// library is still loaded and may hold a camera opened by the previous
  /// run.
  static void reset() => bindings.shutdown();
}
