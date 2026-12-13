// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:dartcv4/dartcv.dart' as cv;
import 'package:picam_demo_kit/picam_demo_kit.dart';

const Rgb clearFilm = (r: 255, g: 255, b: 255);

/// Map an unexposed film edge to black, then scale positive brightness.
List<double> filmMatrix(Rgb base, double ev) {
  final white = 255 * pow(2, ev).toDouble();
  return [
    -white / base.r,
    0,
    0,
    0,
    white,
    0,
    -white / base.g,
    0,
    0,
    white,
    0,
    0,
    -white / base.b,
    0,
    white,
    0,
    0,
    0,
    1,
    0,
  ];
}

cv.Mat _convert(cv.Mat image, Rgb base, double ev) {
  final m = filmMatrix(base, ev);
  // OpenCV uses BGR. Flutter's matrix uses RGBA.
  final transform = cv.Mat.fromList(3, 4, cv.MatType.CV_32FC1, [
    m[12],
    0.0,
    0.0,
    m[14],
    0.0,
    m[6],
    0.0,
    m[9],
    0.0,
    0.0,
    m[0],
    m[4],
  ]);
  try {
    return cv.transform(image, transform);
  } finally {
    transform.dispose();
  }
}

Future<Uint8List> positive(Uint8List jpeg, Rgb base, double ev) =>
    Isolate.run(() {
      final input = cv.imdecode(jpeg, cv.IMREAD_COLOR);
      try {
        if (input.isEmpty) throw const FormatException('Cannot decode photo');
        final result = _convert(input, base, ev);
        try {
          final (ok, bytes) = cv.imencode('.jpg', result);
          if (!ok) throw StateError('Cannot encode positive');
          return bytes;
        } finally {
          result.dispose();
        }
      } finally {
        input.dispose();
      }
    });

bool checkTransform() {
  final input = cv.Mat.fromList(1, 2, cv.MatType.CV_8UC3, [
    80,
    160,
    240,
    40,
    0,
    240,
  ]);
  final output = _convert(input, (r: 240, g: 160, b: 80), 0);
  final data = output.data;
  final ok =
      data[0] == 0 &&
      data[1] == 0 &&
      data[2] == 0 &&
      (data[3] - 128).abs() <= 1 &&
      data[4] == 255 &&
      data[5] == 0;
  output.dispose();
  input.dispose();
  return ok;
}
