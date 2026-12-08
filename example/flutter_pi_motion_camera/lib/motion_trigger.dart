// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

/// What the [MotionTrigger] asks for.
enum TriggerEvent { start, stop }

/// Decides from the motion in successive frames when a recording starts
/// and when it ends. Pure Dart, no camera and no OpenCV.
///
/// A recording starts when [startFrames] frames in a row show motion of at
/// least [minArea]. It ends when nothing moved for [quiet], or after
/// [maxLength]. For [cooldown] after the end, motion is ignored: stopping
/// a recording can disturb the picture.
class MotionTrigger {
  MotionTrigger({
    this.minArea = 0.02,
    this.startFrames = 3,
    this.quiet = const Duration(seconds: 4),
    this.maxLength = const Duration(seconds: 60),
    this.cooldown = const Duration(seconds: 2),
  });

  /// Share of the picture (0 to 1) that has to change.
  double minArea;
  final int startFrames;
  final Duration quiet;
  final Duration maxLength;
  final Duration cooldown;

  bool _recording = false;
  int _moving = 0;
  int _started = 0;
  int _lastMotion = 0;
  int _ignoreUntil = 0;

  bool get isRecording => _recording;

  /// Adds the motion of a frame: [area] is the share of the picture that
  /// changed, [micros] the time of the frame.
  TriggerEvent? add(int micros, double area) {
    final moving = area >= minArea;
    if (_recording) {
      if (moving) {
        _lastMotion = micros;
      }
      if (micros - _lastMotion >= quiet.inMicroseconds ||
          micros - _started >= maxLength.inMicroseconds) {
        return _stop(micros);
      }
      return null;
    }
    if (micros < _ignoreUntil || !moving) {
      _moving = 0;
      return null;
    }
    if (++_moving < startFrames) {
      return null;
    }
    _recording = true;
    _moving = 0;
    _started = micros;
    _lastMotion = micros;
    return TriggerEvent.start;
  }

  TriggerEvent _stop(int micros) {
    _recording = false;
    _ignoreUntil = micros + cooldown.inMicroseconds;
    return TriggerEvent.stop;
  }

  /// Ends a recording at once, e.g. when the camera is switched to
  /// standby. Returns [TriggerEvent.stop] if one was running.
  TriggerEvent? cancel(int micros) {
    _moving = 0;
    return _recording ? _stop(micros) : null;
  }
}
