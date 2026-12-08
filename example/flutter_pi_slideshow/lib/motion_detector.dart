// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'package:dart_picam/dart_picam.dart';
import 'package:dartcv4/dartcv.dart' as cv;

/// What moved between two frames.
class Motion {
  const Motion(this.x, this.y, this.area);

  /// Nothing moved.
  static const Motion none = Motion(0.5, 0.5, 0);

  /// Centre of the moving pixels, 0.0 (left, top) to 1.0 (right, bottom).
  final double x, y;

  /// Share of the picture that moved, 0.0 to 1.0.
  final double area;
}

/// Finds motion in camera frames with OpenCV: the difference between two
/// successive, downscaled and blurred grey images. Takes one to two
/// milliseconds per frame on a Raspberry Pi, so it runs on the main isolate.
class MotionDetector {
  MotionDetector({this.width = 160, this.height = 120, this.threshold = 25});

  /// Size of the image the detector works on.
  final int width, height;

  /// How much a pixel has to change (0 to 255) to count as moving.
  final double threshold;

  cv.Mat? _previous;
  final Stopwatch _watch = Stopwatch();

  /// How long the last call took.
  Duration lastDuration = Duration.zero;

  /// Version of the OpenCV library in use.
  static String get openCvVersion => cv.openCvVersion();

  /// Compares [frame] with the frame before. The frame is not kept.
  Motion addFrame(CameraFrame frame) {
    _watch
      ..reset()
      ..start();
    // a view of the frame, no copy
    final rgba = cv.Mat.fromBuffer(
      frame.height,
      frame.width,
      cv.MatType.CV_8UC4,
      frame.pointer.cast(),
    );
    final cv.Mat grey;
    try {
      final small = cv.resize(rgba, (
        width,
        height,
      ), interpolation: cv.INTER_AREA);
      grey = cv.cvtColor(small, cv.COLOR_RGBA2GRAY);
      small.dispose();
    } finally {
      rgba.dispose();
    }
    final motion = _compare(grey);
    lastDuration = _watch.elapsed;
    return motion;
  }

  /// Compares a grey image of [width] x [height] with the one before, and
  /// disposes it.
  Motion addGrey(cv.Mat grey) => _compare(grey);

  Motion _compare(cv.Mat grey) {
    final blurred = cv.gaussianBlur(grey, (5, 5), 0);
    grey.dispose();
    final previous = _previous;
    _previous = blurred;
    if (previous == null) {
      return Motion.none;
    }
    final difference = cv.absDiff(blurred, previous);
    previous.dispose();
    final (_, mask) = cv.threshold(
      difference,
      threshold,
      255,
      cv.THRESH_BINARY,
    );
    difference.dispose();
    final moments = cv.moments(mask, binaryImage: true);
    mask.dispose();
    final count = moments.m00;
    final motion = count < 1
        ? Motion.none
        : Motion(
            moments.m10 / count / width,
            moments.m01 / count / height,
            count / (width * height),
          );
    moments.dispose();
    return motion;
  }

  /// Forgets the previous frame.
  void reset() {
    _previous?.dispose();
    _previous = null;
  }

  /// Frees the native memory.
  void dispose() => reset();
}
