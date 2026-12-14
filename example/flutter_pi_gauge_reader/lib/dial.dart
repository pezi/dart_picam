// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

const turn = 2 * pi;
const degree = pi / 180;
const view = Size(640, 480);

enum Needle { dark, light, red }

/// Geometry in camera pixels. Screen y increases downwards.
class Dial {
  Dial(
    this.center,
    this.low,
    this.high,
    this.clockwise,
    this.needle,
    this.minimum,
    this.maximum,
    this.unit,
  ) {
    for (final p in [center, low, ?high]) {
      if (!view.contains(p)) {
        throw const FormatException('Tap inside the picture.');
      }
    }
    if (radius < 60) {
      throw const FormatException('Move closer or tap farther from the pivot.');
    }
    if (high != null && ((high! - center).distance / radius - 1).abs() > .2) {
      throw const FormatException(
        'Tap both marks at the same distance from the pivot.',
      );
    }
    if (sweep.abs() < 15 * degree ||
        (high != null && sweep.abs() > 355 * degree)) {
      throw const FormatException('Check both marks or select Full turn.');
    }
    if (!minimum.isFinite ||
        !maximum.isFinite ||
        minimum >= maximum ||
        !units.contains(unit)) {
      throw const FormatException('Check the range and units.');
    }
  }

  static const units = [
    '°C',
    '°F',
    'bar',
    'psi',
    'kPa',
    'MPa',
    'kWh',
    'V',
    'A',
    '%',
    'rpm',
    '',
  ];
  final Offset center, low;
  final Offset? high; // null means one full revolution
  final bool clockwise;
  final Needle needle;
  final double minimum, maximum;
  final String unit;
  late final radius = (low - center).distance;
  late final start = (low - center).direction;
  late final double sweep =
      (clockwise ? 1 : -1) *
      (high == null
          ? turn
          : ((high! - center).direction - start) * (clockwise ? 1 : -1) % turn);

  double? fraction(double angle) {
    final delta = ((angle - start) * sweep.sign) % turn;
    if (delta <= sweep.abs()) return delta / sweep.abs();
    // Allow a small calibration error at either stop.
    if (turn - delta <= 2 * degree) return 0;
    if (delta - sweep.abs() <= 2 * degree) return 1;
    return null;
  }

  double value(double fraction) => minimum + fraction * (maximum - minimum);
  String format(double value) => value.toStringAsFixed(
    (2 - log(maximum - minimum) / ln10).ceil().clamp(0, 6),
  );

  Map<String, Object?> toJson() => {
    'center': [center.dx, center.dy],
    'low': [low.dx, low.dy],
    'high': high == null ? null : [high!.dx, high!.dy],
    'clockwise': clockwise,
    'needle': needle.name,
    'minimum': minimum,
    'maximum': maximum,
    'unit': unit,
  };

  factory Dial.fromJson(Map<String, dynamic> map) {
    Offset point(String name) {
      final p = map[name] as List;
      return Offset((p[0] as num).toDouble(), (p[1] as num).toDouble());
    }

    return Dial(
      point('center'),
      point('low'),
      map['high'] == null ? null : point('high'),
      map['clockwise'] as bool,
      Needle.values.byName(map['needle']),
      (map['minimum'] as num).toDouble(),
      (map['maximum'] as num).toDouble(),
      map['unit'] as String,
    );
  }
}

/// Compare each ray with both neighbours, avoiding the hub and outer scale.
/// Cache pixel indices so the per-frame work is bounded even on a Pi 3.
class NeedleDetector {
  NeedleDetector(this.dial) {
    for (var ray = 0; ray < _rays; ray++) {
      final direction = Offset.fromDirection(ray * turn / _rays);
      for (var i = 0; i < _samples; i++) {
        final p =
            dial.center +
            direction * (dial.radius * (.22 + .56 * i / (_samples - 1)));
        final x = p.dx.round(), y = p.dy.round();
        _offsets[ray * _samples + i] = x < 0 || y < 0 || x >= 640 || y >= 480
            ? -1
            : (640 * y + x) * 4;
      }
    }
  }
  final Dial dial;
  static const _rays = 720, _samples = 28;
  final _offsets = Int32List(_rays * _samples);
  final _signal = Int16List(_rays * _samples);
  final _scores = Int32List(_rays);

  /// Returns the fraction along the scale, or null for weak or competing rays.
  double? read(Uint8List rgba) {
    if (rgba.length != 640 * 480 * 4) {
      throw ArgumentError('Expected a VGA RGBA image');
    }
    for (var i = 0; i < _offsets.length; i++) {
      final p = _offsets[i];
      if (p < 0) {
        _signal[i] = -512;
        continue;
      }
      final r = rgba[p], g = rgba[p + 1], b = rgba[p + 2];
      final grey = (r + 2 * g + b) ~/ 4;
      _signal[i] = switch (dial.needle) {
        Needle.dark => 255 - grey,
        Needle.light => grey,
        Needle.red => max(0, r - max(g, b)),
      };
    }

    var peak = 0;
    for (var ray = 0; ray < _rays; ray++) {
      final left = (ray - 16) % _rays * _samples;
      final right = (ray + 16) % _rays * _samples;
      var hits = 0, score = 0;
      for (var i = 0; i < _samples; i++) {
        final background = max(_signal[left + i], _signal[right + i]);
        final contrast = _signal[ray * _samples + i] - background;
        if (background >= 0 && contrast >= 30) {
          score += min(120, contrast);
          hits++;
        }
      }
      _scores[ray] = hits >= 17 ? score : 0;
      if (_scores[ray] > _scores[peak]) peak = ray;
    }
    final best = _scores[peak];
    if (best < 850) return null;
    // A second long radial line could be a counterweight or a second hand.
    for (var i = 24; i <= _rays - 24; i++) {
      if (_scores[(peak + i) % _rays] > best * .78) return null;
    }
    var mass = 0, moment = 0;
    for (var i = -10; i <= 10; i++) {
      final weight = _scores[(peak + i) % _rays];
      mass += weight;
      moment += weight * i;
    }
    return dial.fraction((peak + moment / mass) * turn / _rays);
  }
}

/// Only report a reading after three nearby detections. Do not average across
/// the discontinuity between a full-turn dial's highest and lowest readings.
class Tracker {
  Tracker(this.dial);
  final Dial dial;
  final _recent = <double>[];
  double? update(double? fraction) {
    if (fraction == null) {
      _recent.clear();
      return null;
    }
    _recent.add(fraction);
    if (_recent.length > 3) _recent.removeAt(0);
    if (_recent.length < 3) return null;
    final ordered = [..._recent]..sort();
    return (ordered.last - ordered.first) * dial.sweep.abs() <= 5 * degree
        ? ordered[1]
        : null;
  }
}
