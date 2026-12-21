// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_picam/dart_picam.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'env.dart';
import 'inference.dart';
import 'inspection.dart';
import 'self_test.dart';
import 'ui.dart';

/// Square model input with black bars. The inverse mapping keeps boxes and
/// joints aligned with the full camera frame.
class ModelInput {
  ModelInput(this.width, this.height, this.side)
    : scale = side / math.max(width, height);
  final int width, height, side;
  final double scale;
  int get w => (width * scale).round();
  int get h => (height * scale).round();
  int get left => (side - w) ~/ 2;
  int get top => (side - h) ~/ 2;
  Offset point(double x, double y) =>
      Offset((side * x - left) / w, (side * y - top) / h);

  Uint8List rgb(Uint8List rgba) {
    final result = Uint8List(side * side * 3);
    final cols = w, rows = h;
    for (var y = 0; y < rows; y++) {
      final row = (y * height ~/ rows) * width;
      var p = ((y + top) * side + left) * 3;
      for (var x = 0; x < cols; x++) {
        final i = (row + x * width ~/ cols) * 4;
        result[p++] = rgba[i];
        result[p++] = rgba[i + 1];
        result[p++] = rgba[i + 2];
      }
    }
    return result;
  }
}

abstract class VisionState<T extends InspectionPage>
    extends InspectionState<T> {
  bool get pose => false;
  final _port = ReceivePort();
  SendPort? _worker;
  ModelInput? _pending;
  final _watch = Stopwatch();
  int results = 0;
  int millis = 0;
  bool _starting = false;
  ui.Image? _submittedImage;
  (ui.Image, Uint8List)? _queued;

  bool testing = false;

  @override
  void initState() {
    super.initState();
    _port.listen(_receive);
    _start();
  }

  Future<void> _start() async {
    try {
      final model = await rootBundle.load('assets/model.tflite');
      if (!mounted) return;
      _starting = true;
      await Isolate.spawn(runModel, (
        _port.sendPort,
        Uint8List.sublistView(model),
        pose,
      ), onError: _port.sendPort);
    } catch (e) {
      _starting = false;
      _port.close();
      if (mounted) setState(() => message = '$e');
    }
  }

  @override
  void dispose() {
    _worker?.send(null);
    // If initialization is still in progress, the first reply supplies
    // the port we need to shut down the native interpreter gracefully.
    if (!_starting) _port.close();
    super.dispose();
  }

  @override
  void Function(CameraFrame) get frameHandler => _onFrame;

  void _onFrame(CameraFrame frame) {
    if (_worker != null && _pending == null && !testing) {
      _submit(frame.pixels, frame.width, frame.height);
    }
  }

  void _submit(Uint8List pixels, int width, int height) {
    _watch
      ..reset()
      ..start();
    final input = ModelInput(width, height, pose ? 192 : 320);
    _pending = input;
    _worker!.send(input.rgb(pixels));
  }

  /// A still must be analysed from its own pixels. Live results can lag
  /// the preview by several frames on a Pi 3.
  Future<void> analyseStill(ui.Image image) async {
    final bytes = await imagePixels(image);
    if (!mounted || current != image) return;
    _queued = (image, bytes);
    _sendStill();
  }

  void _sendStill() {
    final queued = _queued;
    if (queued == null || _worker == null || _pending != null) return;
    _queued = null;
    final (image, bytes) = queued;
    if (current != image) return;
    _submit(bytes, image.width, image.height);
    _submittedImage = image;
  }

  void _receive(dynamic data) {
    _starting = false;
    if (!mounted) {
      if (data is SendPort) data.send(null);
      _port.close();
      return;
    }
    if (data is SendPort) {
      _worker = data;
      _sendStill();
      return;
    }
    final input = _pending;
    _pending = null;
    if (data is! List<Float32List> || input == null) {
      _worker = null;
      setState(() => message = 'Model error • $data');
      return;
    }
    final image = _submittedImage;
    _submittedImage = null;
    if (image == null ? !frozen : current == image) {
      setState(() {
        millis = _watch.elapsedMilliseconds;
        results++;
        analyse(input, data);
      });
    }
    _sendStill();
  }

  void analyse(ModelInput input, List<Float32List> tensors);

  Widget get speed => DemoText(
    results == 0 ? 'Loading model…' : '$millis ms per inference',
    color: DemoColors.dim,
    size: 21,
  );

  /// Optionally run a known image through the same worker as the live frames.
  Future<void> checkInference(SelfTest t) async {
    await t.until(() => results >= 2 || message != null, 'local inference');
    if (results < 2) throw StateError(message ?? 'No inference');
    t.log('inference $millis ms');
    final path = demoEnv('TEST_IMAGE');
    if (path == null) return;
    testing = true;
    await t.until(() => _pending == null, 'worker idle');
    final codec = await ui.instantiateImageCodec(
      await File(path).readAsBytes(),
      targetWidth: 640,
    );
    final frame = await codec.getNextFrame();
    codec.dispose();
    final image = frame.image;
    holdPhoto(image);
    final before = results;
    await analyseStill(image);
    await t.until(() => results > before, 'fixture inference');
    await t.pause(300);
    await t.screenshot('fixture');
  }
}

