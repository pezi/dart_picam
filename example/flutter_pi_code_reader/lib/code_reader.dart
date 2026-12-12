// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// Reads QR codes and barcodes in camera frames with zxing_lib, the port of
// ZXing to Dart. This file does not use Flutter.

import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:zxing_lib/common.dart';
import 'package:zxing_lib/qrcode.dart' show FinderPattern;
import 'package:zxing_lib/zxing.dart';

/// The kinds of code the reader knows.
enum CodeFormat {
  qr('QR code', BarcodeFormat.qrCode),
  dataMatrix('Data Matrix', BarcodeFormat.dataMatrix),
  aztec('Aztec', BarcodeFormat.aztec),
  pdf417('PDF417', BarcodeFormat.pdf417),
  ean13('EAN-13', BarcodeFormat.ean13, isBarcode: true),
  ean8('EAN-8', BarcodeFormat.ean8, isBarcode: true),
  upcA('UPC-A', BarcodeFormat.upcA, isBarcode: true),
  upcE('UPC-E', BarcodeFormat.upcE, isBarcode: true),
  code128('Code 128', BarcodeFormat.code128, isBarcode: true),
  code39('Code 39', BarcodeFormat.code39, isBarcode: true, isWeak: true),
  code93('Code 93', BarcodeFormat.code93, isBarcode: true),
  itf('ITF', BarcodeFormat.itf, isBarcode: true, isWeak: true),
  codabar('Codabar', BarcodeFormat.codabar, isBarcode: true, isWeak: true);

  const CodeFormat(
    this.label,
    this.zxing, {
    this.isBarcode = false,
    this.isWeak = false,
  });

  /// The name for the screen.
  final String label;

  /// The format in zxing_lib.
  final BarcodeFormat zxing;

  /// Bars in one direction, read along a line; the others are read as a
  /// picture.
  final bool isBarcode;

  /// A format without a check that deserves the name: a pattern in the
  /// picture is now and then taken for such a code. The app shows one only
  /// when two scans in a row agree.
  final bool isWeak;

  /// What is looked for when nothing else is asked for: every format but
  /// Aztec, which zxing_lib reads only when the code lies straight in the
  /// middle of the picture.
  static Set<CodeFormat> get defaults =>
      values.where((f) => f != aztec).toSet();

  /// `qr,ean13,code128` as a set of formats; unknown names are in the
  /// second value.
  static (Set<CodeFormat>, List<String>) parseList(String list) {
    final formats = <CodeFormat>{};
    final unknown = <String>[];
    for (final part in list.split(',')) {
      final name = part.trim().toLowerCase().replaceAll(RegExp('[-_ ]'), '');
      if (name.isEmpty) {
        continue;
      }
      final format = CodeFormat.values
          .where((f) => f.name.toLowerCase() == name)
          .firstOrNull;
      if (format == null) {
        unknown.add(part.trim());
      } else {
        formats.add(format);
      }
    }
    return (formats, unknown);
  }
}

/// A code that was read in a picture.
class ScannedCode {
  const ScannedCode(
    this.text,
    this.format,
    this.outline, {
    this.upright = false,
  });

  /// What the code holds.
  final String text;

  final CodeFormat format;

  /// Where the code is, as shares of the width and height of the picture
  /// (0 to 1): the corners of a two-dimensional code in the order around
  /// it, or both ends of the line on which a barcode was read.
  final List<({double x, double y})> outline;

  /// A barcode with its bars lying across, read in the picture turned by
  /// 90 degrees.
  final bool upright;

  /// Whether [other] is the same code, wherever it is in the picture.
  bool sameAs(ScannedCode? other) =>
      other != null && other.format == format && other.text == text;

  @override
  String toString() => '${format.label} with ${text.length} characters';
}

/// The grey values of an RGBA picture, one byte per pixel.
Uint8List greyOf(Uint8List rgba, int width, int height) {
  final grey = Uint8List(width * height);
  for (var i = 0, j = 0; i < grey.length; i++, j += 4) {
    // green counts twice, as it does for the eye
    grey[i] = (rgba[j] + (rgba[j + 1] << 1) + rgba[j + 2]) >> 2;
  }
  return grey;
}

