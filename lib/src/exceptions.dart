// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

/// Error categories of [PicamException].
enum PicamErrorCode {
  /// An argument is invalid, or the camera was already disposed.
  invalidArgument(-1),

  /// There is no camera, or none with the requested index.
  noCamera(-2),

  /// The camera is in use (by another process, or by a recording).
  busy(-3),

  /// The call is not possible in the current state.
  state(-4),

  /// The camera or this Raspberry Pi model does not support the feature.
  unsupported(-5),

  /// libcamera rejected the requested configuration.
  config(-6),

  /// The camera did not deliver a frame in time.
  timeout(-7),

  /// Reading or writing a file failed.
  io(-8),

  /// The JPEG or H.264 encoder failed.
  encoder(-9),

  /// Out of memory.
  noMemory(-10),

  /// libcamera reported an error.
  libcamera(-11),

  /// No data is available yet.
  again(-12),

  /// The microphone of a recording stopped delivering sound. Reported on
  /// [PiCamera.errors]; the video goes on without sound.
  audio(-13),

  /// The native library `libpicam.so` could not be found or loaded.
  libraryNotFound(-100),

  /// `libpicam.so` was built for a different version of this package.
  abiMismatch(-101),

  /// An error code this version of the package does not know.
  unknown(-999);

  const PicamErrorCode(this.value);

  /// The code used by the native library.
  final int value;

  /// Maps a native return value to its [PicamErrorCode].
  static PicamErrorCode fromValue(int value) {
    for (final code in values) {
      if (code.value == value) {
        return code;
      }
    }
    return unknown;
  }
}

/// Thrown when a camera operation fails.
class PicamException implements Exception {
  /// Creates an exception with an [errorCode] and a description.
  PicamException(this.errorCode, this.errorMsg);

  /// The error category.
  final PicamErrorCode errorCode;

  /// Human readable description of the failure.
  final String errorMsg;

  @override
  String toString() => 'PicamException(${errorCode.name}): $errorMsg';
}