typedef Detection = ({String label, double score, Rect rect});

// Indexed by the EfficientDet-Lite0 metadata category ID. Keep gaps.
const _labels =
    'person|bicycle|car|motorcycle|airplane|bus|train|truck|boat|traffic light|fire hydrant||stop sign|parking meter|bench|bird|cat|dog|horse|sheep|cow|elephant|bear|zebra|giraffe||backpack|umbrella|||handbag|tie|suitcase|frisbee|skis|snowboard|sports ball|kite|baseball bat|baseball glove|skateboard|surfboard|tennis racket|bottle||wine glass|cup|fork|knife|spoon|bowl|banana|apple|sandwich|orange|broccoli|carrot|hot dog|pizza|donut|cake|chair|couch|potted plant|bed||dining table|||toilet||tv|laptop|mouse|remote|keyboard|cell phone|microwave|oven|toaster|sink|refrigerator||book|clock|vase|scissors|teddy bear|hair drier|toothbrush';
final _names = _labels.split('|');

List<Detection> detections(
  ModelInput input,
  List<Float32List> output,
  double threshold,
) {
  final [boxes, classes, scores, count] = output;
  final items = <Detection>[];
  for (var i = 0; i < count.first && i < scores.length; i++) {
    final id = classes[i].round();
    if (scores[i] < threshold ||
        id < 0 ||
        id >= _names.length ||
        _names[id].isEmpty) {
      continue;
    }
    final j = i * 4;
    final rect = Rect.fromPoints(
      input.point(boxes[j + 1], boxes[j]),
      input.point(boxes[j + 3], boxes[j + 2]),
    ).intersect(const Rect.fromLTWH(0, 0, 1, 1));
    if (!rect.isEmpty) {
      items.add((label: _names[id], score: scores[i], rect: rect));
    }
  }
  return items;
}

class Boxes extends CustomPainter {
  Boxes(this.items);
  final List<Detection> items;
  @override
  void paint(Canvas canvas, Size size) {
    for (final item in items) {
      final box = Rect.fromPoints(
        item.rect.topLeft.scale(size.width, size.height),
        item.rect.bottomRight.scale(size.width, size.height),
      );
      canvas.drawRect(
        box,
        Paint()
          ..color = DemoColors.good
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
      final text = TextPainter(
        text: TextSpan(
          text: ' ${item.label}  ${(item.score * 100).round()}% ',
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            color: Colors.black,
            backgroundColor: DemoColors.good,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(
        canvas,
        Offset(
          math.min(box.left, size.width - text.width),
          math.max(0, box.top - text.height),
        ),
      );
      text.dispose();
    }
  }

  @override
  bool shouldRepaint(Boxes old) => old.items != items;
}
