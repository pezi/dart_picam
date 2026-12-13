// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:typed_data';

import 'package:flutter_pi_retro_camera/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every palette covers partial edge blocks', () {
    final src = Uint8List(7 * 5 * 4)..fillRange(0, 7 * 5 * 4, 255);
    for (final mode in Look.values) {
      final dst = Uint8List(src.length);
      stylise(src, dst, 7, 5, 3, mode);
      expect(dst.last, 255);
      expect(dst[0], greaterThan(0));
    }
  });
}
