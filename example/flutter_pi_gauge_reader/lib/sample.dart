// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

import 'dial.dart';

/// A dial for trying calibration without a physical instrument. Its pixels go
/// through the same detection path as the camera preview.
Future<Uint8List> sampleDial(double value) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const c = Offset(320, 240);
  final pen = Paint();
  canvas.drawColor(const Color(0xff192332), BlendMode.src);
  canvas.drawCircle(c, 222, pen..color = const Color(0xff657586));
  canvas.drawCircle(c, 213, pen..color = const Color(0xff162031));
  canvas.drawCircle(c, 204, pen..color = const Color(0xfff7f1df));
  const ink = Color(0xff172236);
  void label(String text, Offset center, double size, Color color) {
    final layout = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    layout.paint(canvas, center - layout.size.center(Offset.zero));
    layout.dispose();
  }

  Offset at(double v, double radius) =>
      c + Offset.fromDirection((135 + 2.7 * v) * degree, radius);
  for (var i = 0; i <= 100; i += 2) {
    final major = i % 10 == 0;
    canvas.drawLine(
      at(i.toDouble(), major ? 162 : 174),
      at(i.toDouble(), 182),
      pen
        ..color = i >= 90 ? const Color(0xffc44230) : ink
        ..strokeWidth = major ? 4 : 2,
    );
    if (major) label('$i', at(i.toDouble(), 140), 21, ink);
  }
  label('°C', c + const Offset(0, 84), 30, ink);
  label('SAMPLE', c + const Offset(0, 139), 18, const Color(0xff576471));
  canvas.drawLine(
    at(value, -32),
    at(value, 166),
    pen
      ..color = ink
      ..strokeWidth = 6,
  );
  canvas.drawCircle(c, 15, pen);
  canvas.drawCircle(c, 6, pen..color = const Color(0xffe57541));
  final picture = recorder.endRecording();
  final image = await picture.toImage(640, 480);
  picture.dispose();
  try {
    return await imagePixels(image);
  } finally {
    image.dispose();
  }
}