/// Looks for one code in grey pictures.
///
/// What zxing_lib finds, measured with drawn codes (see the README):
///
/// * QR codes and PDF417 anywhere in the picture; QR codes at any angle.
/// * Data Matrix and Aztec only when the code covers the middle of the
///   picture. Data Matrix is not read when it is turned by about 45
///   degrees, Aztec only when it lies straight.
/// * Barcodes along 15 lines across the middle half of the picture, first
///   from left to right and then from top to bottom: a barcode has to
///   cross the middle of the picture and to lie roughly along one of its
///   sides.
///
/// A code is not read in every picture. Every scan therefore looks along
/// other lines than the one before, and a code that is held in front of a
/// camera is read in one of the next pictures.
class CodeDecoder {
  /// [formats] are the formats to look for, by default
  /// [CodeFormat.defaults].
  CodeDecoder({Set<CodeFormat>? formats})
    : formats = formats == null || formats.isEmpty
          ? CodeFormat.defaults
          : formats {
    _all.setHints(
      DecodeHint(possibleFormats: [for (final f in this.formats) f.zxing]),
    );
    final barcodes = [
      for (final f in this.formats)
        if (f.isBarcode) f.zxing,
    ];
    if (barcodes.isNotEmpty) {
      _turned = MultiFormatReader()
        ..setHints(DecodeHint(possibleFormats: barcodes));
    }
  }

  /// The formats looked for.
  final Set<CodeFormat> formats;

  final MultiFormatReader _all = MultiFormatReader();
  MultiFormatReader? _turned;

  /// How often the decoder failed in a way it should not, since the start.
  int errors = 0;

  int _scans = 0;

  /// The code in the picture [grey] of [width] x [height] bytes, if one
  /// was read.
  ScannedCode? read(Uint8List grey, int width, int height) {
    // The lines zxing_lib looks along are at fixed places of the picture
    // it is given. Leaving out a few lines at the top, other ones in each
    // of four scans, moves them: 51 of 60 drawn product barcodes were read
    // within four scans of the same picture, 38 in the first.
    final step = _scans++ % 4;
    final top = step * (height ~/ 60);
    final found = _decode(
      _all,
      PlanarYUVLuminanceSource(
        grey,
        width,
        height,
        top: top,
        height: height - top,
      ),
    );
    if (found != null) {
      return _code(found, width, height, skipped: top, turned: false);
    }
    final turned = _turned;
    if (turned != null) {
      final skip = step * (width ~/ 60);
      final upright = _decode(turned, _TurnedSource(grey, width, height, skip));
      if (upright != null) {
        return _code(upright, width, height, skipped: skip, turned: true);
      }
    }
    return null;
  }

  Result? _decode(MultiFormatReader reader, LuminanceSource source) {
    try {
      return reader.decodeWithState(BinaryBitmap(HybridBinarizer(source)));
    } on ReaderException {
      // nothing found, the normal case
      return null;
    } catch (_) {
      // A picture the decoder cannot cope with must not stop the scanning.
      errors++;
      return null;
    }
  }

  /// [skipped] is the number of lines left out at the top of the picture
  /// that was scanned.
  ScannedCode? _code(
    Result result,
    int width,
    int height, {
    required int skipped,
    required bool turned,
  }) {
    final format = CodeFormat.values
        .where((f) => f.zxing == result.barcodeFormat)
        .firstOrNull;
    if (format == null) {
      return null;
    }
    final found = result.resultPoints ?? const <ResultPoint?>[];
    final qr = format == CodeFormat.qr ? _qrCorners(found) : null;
    final points =
        qr ??
        [
          for (final p in found)
            if (p != null) (x: p.x, y: p.y),
        ];
    final List<({double x, double y})> shape;
    if (qr != null || points.length < 3) {
      shape = points;
    } else if (format.isBarcode) {
      shape = _farthestPair(points);
    } else {
      shape = _hull(points);
    }
    return ScannedCode(result.text, format, [
      for (final p in shape)
        turned
            // back from the turned picture, see [_TurnedSource]
            ? (x: (width - 1 - p.y - skipped) / width, y: p.x / height)
            : (x: p.x / width, y: (p.y + skipped) / height),
    ], upright: turned);
  }

