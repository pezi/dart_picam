// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dartcv4/dartcv.dart' as cv;

/// The four corners of a page in a picture, as shares of its width and
/// height (0 to 1): top left, top right, bottom right, bottom left.
typedef Quad = List<({double x, double y})>;

/// How the straightened page is saved.
enum ScanMode { colour, grey, blackWhite }

/// Looks for a page in [image] (grey, BGR or RGBA): the largest outline
/// with four corners that covers at least [minArea] of the picture.
///
/// The search runs on a copy of at most [workWidth] pixels width: first
/// along the edges in the picture, and if they give no four-sided outline,
/// along the border between bright and dark (a bright page on a dark
/// table).
Quad? findDocument(cv.Mat image, {double minArea = 0.12, int workWidth = 320}) {
  final scale = math.min(1.0, workWidth / image.cols);
  final width = (image.cols * scale).round();
  final height = (image.rows * scale).round();
  final small = scale < 1
      ? cv.resize(image, (width, height), interpolation: cv.INTER_AREA)
      : image.clone();
  final cv.Mat grey;
  if (small.channels == 1) {
    grey = small;
  } else {
    grey = cv.cvtColor(
      small,
      small.channels == 4 ? cv.COLOR_RGBA2GRAY : cv.COLOR_BGR2GRAY,
    );
    small.dispose();
  }
  final blurred = cv.gaussianBlur(grey, (5, 5), 0);
  grey.dispose();

  final kernel = cv.getStructuringElement(cv.MORPH_RECT, (3, 3));
  final edges = cv.canny(blurred, 50, 150);
  // closes small gaps in the outline
  final closed = cv.dilate(edges, kernel);
  edges.dispose();
  var quad = _largestQuad(closed, minArea);
  closed.dispose();
  if (quad == null) {
    final (_, mask) = cv.threshold(
      blurred,
      0,
      255,
      cv.THRESH_BINARY | cv.THRESH_OTSU,
    );
    // only a clear difference is a page on a table: a wall that is a
    // little brighter on one side also has a border between bright and dark
    final inverse = cv.bitwiseNOT(mask);
    final contrast =
        blurred.mean(mask: mask).val1 - blurred.mean(mask: inverse).val1;
    inverse.dispose();
    if (contrast >= 60) {
      quad = _largestQuad(mask, minArea);
    }
    mask.dispose();
  }
  kernel.dispose();
  blurred.dispose();
  return quad;
}

Quad? _largestQuad(cv.Mat binary, double minArea) {
  final (contours, hierarchy) = cv.findContours(
    binary,
    cv.RETR_LIST,
    cv.CHAIN_APPROX_SIMPLE,
  );
  final total = binary.cols * binary.rows;
  Quad? best;
  var bestArea = minArea * total;
  for (final contour in contours) {
    final area = cv.contourArea(contour);
    if (area <= bestArea) {
      continue;
    }
    final approx = cv.approxPolyDP(
      contour,
      0.02 * cv.arcLength(contour, true),
      true,
    );
    if (approx.length == 4 && cv.isContourConvex(approx)) {
      final quad = orderedCorners([
        for (final p in approx) (x: p.x / binary.cols, y: p.y / binary.rows),
      ]);
      if (_plausible(quad)) {
        bestArea = area;
        best = quad;
      }
    }
    approx.dispose();
  }
  contours.dispose();
  hierarchy.dispose();
  return best;
}

/// A page lies inside the picture and has corners that are roughly right
/// angles, also when it is seen at an angle.
bool _plausible(Quad q) {
  for (var i = 0; i < 4; i++) {
    final c = q[i], a = q[(i + 3) % 4], b = q[(i + 1) % 4];
    if (c.x < 0.01 || c.x > 0.99 || c.y < 0.01 || c.y > 0.99) {
      return false;
    }
    final ux = a.x - c.x, uy = a.y - c.y, vx = b.x - c.x, vy = b.y - c.y;
    final cos =
        (ux * vx + uy * vy) /
        (math.sqrt(ux * ux + uy * uy) * math.sqrt(vx * vx + vy * vy));
    // between 50 and 130 degrees
    if (cos.isNaN || cos.abs() > 0.643) {
      return false;
    }
  }
  return true;
}

