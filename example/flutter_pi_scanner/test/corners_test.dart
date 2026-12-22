// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:math' as math;

import 'package:flutter_pi_scanner/document_finder.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // an A4 page in the middle of a 4:3 picture, in shares of the picture
  Quad page(int degrees) {
    final a = degrees * math.pi / 180;
    return [
      for (final (x, y) in [(-105, -148), (105, -148), (105, 148), (-105, 148)])
        (
          x: 0.5 + (x * math.cos(a) - y * math.sin(a)) / 640,
          y: 0.5 + (x * math.sin(a) + y * math.cos(a)) / 480,
        ),
    ];
  }

  test('an upright page keeps its corners, in whatever order they come', () {
    final upright = page(0);
    for (final order in [
      [0, 1, 2, 3],
      [2, 3, 0, 1],
      [3, 2, 1, 0],
      [1, 3, 0, 2],
    ]) {
      expect(orderedCorners([for (final i in order) upright[i]]), upright);
    }
  });

  test('every corner is used once, clockwise, at any angle', () {
    for (var degrees = 0; degrees < 360; degrees++) {
      final quad = page(degrees);
      final ordered = orderedCorners(quad.reversed.toList());
      expect(ordered.toSet(), quad.toSet(), reason: '$degrees degrees');
      final first = quad.indexOf(ordered.first);
      for (var i = 0; i < 4; i++) {
        expect(ordered[i], quad[(first + i) % 4], reason: '$degrees degrees');
      }
    }
  });
}
