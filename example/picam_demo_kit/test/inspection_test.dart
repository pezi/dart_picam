// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  final pixels = Uint8List.fromList([
    255,
    0,
    0,
    255,
    0,
    255,
    0,
    255,
    100,
    150,
    200,
    255,
    0,
    0,
    255,
    255,
    0,
    0,
    0,
    255,
    12,
    24,
    36,
    255,
  ]);

  test('sample at the edge includes only pixels inside the patch', () {
    expect(sampleRgb(pixels, 3, 2, Offset.zero, radius: 1), (
      r: 64,
      g: 64,
      b: 64,
    ));
    expect(sampleRgb(pixels, 3, 2, const Offset(1, 1), radius: 0), (
      r: 12,
      g: 24,
      b: 36,
    ));
    expect(sampleRgb(pixels, 3, 2, const Offset(.5, .2), radius: 0), (
      r: 0,
      g: 255,
      b: 0,
    ));
  });

  test('panning never exposes the outside of the frame', () {
    const outside = Offset(-2, 3);
    expect(InspectionState.clampCentre(outside, 1), const Offset(.5, .5));
    expect(InspectionState.clampCentre(outside, 4), const Offset(.125, .875));
    const valid = Offset(.35, .75);
    expect(InspectionState.clampCentre(valid, 2), valid);
  });
}