/// Top left, top right, bottom right, bottom left. Clockwise around the
/// centre, so that every corner is used once however the page is turned.
Quad orderedCorners(Quad corners) {
  final cx = corners.fold(0.0, (sum, p) => sum + p.x) / corners.length;
  final cy = corners.fold(0.0, (sum, p) => sum + p.y) / corners.length;
  double angle(({double x, double y}) p) => math.atan2(p.y - cy, p.x - cx);
  final sorted = [...corners]..sort((a, b) => angle(a).compareTo(angle(b)));
  var first = 0;
  for (var i = 1; i < sorted.length; i++) {
    if (sorted[i].x + sorted[i].y < sorted[first].x + sorted[first].y) {
      first = i;
    }
  }
  return [...sorted.skip(first), ...sorted.take(first)];
}

/// Cuts the page [quad] out of [image] and makes it a rectangle.
cv.Mat straighten(cv.Mat image, Quad quad) {
  final corners = [
    for (final c in quad) (x: c.x * image.cols, y: c.y * image.rows),
  ];
  double distance(int a, int b) => math.sqrt(
    math.pow(corners[a].x - corners[b].x, 2) +
        math.pow(corners[a].y - corners[b].y, 2),
  );
  final width = math.max(distance(0, 1), distance(3, 2)).round();
  final height = math.max(distance(0, 3), distance(1, 2)).round();
  final from = cv.VecPoint2f.fromList([
    for (final c in corners) cv.Point2f(c.x, c.y),
  ]);
  final to = cv.VecPoint2f.fromList([
    cv.Point2f(0, 0),
    cv.Point2f(width - 1, 0),
    cv.Point2f(width - 1, height - 1),
    cv.Point2f(0, height - 1),
  ]);
  final transform = cv.getPerspectiveTransform2f(from, to);
  final warped = cv.warpPerspective(image, transform, (width, height));
  transform.dispose();
  from.dispose();
  to.dispose();
  // without the outermost pixels, where the table shows through
  final inset = math.max(2, math.max(width, height) ~/ 150);
  if (width <= 4 * inset || height <= 4 * inset) {
    return warped;
  }
  final inner = warped.region(
    cv.Rect(inset, inset, width - 2 * inset, height - 2 * inset),
  );
  final page = inner.clone();
  inner.dispose();
  warped.dispose();
  return page;
}

/// [page] (BGR) as it is saved in [mode]. Returns a new image.
cv.Mat enhance(cv.Mat page, ScanMode mode) {
  if (mode == ScanMode.colour) {
    return page.clone();
  }
  final grey = cv.cvtColor(page, cv.COLOR_BGR2GRAY);
  if (mode == ScanMode.grey) {
    // the darkest pixel black, the brightest white
    final stretched = cv.Mat.empty();
    cv.normalize(
      grey,
      stretched,
      alpha: 0,
      beta: 255,
      normType: cv.NORM_MINMAX,
    );
    grey.dispose();
    return stretched;
  }
  // black and white: every pixel against its neighbourhood, which also
  // removes shadows
  final block = (math.max(page.cols, page.rows) ~/ 30) | 1;
  final result = cv.adaptiveThreshold(
    grey,
    255,
    cv.ADAPTIVE_THRESH_GAUSSIAN_C,
    cv.THRESH_BINARY,
    math.max(block, 11),
    15,
  );
  grey.dispose();
  return result;
}

/// A finished scan.
class Scan {
  const Scan(this.path, this.jpeg, this.width, this.height, this.quad);

  final String path;
  final Uint8List jpeg;
  final int width;
  final int height;