  /// The corners of a QR code from the centres of its three finder
  /// patterns, which lie three and a half modules inside the code.
  static List<({double x, double y})>? _qrCorners(List<ResultPoint?> points) {
    if (points.length < 3) {
      return null;
    }
    final bottomLeft = points[0], topLeft = points[1], topRight = points[2];
    if (bottomLeft is! FinderPattern ||
        topLeft is! FinderPattern ||
        topRight is! FinderPattern) {
      return null;
    }
    final ax = topRight.x - topLeft.x, ay = topRight.y - topLeft.y;
    final bx = bottomLeft.x - topLeft.x, by = bottomLeft.y - topLeft.y;
    final a = math.sqrt(ax * ax + ay * ay), b = math.sqrt(bx * bx + by * by);
    if (a < 1 || b < 1) {
      return null;
    }
    final ux = ax / a, uy = ay / a, vx = bx / b, vy = by / b;
    // The module size was measured along the lines of the picture; in a
    // turned code those cross a module at an angle and see it longer.
    final across = math.max(ux.abs(), uy.abs());
    double out(FinderPattern p) => 3.5 * p.estimatedModuleSize * across;
    ({double x, double y}) corner(FinderPattern p, int alongU, int alongV) => (
      x: p.x + out(p) * (alongU * ux + alongV * vx),
      y: p.y + out(p) * (alongU * uy + alongV * vy),
    );
    final tl = corner(topLeft, -1, -1);
    final tr = corner(topRight, 1, -1);
    final bl = corner(bottomLeft, -1, 1);
    return [tl, tr, (x: tr.x + bl.x - tl.x, y: tr.y + bl.y - tl.y), bl];
  }

  /// The two points that are farthest apart.
  static List<({double x, double y})> _farthestPair(
    List<({double x, double y})> points,
  ) {
    var best = -1.0;
    var pair = [points.first, points.last];
    for (var i = 0; i < points.length; i++) {
      for (var j = i + 1; j < points.length; j++) {
        final dx = points[i].x - points[j].x, dy = points[i].y - points[j].y;
        if (dx * dx + dy * dy > best) {
          best = dx * dx + dy * dy;
          pair = [points[i], points[j]];
        }
      }
    }
    return pair;
  }

  /// The convex outline around [points], in the order around it.
  static List<({double x, double y})> _hull(
    List<({double x, double y})> points,
  ) {
    final sorted = [...points]
      ..sort((p, q) => p.x != q.x ? p.x.compareTo(q.x) : p.y.compareTo(q.y));
    double cross(
      ({double x, double y}) o,
      ({double x, double y}) p,
      ({double x, double y}) q,
    ) => (p.x - o.x) * (q.y - o.y) - (p.y - o.y) * (q.x - o.x);
    final hull = <({double x, double y})>[];
    for (final half in [sorted, sorted.reversed.toList()]) {
      final start = hull.length;
      for (final p in half) {
        while (hull.length >= start + 2 &&
            cross(hull[hull.length - 2], hull.last, p) <= 0) {
          hull.removeLast();
        }
        hull.add(p);
      }
      hull.removeLast();
    }
    return hull.length < 3 ? points : hull;
  }
}

/// A grey picture turned by 90 degrees against the clock, without its
/// first [_skip] lines: the point (x, y) of this picture is the point
/// (width - 1 - y - skip, x) of the original.
///
/// Reading a line of it reads a column of the original, so a barcode
/// reader that looks at 15 lines touches 15 columns and nothing is copied.
class _TurnedSource extends LuminanceSource {
  _TurnedSource(this._grey, this._dataWidth, int dataHeight, this._skip)
    : super(dataHeight, _dataWidth - _skip);

  final Uint8List _grey;
  final int _dataWidth;
  final int _skip;
  Uint8List? _matrix;

  @override
  Uint8List getRow(int y, Uint8List? row) {
    if (y < 0 || y >= height) {
      throw ArgumentError('Requested row is outside the image: $y');
    }
    final line = row == null || row.length < width ? Uint8List(width) : row;
    var i = _dataWidth - 1 - y - _skip;
    for (var x = 0; x < width; x++, i += _dataWidth) {
      line[x] = _grey[i];
    }
    return line;
  }

