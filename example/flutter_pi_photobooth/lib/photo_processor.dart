// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:dartcv4/dartcv.dart' as cv;

import 'filters.dart';

/// A finished photo: the file and its JPEG data.
class BoothPhoto {
  const BoothPhoto(this.path, this.jpeg);

  final String path;
  final Uint8List jpeg;
}

/// Turns the JPEG data of the camera into the final photo, in a background
/// isolate: applies [filter], combines four shots into a 2x2 sheet, and
/// writes the result to [path].
Future<BoothPhoto> developPhoto({
  required List<Uint8List> shots,
  required PhotoFilter filter,
  required String path,
  int quality = 90,
}) {
  final matrix = filter.isIdentity ? null : filter.bgrMatrix;
  return Isolate.run(() => _develop(shots, matrix, path, quality));
}

BoothPhoto _develop(
  List<Uint8List> shots,
  List<double>? matrix,
  String path,
  int quality,
) {
  File(path).parent.createSync(recursive: true);
  if (shots.length == 1 && matrix == null) {
    // nothing to change: keep the JPEG of the camera
    File(path).writeAsBytesSync(shots.single, flush: true);
    return BoothPhoto(path, shots.single);
  }

  final m = matrix == null
      ? null
      : cv.Mat.fromList(3, 4, cv.MatType.CV_32FC1, matrix);
  cv.Mat load(Uint8List jpeg) {
    final image = cv.imdecode(jpeg, cv.IMREAD_COLOR);
    if (image.isEmpty) {
      throw const FormatException('the camera did not deliver a JPEG image');
    }
    if (m == null) {
      return image;
    }
    final filtered = cv.transform(image, m);
    image.dispose();
    return filtered;
  }

  cv.Mat result;
  if (shots.length == 1) {
    result = load(shots.single);
  } else {
    result = _sheet([for (final shot in shots) load(shot)]);
  }
  m?.dispose();

  final params = cv.VecI32.fromList([cv.IMWRITE_JPEG_QUALITY, quality]);
  final (ok, jpeg) = cv.imencode('.jpg', result, params: params);
  params.dispose();
  result.dispose();
  if (!ok) {
    throw const FormatException('the photo could not be encoded');
  }
  File(path).writeAsBytesSync(jpeg, flush: true);
  return BoothPhoto(path, jpeg);
}

/// Four pictures as a 2x2 sheet with a white frame, about as large as one
/// of them. Disposes the pictures.
cv.Mat _sheet(List<cv.Mat> shots) {
  final width = shots.first.cols ~/ 2;
  final height = shots.first.rows ~/ 2;
  // half the gap between two pictures
  final gap = (width / 80).round().clamp(2, 40);
  final white = cv.Scalar(255, 255, 255, 0);
  final cells = <cv.Mat>[];
  for (final shot in shots) {
    final small = cv.resize(shot, (
      width,
      height,
    ), interpolation: cv.INTER_AREA);
    shot.dispose();
    cells.add(
      cv.copyMakeBorder(
        small,
        gap,
        gap,
        gap,
        gap,
        cv.BORDER_CONSTANT,
        value: white,
      ),
    );
    small.dispose();
  }
  final top = cv.hconcat(cells[0], cells[1]);
  final bottom = cv.hconcat(cells[2], cells[3]);
  final grid = cv.vconcat(top, bottom);
  final sheet = cv.copyMakeBorder(
    grid,
    gap,
    gap,
    gap,
    gap,
    cv.BORDER_CONSTANT,
    value: white,
  );
  for (final mat in [...cells, top, bottom, grid]) {
    mat.dispose();
  }
  white.dispose();
  return sheet;
}

/// The version of the OpenCV library in use.
String get openCvVersion => cv.openCvVersion();
