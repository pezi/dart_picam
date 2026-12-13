// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  test(
    'lighten keeps individual peaks, decays and floors at current brightness',
    () {
      final out = Uint8List.fromList([200, 5, 120, 255]);
      final frame = Uint8List.fromList([20, 1, 210, 255]);
      lighten(out, frame, 0);
      expect(out, [200, 5, 210, 255]);
      lighten(out, frame, 8);
      expect(out, [192, 1, 210, 255]);
    },
  );
  test(
    'letterbox preserves RGB and maps sensor edges back from model space',
    () {
      final input = ModelInput(4, 2, 4);
      final rgba = Uint8List(32);
      rgba.setAll(0, [42, 77, 91, 255]);
      expect(input.rgb(rgba).sublist(9, 15), [0, 0, 0, 42, 77, 91]);
      expect(input.point(0, .25), Offset.zero);
      expect(input.point(1, .75), const Offset(1, 1));
      final portrait = ModelInput(2, 4, 4);
      expect(portrait.point(.25, 0), Offset.zero);
      expect(portrait.point(.75, 1), const Offset(1, 1));
    },
  );
  test('EfficientDet boxes use x and y correctly and discard padding and low scores', () {
    final input = ModelInput(640, 480, 320);
    final detectionsHere = detections(input, [
      Float32List.fromList([
        0,
        .25,
        .5,
        .75,
        0,
        0,
        .1,
        .25,
        0,
        0,
        1,
        1,
        0,
        0,
        1,
        1,
      ]),
      Float32List.fromList([16, 17, 0, 11]),
      Float32List.fromList([.75, .9, .2, .9]),
      Float32List.fromList([4]),
    ], .5);
    expect(detectionsHere.single.label, 'cat');
    expect(detectionsHere.single.rect, const Rect.fromLTRB(.25, 0, .75, .5));
  });
}
