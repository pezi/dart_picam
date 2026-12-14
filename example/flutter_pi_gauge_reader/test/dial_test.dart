// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_pi_gauge_reader/dial.dart';
import 'package:flutter_test/flutter_test.dart';

const center = Offset(348, 216);

Dial gauge({
  Needle needle = Needle.dark,
  bool clockwise = true,
  bool full = false,
}) => Dial(
  center,
  center + const Offset(-120, 120),
  full ? null : center + const Offset(120, 120),
  clockwise,
  needle,
  -20,
  80,
  '°C',
);

/// Draw independent, noisy test pixels with a brightness gradient and outer
/// scale. Angle zero points right, as in the camera image.
Uint8List scene(
  List<double> angles, {
  Needle needle = Needle.dark,
  int contrast = 180,
}) {
  final rng = Random(42);
  final directions = angles
      .map((a) => Offset.fromDirection(a * degree))
      .toList();
  final pixels = Uint8List(640 * 480 * 4);
  for (var y = 0; y < 480; y++) {
    for (var x = 0; x < 640; x++) {
      final dx = x - center.dx, dy = y - center.dy;
      final r = sqrt(dx * dx + dy * dy);
      final ink =
          r < 17 ||
          (r > 145 && r < 166 && (atan2(dy, dx) / degree) % 6 < 1.5) ||
          r < 137 &&
              directions.any(
                (v) =>
                    v.dx * dx + v.dy * dy > 0 &&
                    (v.dx * dy - v.dy * dx).abs() <= 2,
              );
      final noise = rng.nextInt(13) - 6 + x ~/ 32;
      final level = (ink ? contrast : 0);
      final grey = needle == Needle.light ? 24 + level : 215 - level;
      final offset = 4 * (y * 640 + x);
      pixels[offset] = noise + (needle == Needle.red && ink ? 210 : grey);
      pixels[offset + 1] = pixels[offset + 2] = noise + grey;
      pixels[offset + 3] = 255;
    }
  }
  return pixels;
}

void main() {
  test('clockwise arc crosses zero and maps signed endpoints', () {
    final d = gauge();
    expect(d.sweep / degree, closeTo(270, 1e-8));
    expect(d.value(d.fraction(-90 * degree)!), closeTo(30, 1e-8));
    expect(d.fraction(134 * degree), 0);
    expect(d.fraction(46 * degree), 1);
    expect(d.fraction(90 * degree), isNull);
  });
  test('reverse arc, full revolution and calibration round trip', () {
    final d = gauge(clockwise: false);
    expect(d.fraction(90 * degree), closeTo(.5, 1e-8));
    expect(d.fraction(270 * degree), isNull);
    final full = gauge(full: true, clockwise: false);
    final loaded = Dial.fromJson(full.toJson());
    expect(loaded.fraction(225 * degree), closeTo(.75, 1e-8));
    expect(loaded.fraction(135 * degree), 0);
    expect(loaded.toJson(), full.toJson());
  });
  test('invalid marks and ranges are rejected', () {
    for (final invalid in [
      {'minimum': 80},
      {'maximum': double.infinity},
      {
        'center': [-2, 220],
      },
      {
        'low': [350, 216],
      },
      {
        'high': [350, 216],
      },
      {
        'high': [228, 336],
      },
    ]) {
      expect(
        () => Dial.fromJson({...gauge().toJson(), ...invalid}),
        throwsFormatException,
      );
    }
  });
  for (final needle in Needle.values) {
    test(
      'tracks ${needle.name} hand with noise, ticks and a lighting gradient',
      () {
        final detector = NeedleDetector(gauge(needle: needle));
        for (final angle in [
          135.0,
          164.5,
          246.25,
          270.0,
          359.7,
          0.0,
          37.25,
          45.0,
        ]) {
          final value = detector.read(scene([angle], needle: needle));
          expect(
            value,
            closeTo(((angle - 135) % 360) / 270, .004),
            reason: 'angle $angle',
          );
        }
      },
    );
  }
  test('rejects short ticks, competing hands, low contrast and dead arc', () {
    final detector = NeedleDetector(gauge());
    expect(detector.read(scene([])), isNull);
    expect(detector.read(scene([0, 180])), isNull);
    expect(detector.read(scene([245], contrast: 15)), isNull);
    expect(detector.read(scene([90])), isNull);
    expect(
      NeedleDetector(gauge(needle: Needle.red)).read(scene([250])),
      isNull,
    );
  });
  test(
    'three consecutive samples required after loss, jumps and wraparound',
    () {
      final tracker = Tracker(gauge(full: true));
      expect(tracker.update(.999), isNull);
      expect(tracker.update(.001), isNull);
      expect(tracker.update(.002), isNull);
      expect(tracker.update(.003), .002);
      expect(tracker.update(null), isNull);
      expect(tracker.update(.003), isNull);
      expect(tracker.update(.003), isNull);
      expect(tracker.update(.7), isNull);
    },
  );
}
