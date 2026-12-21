// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';

import 'inspection.dart';
import 'ui.dart';

/// Process a frame before Flutter decodes it and save the visible result.
/// The input is borrowed. Never store frame.pixels after returning.
abstract class StudioState<T extends InspectionPage>
    extends InspectionState<T> {
  File? saved;
  Uint8List render(CameraFrame frame) => frame.pixels;

  @override
  void initState() {
    picture.render = render;
    super.initState();
  }

  /// Draw any annotations in image coordinates, independent of screen size.
  void drawOverlay(Canvas canvas, Size size) => markings?.paint(canvas, size);

  Future<void> save() => perform(() async {
    final source = current?.clone() ?? await picture.snapshot();
    try {
      await _saveImage(source);
    } finally {
      source.dispose();
    }
  });

  Future<void> _saveImage(ui.Image source) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImage(source, Offset.zero, Paint());
    drawOverlay(
      canvas,
      Size(source.width.toDouble(), source.height.toDouble()),
    );
    final drawing = recorder.endRecording();
    try {
      final result = await drawing.toImage(source.width, source.height);
      try {
        final data = await result.toByteData(format: ui.ImageByteFormat.png);
        saved = await saveImage(
          title.toLowerCase().replaceAll(' ', '_'),
          'png',
          Uint8List.sublistView(data!),
        );
        message = 'Saved ${saved!.path}';
      } finally {
        result.dispose();
      }
    } finally {
      drawing.dispose();
    }
  }

  Widget saveButton({bool enabled = true}) => DemoButton(
    key: const ValueKey('save'),
    icon: Icons.save_outlined,
    label: busy ? 'Saving…' : 'Save PNG',
    primary: true,
    onPressed: enabled ? save : null,
  );
}

/// Reusable storage for a tightly packed RGBA picture.
class PixelBuffer {
  Uint8List bytes = Uint8List(0);
  Uint8List forFrame(CameraFrame frame) {
    final length = frame.width * frame.height * 4;
    if (bytes.length != length) bytes = Uint8List(length);
    return bytes;
  }
}
