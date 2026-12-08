// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:typed_data';

/// Brightness and colour of a picture, from a sample of its pixels.
class FrameStats {
  FrameStats(this.bins, this.red, this.green, this.blue, this.colour);

  /// Measures RGBA [pixels] of [width] x [height], using every [step]th
  /// pixel of every [step]th row.
  factory FrameStats.measure(
    Uint8List pixels,
    int width,
    int height, {
    int step = 4,
  }) {
    final bins = Uint32List(binCount);
    var r = 0, g = 0, b = 0, colour = 0, count = 0;
    for (var y = 0; y < height; y += step) {
      var i = y * width * 4;
      for (var x = 0; x < width; x += step, i += step * 4) {
        final pr = pixels[i], pg = pixels[i + 1], pb = pixels[i + 2];
        // Rec. 601 luma in integers
        bins[(pr * 77 + pg * 150 + pb * 29) >> 8 >> (8 - binBits)]++;
        r += pr;
        g += pg;
        b += pb;
        colour += (pr - pg).abs() + (pg - pb).abs();
        count++;
      }
    }
    return FrameStats(bins, r / count, g / count, b / count, colour / count);
  }

  static const int binBits = 6;
  static const int binCount = 1 << binBits;

  /// How many sampled pixels have a brightness in each of the 64 ranges.
  final Uint32List bins;

  /// Mean of the channels, 0 to 255.
  final double red;
  final double green;
  final double blue;

  /// Mean difference between the channels: 0 for a grey picture.
  final double colour;

  /// Mean brightness, 0 to 255.
  double get brightness => red * 0.299 + green * 0.587 + blue * 0.114;
}
