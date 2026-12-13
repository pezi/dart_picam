// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:dartcv4/dartcv.dart' as cv;

class Outline {
  const Outline(this.points, this.length, this.width);

  final List<Offset> points;
  final double length, width;

  /// Use both sides of the reference. Reject the wrong shape or a
  /// substantially tilted surface instead of reporting a spurious scale.
  double? scaleFor(double longMm, double shortMm) {
    final x = longMm / length, y = shortMm / width;
    if ((x - y).abs() > .04 * math.min(x, y)) return null;
    return (x + y) / 2;
  }
}

/// One isolated rectangle, light on dark or dark on light. The camera must
/// look straight down. A rotated bounding box still works if the parcel turns.
Outline? findOutline(Uint8List rgba, int width, int height) {
  final image = cv.Mat.fromList(height, width, cv.MatType.CV_8UC4, rgba);
  final grey = cv.cvtColor(image, cv.COLOR_RGBA2GRAY);
  image.dispose();
  final blurred = cv.gaussianBlur(grey, (5, 5), 0);
  grey.dispose();
  final (_, mask) = cv.threshold(
    blurred,
    0,
    255,
    cv.THRESH_BINARY | cv.THRESH_OTSU,
  );
  final inverse = cv.bitwiseNOT(mask);
  try {
    final contrast =
        blurred.mean(mask: mask).val1 - blurred.mean(mask: inverse).val1;
    if (contrast < 35) return null;
    final light = _largest(mask);
    final dark = _largest(inverse);
    if (light == null) return dark;
    if (dark == null) return light;
    return light.length * light.width > dark.length * dark.width ? light : dark;
  } finally {
    blurred.dispose();
    mask.dispose();
    inverse.dispose();
  }
}

Outline? _largest(cv.Mat mask) {
  final (contours, hierarchy) = cv.findContours(
    mask,
    cv.RETR_EXTERNAL,
    cv.CHAIN_APPROX_SIMPLE,
  );
  try {
    final w = mask.cols, h = mask.rows;
    var bestArea = w * h * .025;
    Outline? best;
    for (final contour in contours) {
      final area = cv.contourArea(contour);
      if (area < bestArea) continue;
      final rect = cv.minAreaRect(contour);
      final corners = rect.points;
      try {
        final pixels = [for (final c in corners) Offset(c.x, c.y)];
        if (pixels.any(
          (p) => p.dx < 3 || p.dy < 3 || p.dx > w - 4 || p.dy > h - 4,
        )) {
          continue;
        }
        final a = (pixels[0] - pixels[1]).distance;
        final b = (pixels[1] - pixels[2]).distance;
        if (math.min(a, b) < 25 || area < .90 * a * b) continue;
        best = Outline(
          [for (final p in pixels) Offset(p.dx / w, p.dy / h)],
          math.max(a, b),
          math.min(a, b),
        );
        bestArea = area;
      } finally {
        corners.dispose();
        rect.dispose();
      }
    }
    return best;
  } finally {
    contours.dispose();
    hierarchy.dispose();
  }
}
