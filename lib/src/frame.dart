// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// A preview frame.

import 'dart:ffi';
import 'dart:typed_data';

/// One frame of the camera stream as RGBA pixels.
///
/// The pixel data lives in native memory and is not copied. Call [release]
/// when done with it, typically after handing the pixels to
/// `ui.decodeImageFromPixels`, which makes its own copy. The camera keeps
/// only a few frames; while they are all unreleased, new frames are dropped.
class CameraFrame {
  /// Used by [PiCamera]; frames are not created by applications.
  CameraFrame.internal({
    required Uint8List pixels,
    required Pointer<Uint8> pointer,
    required this.width,
    required this.height,
    required this.sequence,
    required this.timestamp,
    required this.dropped,
    required void Function() onRelease,
  })  : _pixels = pixels,
        _pointer = pointer,
        _onRelease = onRelease;

  Uint8List? _pixels;
  final Pointer<Uint8> _pointer;
  final void Function() _onRelease;

  /// Width in pixels.
  final int width;

  /// Height in pixels.
  final int height;

  /// Frame counter of the sensor.
  final int sequence;

  /// When the frame was exposed, on the system's monotonic clock.
  final Duration timestamp;

  /// Frames that were replaced by newer ones since the previous frame,
  /// because this consumer was slower than the camera.
  final int dropped;

  /// Bytes per line, always `width * 4`.
  int get stride => width * 4;

  /// Whether [release] was called.
  bool get isReleased => _pixels == null;

  /// The pixels: [height] lines of [width] RGBA quadruples, alpha is 255.
  /// This matches `ui.PixelFormat.rgba8888`.
  ///
  /// A view of native memory that becomes invalid with [release]; use
  /// [copyPixels] to keep the data.
  Uint8List get pixels {
    final pixels = _pixels;
    if (pixels == null) {
      throw StateError('the frame was already released');
    }
    return pixels;
  }

  /// The address of the first pixel, for native libraries that work on the
  /// frame without a copy, for example OpenCV:
  /// `cv.Mat.fromBuffer(height, width, cv.MatType.CV_8UC4, frame.pointer.cast())`.
  ///
  /// The memory is [stride] * [height] bytes and becomes invalid with
  /// [release]; anything created from the pointer must not be used after it.
  Pointer<Uint8> get pointer {
    if (_pixels == null) {
      throw StateError('the frame was already released');
    }
    return _pointer;
  }

  /// A copy of the pixels that stays valid after [release].
  Uint8List copyPixels() => Uint8List.fromList(pixels);

  /// Returns the frame to the camera. Safe to call more than once.
  void release() {
    if (_pixels != null) {
      _pixels = null;
      _onRelease();
    }
  }
}
