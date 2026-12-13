// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:typed_data';

import 'package:flutter_pi_quality_inspection/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'misplaced part highlights old and new locations, ignoring small noise',
    () {
      const w = 17, h = 9;
      final src = Uint8List(w * h * 4)..fillRange(0, w * h * 4, 12);
      final ref = Uint8List(w * h * 4);
      final result = Uint8List(w * h * 4);
      for (var y = 0; y < 8; y++) {
        ref.fillRange(y * w * 4, y * w * 4 + 32, 240);
        src.fillRange(y * w * 4 + 32, y * w * 4 + 64, 240);
      }
      expect(highlight(src, ref, result, w, h, 35), 2);
      expect(result[0], greaterThan(result[1]));
      expect(result[32], greaterThan(result[33]));
      expect(result[64], 12);
    },
  );
}
