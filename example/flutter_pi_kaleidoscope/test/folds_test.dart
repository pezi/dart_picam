// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:math';

import 'package:flutter_pi_kaleidoscope/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('opposite edges reflect even with source in a corner', () {
    for (final n in [4, 6, 8, 12]) {
      final map = folds(40, 30, Offset.zero, n, pi / 6);
      for (var i = 0; i < map.length; i++) {
        expect(map[i], inInclusiveRange(0, 40 * 30 * 4 - 4));
        expect(map[i] % 4, 0);
        expect(map[i], map[(29 - i ~/ 40) * 40 + i % 40]);
      }
    }
  });
}
