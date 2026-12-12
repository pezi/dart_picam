// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// Draws codes the way a camera sees them, for the unit tests and the self
// test: there is no code in front of the camera on command. This file does
// not use Flutter.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:zxing_lib/zxing.dart';

import 'code_reader.dart';

/// A drawn picture of a code, like a frame of the camera.
class TestFrame {
  TestFrame(this.rgba, this.width, this.height, this.corners);

  /// [height] lines of [width] RGBA quadruples.
  final Uint8List rgba;
  final int width;
  final int height;

  /// The corners of the code without its white border, as shares of the
  /// width and height of the picture: top left, top right, bottom right
  /// and bottom left of the code as it was drawn before it was turned.
  final List<({double x, double y})> corners;
}

/// Codes for the tests: one of every format the app reads, with contents
/// of every kind the result card knows.
abstract final class TestCodes {
  static const wifi = (
    r'WIFI:T:WPA;S:Demo Net;P:pass\;word 42;;',
    CodeFormat.qr,
  );
  static const web = ('https://pub.dev/packages/dart_picam', CodeFormat.qr);
  static const contact = (
    'BEGIN:VCARD\nVERSION:3.0\nN:Lovelace;Ada\nFN:Ada Lovelace\n'
        'ORG:Analytical Engines\nTEL:+44 20 7946 0018\n'
        'EMAIL:ada@example.org\nEND:VCARD',
    CodeFormat.qr,
  );
  static const dataMatrix = ('Data Matrix 0312', CodeFormat.dataMatrix);
  static const aztec = ('Aztec code 42', CodeFormat.aztec);
  static const pdf417 = (
    'PDF417 holds a longer text in rows',
    CodeFormat.pdf417,
  );

  /// A product number from the range GS1 uses in its examples.
  static const ean13 = ('4012345678901', CodeFormat.ean13);

  /// A book: EAN-13 numbers that begin with 978 or 979 are ISBNs.
  static const isbn = ('9780306406157', CodeFormat.ean13);
  static const ean8 = ('40123455', CodeFormat.ean8);
  static const upcA = ('036000291452', CodeFormat.upcA);
  static const upcE = ('01234565', CodeFormat.upcE);
  static const code128 = ('PICAM-0312', CodeFormat.code128);
  static const code39 = ('DART PICAM', CodeFormat.code39);
  static const code93 = ('CODE 93', CodeFormat.code93);
  static const itf = ('00123456789012', CodeFormat.itf);
  static const codabar = ('40156', CodeFormat.codabar);

  /// One code of every format.
  static const everyFormat = [
    wifi,
    dataMatrix,
    aztec,
    pdf417,
    ean13,
    ean8,
    upcA,
    upcE,
    code128,
    code39,
    code93,
    itf,
    codabar,
  ];
}