  @override
  Uint8List get matrix {
    var matrix = _matrix;
    if (matrix == null) {
      matrix = Uint8List(width * height);
      for (var y = 0; y < height; y++) {
        getRow(y, Uint8List.sublistView(matrix, y * width, (y + 1) * width));
      }
      _matrix = matrix;
    }
    return matrix;
  }
}

/// What a scan of one picture gave.
class ScanResult {
  const ScanResult(this.code, this.micros, this.errors);

  /// The code that was read, if any.
  final ScannedCode? code;

  /// How long the scan took in the reader isolate, in microseconds: the
  /// grey picture and the search.
  final int micros;

  /// How often the decoder failed in a way it should not, since the start.
  final int errors;
}

/// Reads codes in RGBA pictures in an isolate of its own, so that the
/// user interface does not wait for a scan, which takes many milliseconds.
class CodeReader {
  CodeReader._(this._requests, this._responses, this.formats);

  /// Starts the reader isolate. [formats] are the formats to look for, by
  /// default [CodeFormat.defaults].
  static Future<CodeReader> start({Set<CodeFormat>? formats}) async {
    final wanted = formats == null || formats.isEmpty
        ? CodeFormat.defaults
        : formats;
    final responses = ReceivePort();
    await Isolate.spawn(_readerIsolate, (
      responses.sendPort,
      wanted.toList(),
    ), debugName: 'code reader');
    final messages = StreamIterator<dynamic>(responses);
    // the first message is the port for requests
    await messages.moveNext();
    final first = messages.current;
    if (first is! SendPort) {
      responses.close();
      throw StateError('the code reader did not start: $first');
    }
    return CodeReader._(first, messages, wanted);
  }

  /// The formats looked for.
  final Set<CodeFormat> formats;

  final SendPort _requests;
  final StreamIterator<dynamic> _responses;
  bool _busy = false;
  bool _closed = false;
  Completer<void>? _idle;

  /// Whether a scan is running. [scan] returns `null` meanwhile.
  bool get isBusy => _busy;

  /// Looks for a code in the picture [rgba] of [width] x [height] pixels,
  /// unless a scan is still running: then the result is `null` and the
  /// picture is skipped.
  ///
  /// The picture is copied before this returns, so a camera frame can be
  /// released right away.
  Future<ScanResult>? scan(Uint8List rgba, int width, int height) {
    if (_busy || _closed) {
      return null;
    }
    if (rgba.length < width * height * 4) {
      throw ArgumentError('the picture is smaller than $width x $height');
    }
    _busy = true;
    // one copy here; the reader isolate takes it over without another
    final picture = TransferableTypedData.fromList([rgba]);
    return _run(picture, width, height);
  }

  Future<ScanResult> _run(
    TransferableTypedData picture,
    int width,
    int height,
  ) async {
    try {
      _requests.send((picture, width, height));
      if (!await _responses.moveNext()) {
        throw StateError('the code reader has ended');
      }
      final response = _responses.current;
      if (response is! ScanResult) {
        throw StateError('the code reader failed: $response');
      }
      return response;
    } finally {
      _busy = false;
      _idle?.complete();
      _idle = null;
    }
  }

  /// Ends the reader isolate, after the scan in progress.
  Future<void> close() async {
    if (_closed) {
      return;
    }
    _closed = true;
    if (_busy) {
      await (_idle ??= Completer<void>()).future;
    }
    _requests.send(null);
    await _responses.cancel();
  }

  // ---- the reader isolate --------------------------------------------------

  /// Requests are `(RGBA picture, width, height)`, answered with a
  /// [ScanResult] or an error text. `null` ends the isolate.
  static Future<void> _readerIsolate((SendPort, List<CodeFormat>) start) async {
    final (responses, formats) = start;
    final decoder = CodeDecoder(formats: formats.toSet());
    final requests = ReceivePort();
    responses.send(requests.sendPort);
    await for (final request in requests) {
      if (request is! (TransferableTypedData, int, int)) {
        break;
      }
      final watch = Stopwatch()..start();
      try {
        final (picture, width, height) = request;
        final grey = greyOf(picture.materialize().asUint8List(), width, height);
        final code = decoder.read(grey, width, height);
        responses.send(
          ScanResult(code, watch.elapsedMicroseconds, decoder.errors),
        );
      } catch (e) {
        responses.send('$e');
      }
    }
    requests.close();
  }
}
