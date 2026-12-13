// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:typed_data';

import 'package:flutter_pi_plant_monitor/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('coverage and colour survive logging and days with no leaves', () {
    final date = DateTime(2026, 1, 1);
    final blank = measure(Uint8List(8), date);
    expect(blank.cover, 0);
    final leaf = measure(
      Uint8List.fromList([20, 120, 15, 255, 140, 130, 125, 255]),
      date.add(const Duration(days: 7)),
    );
    expect(leaf.cover, 50);
    expect(Reading.parse(leaf.csv)?.green, 120);
    expect(Reading.parse(leaf.csv)?.time.difference(blank.time).inDays, 7);
    expect(Reading.parse('truncated,record'), isNull);
  });
}
