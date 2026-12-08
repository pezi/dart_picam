// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

/// A recognised hand movement.
enum Swipe { left, right, up }

/// Where something moved in one camera frame.
class MotionSample {
  const MotionSample(this.micros, this.x, this.y, this.area);

  /// Time of the frame in microseconds.
  final int micros;

  /// Centre of the moving pixels, 0.0 (left, top) to 1.0 (right, bottom).
  final double x, y;

  /// Share of the picture that moved, 0.0 to 1.0.
  final double area;
}

/// Turns the motion found in successive camera frames into swipes.
///
/// A swipe is a moving area whose centre travels at least [minDistance] of
/// the picture within [maxDuration], clearly more in one direction than in
/// the other. Plain Dart, no camera and no OpenCV, so it can be unit tested.
class SwipeTracker {
  SwipeTracker({
    this.minArea = 0.015,
    this.maxArea = 0.6,
    this.minDistance = 0.3,
    this.minDuration = const Duration(milliseconds: 100),
    this.maxDuration = const Duration(milliseconds: 800),
    this.maxGap = const Duration(milliseconds: 250),
    this.cooldown = const Duration(milliseconds: 1000),
  });

  /// Less movement than this share of the picture is noise.
  final double minArea;

  /// More movement than this is a change of light or a moved camera.
  final double maxArea;

  /// How far the centre has to travel, as a share of the picture width
  /// (left, right) or height (up).
  final double minDistance;

  /// A faster movement is a flicker, not a hand.
  final Duration minDuration;

  /// A slower movement is not a swipe.
  final Duration maxDuration;

  /// A pause longer than this starts a new movement.
  final Duration maxGap;

  /// Pause after a swipe, so that the hand can go back unnoticed.
  final Duration cooldown;

  final List<MotionSample> _track = [];
  int _blockedUntil = -1;

  /// The movement being followed, oldest sample first.
  List<MotionSample> get track => _track;

  /// Whether the pause after a swipe is still running at [micros].
  bool isBlocked(int micros) => micros < _blockedUntil;

  /// Adds the motion of one frame and returns the swipe it completes.
  Swipe? add(int micros, double x, double y, double area) {
    if (micros < _blockedUntil) {
      _track.clear();
      return null;
    }
    if (_track.isNotEmpty &&
        micros - _track.last.micros > maxGap.inMicroseconds) {
      _track.clear();
    }
    if (area < minArea || area > maxArea) {
      return null;
    }
    _track.add(MotionSample(micros, x, y, area));
    while (micros - _track.first.micros > maxDuration.inMicroseconds) {
      _track.removeAt(0);
    }
    final first = _track.first;
    if (micros - first.micros < minDuration.inMicroseconds) {
      return null;
    }
    final dx = x - first.x;
    final dy = y - first.y;
    Swipe? swipe;
    if (dx.abs() >= minDistance && dx.abs() >= 2 * dy.abs()) {
      swipe = dx < 0 ? Swipe.left : Swipe.right;
    } else if (-dy >= minDistance && dy.abs() >= 2 * dx.abs()) {
      swipe = Swipe.up;
    }
    if (swipe != null) {
      _track.clear();
      _blockedUntil = micros + cooldown.inMicroseconds;
    }
    return swipe;
  }

  /// Forgets the current movement.
  void reset() {
    _track.clear();
    _blockedUntil = -1;
  }
}
