// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui';

import 'package:dart_picam/dart_picam.dart';
import 'package:dartcv4/dartcv.dart' as cv;
import 'package:flutter/services.dart' show rootBundle;

/// A detected face. All coordinates are relative to the image: 0.0 is the
/// left or top edge, 1.0 the right or bottom edge.
class Face {
  const Face(this.box, this.landmarks, this.score);

  /// The bounding box.
  final Rect box;

  /// Right eye, left eye, nose tip, right and left corner of the mouth.
  final List<Offset> landmarks;

  /// Confidence of the detector, 0.0 to 1.0.
  final double score;

  @override
  String toString() =>
      'Face(${(box.left * 100).round()}%, ${(box.top * 100).round()}%, '
      '${(box.width * 100).round()}% x ${(box.height * 100).round()}%, '
      'score ${score.toStringAsFixed(2)})';
}

/// Finds faces in camera frames with OpenCV's YuNet detector.
///
/// The detector runs in its own isolate. The `...Async` functions of dartcv4
/// do their work on the calling thread, so calling the detector directly
/// would block the user interface for the 20 ms or more a detection takes.
///
/// Per frame, this isolate only makes a downscaled copy of the image, which
/// takes about a millisecond, and passes its address to the detector isolate.
class FaceDetector {
  FaceDetector._(
    this._requests,
    this._responses,
    this.width,
    this.scoreThreshold,
  );

  /// The asset with the YuNet model, see `tool/fetch_model.sh`.
  static const String modelAsset = 'assets/face_detection_yunet_2023mar.onnx';

  /// Values per detected face: box, five landmarks, score.
  static const int _columns = 15;

  /// Loads the model from the assets and starts the detector isolate.
  ///
  /// [width] is the width of the image the detector works on; the height
  /// follows from the shape of the frames. On a Raspberry Pi 4 a detection
  /// takes about 20 ms at 320 and 80 ms at 640. A face has to be some
  /// 10 pixels wide in that image to be found.
  static Future<FaceDetector> load({
    int width = 320,
    double scoreThreshold = 0.7,
  }) async {
    final model = await rootBundle.load(modelAsset);
    final bytes = model.buffer.asUint8List(
      model.offsetInBytes,
      model.lengthInBytes,
    );
    final responses = ReceivePort();
    await Isolate.spawn(_detectorIsolate, (
      responses.sendPort,
      bytes,
    ), debugName: 'face detector');
    final messages = StreamIterator<dynamic>(responses);
    // the first message is the port for requests, or an error text
    await messages.moveNext();
    final first = messages.current;
    if (first is! SendPort) {
      responses.close();
      throw StateError('the face detector did not start: $first');
    }
    return FaceDetector._(first, messages, width, scoreThreshold);
  }

  final SendPort _requests;
  final StreamIterator<dynamic> _responses;
  bool _busy = false;
  bool _disposed = false;
  Completer<void>? _idle;

  /// Version of the OpenCV library in use.
  static String get openCvVersion => cv.openCvVersion();

  /// Width of the image the detector works on.
  final int width;

  /// Size of the image of the last detection.
  (int, int)? lastInputSize;

  /// How long the last detection took in the detector isolate.
  Duration lastDuration = Duration.zero;

  /// Faces with a lower score are not reported. A change applies to the
  /// next detection.
  double scoreThreshold;

  /// Whether a detection is running. [detect] returns `null` meanwhile.
  bool get isBusy => _busy;

  /// Looks for faces in [frame], unless a detection is still running: then
  /// the result is `null` and the frame is skipped.
  ///
  /// The frame is copied before this returns, so it can be released
  /// right away.
  Future<List<Face>>? detect(CameraFrame frame) {
    if (_busy || _disposed) {
      return null;
    }
    final height = (width * frame.height / frame.width).round();
    // a view of the frame, no copy
    final rgba = cv.Mat.fromBuffer(
      frame.height,
      frame.width,
      cv.MatType.CV_8UC4,
      frame.pointer.cast(),
    );
    final cv.Mat bgr;
    try {
      // the resized image has its own memory
      final small = cv.resize(rgba, (width, height));
      bgr = cv.cvtColor(small, cv.COLOR_RGBA2BGR);
      small.dispose();
    } finally {
      rgba.dispose();
    }
    return _run(bgr);
  }

