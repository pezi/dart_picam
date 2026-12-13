// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:typed_data';

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';

import 'env.dart';
import 'inspection.dart';
import 'self_test.dart';
import 'studio.dart';
import 'ui.dart';

/// Per-channel maxima with optional decay. The fourth byte stays opaque.
void lighten(Uint8List output, Uint8List input, int decay) {
  for (var i = 0; i < output.length; i += 4) {
    for (var j = i; j < i + 3; j++) {
      final previous = output[j] - decay;
      output[j] = previous > input[j] ? previous : input[j];
    }
    output[i + 3] = 255;
  }
}

abstract class TrailState<T extends InspectionPage> extends StudioState<T> {
  final layer = PixelBuffer();
  int frames = 0;
  bool running = false;
  int decay = 0;
  int minutes = 0;
  Duration? start;
  int elapsed = 0;

  @override
  Uint8List render(CameraFrame frame) {
    if (!running && frames == 0) return frame.pixels;
    final output = layer.forFrame(frame);
    if (running) {
      start ??= frame.timestamp;
      final seconds = (frame.timestamp - start!).inSeconds;
      if (frames == 0) {
        output.setAll(0, frame.pixels);
      } else {
        lighten(output, frame.pixels, decay);
      }
      frames++;
      if (minutes > 0 && seconds >= minutes * 60) running = false;
      if (seconds != elapsed || frames == 1 || !running) {
        setState(() => elapsed = seconds);
      }
    }
    return output;
  }

  List<Widget> settings();
  @override
  List<Widget> controls() => [
    DemoText(
      '${clock(Duration(seconds: elapsed))}   •   $frames frames',
      size: 28,
      bold: true,
    ),
    if (minutes > 0)
      LinearProgressIndicator(value: (elapsed / (minutes * 60)).clamp(0, 1)),
    if (frames == 0 && !running) ...settings(),
    DemoButton(
      key: const ValueKey('run'),
      primary: running || frames == 0,
      icon: running ? Icons.stop_rounded : Icons.play_arrow_rounded,
      label: running
          ? 'Finish'
          : frames == 0
          ? 'Start'
          : 'New exposure',
      onPressed: () => setState(() {
        if (!running) {
          frames = 0;
          elapsed = 0;
          start = null;
          message = null;
        }
        running = !running;
      }),
    ),
    if (!running && frames > 0) ...[
      saveButton(),
      DemoButton(
        key: const ValueKey('clear'),
        label: 'Back to live',
        onPressed: () => setState(() {
          frames = 0;
          elapsed = 0;
          message = null;
        }),
      ),
    ],
  ];

  @override
  Future<void> selfTest(SelfTest t) async {
    await t.tap('run');
    await t.until(() => frames >= 4, 'accumulation');
    final first = Uint8List.fromList(layer.bytes);
    await t.pause(1000);
    await t.tap('run');
    final n = frames;
    await t.until(() => picture.total > n + 4, 'display');
    t.check(
      !running &&
          n >= 4 &&
          first.asMap().entries.every((p) => layer.bytes[p.key] >= p.value),
      'per-channel peaks held over $n frames',
    );
    await t.screenshot('stack');
    await t.tap('save');
    await t.until(() => !busy, 'PNG');
    t.check(saved?.existsSync() ?? false, 'saved PNG');
    await t.tap('clear');
    t.check(frames == 0, 'live again');
  }
}