/// Draws the code for [text] in [format] as a camera would see it: on a
/// white label on a grey table that is brighter on one side, a little
/// out of focus, with the noise of a sensor.
///
/// A module of the code, its smallest square or thinnest bar, is [module]
/// pixels wide. The code is turned clockwise by [angle] degrees around
/// its centre, which is at the shares [centreX] and [centreY] of the
/// picture. [blur] is the number of times the picture is softened, [noise]
/// the largest change of a grey value, the same for every [seed].
TestFrame drawCode(
  String text,
  CodeFormat format, {
  int width = 1280,
  int height = 960,
  double module = 4,
  double angle = 0,
  double centreX = 0.5,
  double centreY = 0.5,
  int blur = 1,
  int noise = 6,
  int seed = 7,
}) {
  final matrix = MultiFormatWriter().encode(
    text,
    format.zxing,
    0,
    format.isBarcode ? 1 : 0,
    const EncodeHint(margin: 0),
  );
  final columns = matrix.width;
  // the bars of a barcode are about half as high as the code is wide
  final rows = format.isBarcode ? math.max(24, columns ~/ 2) : matrix.height;
  bool black(int column, int row) =>
      matrix.get(column, format.isBarcode ? 0 : row);
  // the white border a reader needs around a code, in modules
  final border = format.isBarcode ? 12 : 5;

  final radians = angle * math.pi / 180;
  final cos = math.cos(radians), sin = math.sin(radians);
  final cx = centreX * width, cy = centreY * height;

  // the place in the picture of a point of the code, counted in modules
  // from its top left corner
  ({double x, double y}) place(double column, double row) {
    final dx = (column - columns / 2) * module;
    final dy = (row - rows / 2) * module;
    return (x: cx + dx * cos - dy * sin, y: cy + dx * sin + dy * cos);
  }

  final label = [
    place(-border.toDouble(), -border.toDouble()),
    place(columns + border.toDouble(), -border.toDouble()),
    place(columns + border.toDouble(), rows + border.toDouble()),
    place(-border.toDouble(), rows + border.toDouble()),
  ];
  final left = label.map((p) => p.x).reduce(math.min).floor() - 1;
  final right = label.map((p) => p.x).reduce(math.max).ceil() + 1;
  final top = label.map((p) => p.y).reduce(math.min).floor() - 1;
  final bottom = label.map((p) => p.y).reduce(math.max).ceil() + 1;

  const paper = 235, ink = 25;
  final grey = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      // the table, brighter towards the right
      var value = 130.0 + 45.0 * x / width;
      if (x >= left && x <= right && y >= top && y <= bottom) {
        // four samples per pixel, as the lens mixes neighbours
        var sum = 0.0;
        for (var sample = 0; sample < 4; sample++) {
          final px = x + 0.25 + 0.5 * (sample & 1) - cx;
          final py = y + 0.25 + 0.5 * (sample >> 1) - cy;
          final column = (px * cos + py * sin) / module + columns / 2;
          final row = (-px * sin + py * cos) / module + rows / 2;
          if (column < -border ||
              column >= columns + border ||
              row < -border ||
              row >= rows + border) {
            sum += value;
          } else if (column < 0 ||
              column >= columns ||
              row < 0 ||
              row >= rows) {
            sum += paper;
          } else {
            sum += black(column.floor(), row.floor()) ? ink : paper;
          }
        }
        value = sum / 4;
      }
      grey[y * width + x] = value.round();
    }
  }

  for (var pass = 0; pass < blur; pass++) {
    _soften(grey, width, height);
  }

  final random = math.Random(seed);
  final rgba = Uint8List(width * height * 4);
  for (var i = 0, j = 0; i < grey.length; i++, j += 4) {
    final value = noise == 0
        ? grey[i]
        : (grey[i] + random.nextInt(2 * noise + 1) - noise).clamp(0, 255);
    rgba[j] = value;
    rgba[j + 1] = value;
    rgba[j + 2] = value;
    rgba[j + 3] = 255;
  }

  ({double x, double y}) share(double column, double row) {
    final p = place(column, row);
    return (x: p.x / width, y: p.y / height);
  }

  return TestFrame(rgba, width, height, [
    share(0, 0),
    share(columns.toDouble(), 0),
    share(columns.toDouble(), rows.toDouble()),
    share(0, rows.toDouble()),
  ]);
}

/// Every pixel becomes the mean of itself and its eight neighbours.
void _soften(Uint8List grey, int width, int height) {
  final source = Uint8List.fromList(grey);
  for (var y = 1; y < height - 1; y++) {
    for (var x = 1; x < width - 1; x++) {
      final i = y * width + x;
      final sum =
          source[i - width - 1] +
          source[i - width] +
          source[i - width + 1] +
          source[i - 1] +
          source[i] +
          source[i + 1] +
          source[i + width - 1] +
          source[i + width] +
          source[i + width + 1];
      grey[i] = (sum + 4) ~/ 9;
    }
  }
}
