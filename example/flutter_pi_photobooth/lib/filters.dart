// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

/// A look for the photo: a linear colour transform.
///
/// The same twelve numbers are used for the live picture (as a Flutter
/// colour matrix) and for the saved photo (as an OpenCV transform), so the
/// photo looks like the preview.
class PhotoFilter {
  const PhotoFilter(this.id, this.name, this.matrix);

  /// Short name for settings and logs.
  final String id;

  /// Name shown on the screen.
  final String name;

  /// Three rows (red, green, blue output) of four numbers: the factors for
  /// the red, green and blue input and an offset in 0..255. `null` leaves
  /// the picture as it is.
  final List<double>? matrix;

  bool get isIdentity => matrix == null;

  /// The 5x4 matrix for `ColorFilter.matrix` (RGBA rows).
  List<double> get flutterMatrix {
    final m = matrix ?? _identity;
    return [
      m[0], m[1], m[2], 0, m[3], //
      m[4], m[5], m[6], 0, m[7],
      m[8], m[9], m[10], 0, m[11],
      0, 0, 0, 1, 0,
    ];
  }

  /// The 3x4 matrix for `cv.transform` on a BGR image.
  List<double> get bgrMatrix {
    final m = matrix ?? _identity;
    return [
      m[10], m[9], m[8], m[11], // blue out from b, g, r
      m[6], m[5], m[4], m[7],
      m[2], m[1], m[0], m[3],
    ];
  }

  static const List<double> _identity = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0];

  @override
  String toString() => id;
}

// Rec. 709 luma
const double _lr = 0.2126, _lg = 0.7152, _lb = 0.0722;

List<double> _saturation(double s, {double gain = 1, double offset = 0}) {
  final a = (1 - s) * gain;
  return [
    a * _lr + s * gain, a * _lg, a * _lb, offset, //
    a * _lr, a * _lg + s * gain, a * _lb, offset,
    a * _lr, a * _lg, a * _lb + s * gain, offset,
  ];
}

/// The looks offered by the photobooth.
final List<PhotoFilter> photoFilters = [
  const PhotoFilter('original', 'Original', null),
  PhotoFilter('mono', 'Black & white', _saturation(0, gain: 1.08, offset: -6)),
  const PhotoFilter('sepia', 'Sepia', [
    0.393, 0.769, 0.189, 0, //
    0.349, 0.686, 0.168, 0,
    0.272, 0.534, 0.131, 0,
  ]),
  const PhotoFilter('warm', 'Warm', [
    1.10, 0.04, 0, 4, //
    0, 1.02, 0, 2,
    0, 0, 0.84, 0,
  ]),
  PhotoFilter('vivid', 'Vivid', _saturation(1.45, gain: 1.06, offset: -8)),
];

/// The filter with [id], or the original.
PhotoFilter filterById(String? id) => photoFilters.firstWhere(
  (f) => f.id == id,
  orElse: () => photoFilters.first,
);
