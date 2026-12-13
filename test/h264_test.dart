// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:typed_data';

import 'package:test/test.dart';

import 'hardware/util.dart';

void main() {
  test('multiple slices of an IDR picture count as one keyframe', () {
    // Both 3 and 4 byte start codes, with first_mb_in_slice 0, 1, 2 and 3.
    final data = Uint8List.fromList([
      ...[0, 0, 0, 1, 0x65, 0x80],
      for (final mb in [0x40, 0x60, 0x20]) ...[0, 0, 1, 0x65, mb],
      for (var i = 1; i < 90; i++) ...[0, 0, 1, 0x41, 0x80],
    ]);
    expect(h264FrameCount(data), 90);
    expect(h264FrameCount(data, idrOnly: true), 1);
  });
}