  /// Where the page was found in the photo, `null` if none was found and
  /// the whole photo was used.
  final Quad? quad;
}

/// Finds the page in the photo [jpeg], straightens it, and saves it in
/// [mode] as [path]. Runs in a background isolate.
Future<Scan> scanPhoto(Uint8List jpeg, ScanMode mode, String path) =>
    Isolate.run(() => _scan(jpeg, mode, path));

Scan _scan(Uint8List jpeg, ScanMode mode, String path) {
  final photo = cv.imdecode(jpeg, cv.IMREAD_COLOR);
  if (photo.isEmpty) {
    throw const FormatException('the camera did not deliver a JPEG image');
  }
  final quad = findDocument(photo, workWidth: 640);
  final page = quad == null ? photo : straighten(photo, quad);
  final result = enhance(page, mode);
  if (quad != null) {
    page.dispose();
  }
  photo.dispose();
  final params = cv.VecI32.fromList([cv.IMWRITE_JPEG_QUALITY, 90]);
  final (ok, bytes) = cv.imencode('.jpg', result, params: params);
  params.dispose();
  final scan = Scan(path, bytes, result.cols, result.rows, quad);
  result.dispose();
  if (!ok) {
    throw const FormatException('the scan could not be encoded');
  }
  File(path).parent.createSync(recursive: true);
  // an older scan with this name stays whole when the disk is full
  final temp = File('$path.part');
  try {
    temp.writeAsBytesSync(bytes, flush: true);
    temp.renameSync(path);
  } catch (_) {
    if (temp.existsSync()) {
      temp.deleteSync();
    }
    rethrow;
  }
  return scan;
}

/// A drawn photo for tests: a white page with dark lines, seen at an
/// angle on a dark table. Returns the JPEG data and the corners.
(Uint8List, Quad) drawnPhoto({int width = 1600, int height = 1200}) {
  const Quad quad = [
    (x: 0.19, y: 0.17),
    (x: 0.78, y: 0.22),
    (x: 0.74, y: 0.83),
    (x: 0.15, y: 0.75),
  ];
  final image = cv.Mat.fromScalar(
    height,
    width,
    cv.MatType.CV_8UC3,
    cv.Scalar(70, 60, 50, 0),
  );
  cv.Point at(double u, double v) {
    // a point on the page: u along its top edge, v down its side
    final top = (
      x: quad[0].x + (quad[1].x - quad[0].x) * u,
      y: quad[0].y + (quad[1].y - quad[0].y) * u,
    );
    final bottom = (
      x: quad[3].x + (quad[2].x - quad[3].x) * u,
      y: quad[3].y + (quad[2].y - quad[3].y) * u,
    );
    return cv.Point(
      ((top.x + (bottom.x - top.x) * v) * width).round(),
      ((top.y + (bottom.y - top.y) * v) * height).round(),
    );
  }

  final outline = cv.VecVecPoint.fromList([
    [at(0, 0), at(1, 0), at(1, 1), at(0, 1)],
  ]);
  cv.fillPoly(image, outline, cv.Scalar(235, 240, 240, 0));
  outline.dispose();
  // lines of "text"
  for (var i = 1; i <= 12; i++) {
    cv.line(
      image,
      at(0.1, i / 14),
      at(i.isEven ? 0.9 : 0.7, i / 14),
      cv.Scalar(40, 40, 40, 0),
      thickness: 6,
      lineType: cv.LINE_AA,
    );
  }
  final (_, jpeg) = cv.imencode('.jpg', image);
  image.dispose();
  return (jpeg, quad);
}

/// Mean brightness (0 to 255) of a JPEG image.
double meanBrightness(Uint8List jpeg) {
  final image = cv.imdecode(jpeg, cv.IMREAD_GRAYSCALE);
  final mean = image.mean().val1;
  image.dispose();
  return mean;
}

/// Version of the OpenCV library in use.
String get openCvVersion => cv.openCvVersion();