  /// Looks for faces in an image file, at the size of the image. Waits for
  /// a running detection.
  Future<List<Face>> detectFile(String path) async {
    while (_busy) {
      await (_idle ??= Completer<void>()).future;
    }
    if (_disposed) {
      throw StateError('the face detector is disposed');
    }
    final image = cv.imread(path);
    if (image.isEmpty) {
      image.dispose();
      throw ArgumentError.value(path, 'path', 'not a readable image');
    }
    return _run(image);
  }

  /// Sends a BGR image to the detector isolate and disposes it afterwards.
  Future<List<Face>> _run(cv.Mat bgr) async {
    _busy = true;
    try {
      final imageWidth = bgr.cols;
      final imageHeight = bgr.rows;
      // The image stays alive here until the answer arrived; the other
      // isolate only borrows it through its address.
      _requests.send((bgr.ptr.address, scoreThreshold));
      await _responses.moveNext();
      final response = _responses.current;
      if (response is! (Float32List, int)) {
        throw StateError('face detection failed: $response');
      }
      final (values, micros) = response;
      lastDuration = Duration(microseconds: micros);
      lastInputSize = (imageWidth, imageHeight);
      return [
        for (var i = 0; i + _columns <= values.length; i += _columns)
          Face(
            Rect.fromLTWH(
              values[i] / imageWidth,
              values[i + 1] / imageHeight,
              values[i + 2] / imageWidth,
              values[i + 3] / imageHeight,
            ),
            [
              for (var p = 0; p < 5; p++)
                Offset(
                  values[i + 4 + 2 * p] / imageWidth,
                  values[i + 5 + 2 * p] / imageHeight,
                ),
            ],
            values[i + 14],
          ),
      ];
    } finally {
      bgr.dispose();
      _busy = false;
      _idle?.complete();
      _idle = null;
    }
  }

  /// Stops the detector isolate after a running detection has finished.
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    while (_busy) {
      await (_idle ??= Completer<void>()).future;
    }
    // the isolate frees the detector and ends
    _requests.send(null);
    await _responses.cancel();
  }

  // ---- the detector isolate ------------------------------------------------

  /// Requests are `(address of a BGR cv.Mat, score threshold)`, answered with
  /// `(Float32List with 15 values per face, microseconds)` or an error text.
  /// `null` ends the isolate.
  static Future<void> _detectorIsolate((SendPort, Uint8List) start) async {
    final (responses, model) = start;
    final cv.FaceDetectorYN detector;
    try {
      detector = cv.FaceDetectorYN.fromBuffer('onnx', model, Uint8List(0), (
        320,
        240,
      ));
    } catch (e) {
      responses.send('$e');
      return;
    }
    final requests = ReceivePort();
    responses.send(requests.sendPort);

    var inputSize = (320, 240);
    var threshold = -1.0;
    await for (final request in requests) {
      if (request is! (int, double)) {
        break;
      }
      final watch = Stopwatch()..start();
      try {
        final (address, scoreThreshold) = request;
        // borrowed: owned and freed by the isolate that sent it
        final image = cv.Mat.fromPointer(
          ffi.Pointer.fromAddress(address),
          attach: false,
        );
        final size = (image.cols, image.rows);
        if (size != inputSize) {
          detector.setInputSize(size);
          inputSize = size;
        }
        if (scoreThreshold != threshold) {
          detector.setScoreThreshold(scoreThreshold);
          threshold = scoreThreshold;
        }
        final result = detector.detect(image);
        final rows = result.rows;
        final values = Float32List(rows * _columns);
        for (var row = 0; row < rows; row++) {
          for (var column = 0; column < _columns; column++) {
            values[row * _columns + column] = result.at<double>(row, column);
          }
        }
        result.dispose();
        responses.send((values, watch.elapsedMicroseconds));
      } catch (e) {
        responses.send('$e');
      }
    }
    requests.close();
    detector.dispose();
  }
}
