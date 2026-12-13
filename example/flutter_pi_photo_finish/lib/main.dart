// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:typed_data';

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Photo finish', builder: PhotoFinish.new));
}

class PhotoFinish extends InspectionPage {
  const PhotoFinish(super.camera, {super.key});

  @override
  State<PhotoFinish> createState() => _PhotoFinishState();
}

class _PhotoFinishState extends StudioState<PhotoFinish> {
  @override
  String get title => 'Photo finish';

  final strip = PixelBuffer();
  double line = .5;
  bool running = false;
  int count = 0;
  int columns = 1;
  final times = <int>[];
  int? mark;
  @override
  double get previewFps => 30;
  @override
  String get hint => count == 0
      ? 'Tap the live image to place the finish line.'
      : 'Time runs left to right. Tap the strip to read the frame time.';
  @override
  void tapImage(Offset position) => setState(() {
    if (count == 0) {
      line = position.dx;
    } else {
      mark = (position.dx * columns).floor().clamp(0, count - 1);
    }
  });
  @override
  CustomPainter get markings => _Line(
    count == 0
        ? line
        : mark == null
        ? null
        : (mark! + .5) / columns,
  );
  @override
  void drawOverlay(Canvas canvas, Size size) {}
  @override
  Uint8List render(CameraFrame f) {
    if (!running && count == 0) return f.pixels;
    final out = strip.forFrame(f);
    if (running) {
      if (count == 0) {
        columns = f.width;
        out.fillRange(0, out.length, 0);
        for (var i = 3; i < out.length; i += 4) {
          out[i] = 255;
        }
      }
      final x = (line * f.width).floor().clamp(0, f.width - 1);
      final src = f.pixels;
      for (var y = 0; y < f.height; y++) {
        final p = (y * f.width + x) * 4;
        out.setRange(
          (y * f.width + count) * 4,
          (y * f.width + count + 1) * 4,
          src,
          p,
        );
      }
      times.add(f.timestamp.inMicroseconds);
      count++;
      if (count >= f.width) running = false;
      if (count == 1 || count % 5 == 0 || !running) setState(() {});
    }
    return out;
  }

  @override
  List<Widget> controls() => [
    DemoText('$count columns', size: 30, bold: true),
    if (times.isNotEmpty) ...[
      LinearProgressIndicator(value: count / columns),
      DemoText(
        '${mark == null ? "Elapsed" : "Cursor"}   ${((times[mark ?? count - 1] - times.first) / 1e6).toStringAsFixed(3)} s',
      ),
    ],
    if (running || count == 0)
      DemoButton(
        key: const ValueKey('run'),
        label: running ? 'Finish' : 'Start',
        primary: true,
        onPressed: () => setState(() {
          message = null;
          running = !running;
        }),
      )
    else ...[
      saveButton(),
      DemoButton(
        key: const ValueKey('clear'),
        label: 'New race',
        onPressed: () => setState(() {
          times.clear();
          count = 0;
          mark = null;
          message = null;
        }),
      ),
    ],
  ];
  @override
  Future<void> selfTest(SelfTest t) async {
    await t.tap('view', fx: .35);
    await t.tap('run');
    await t.until(() => count > 40, 'strip');
    await t.tap('run');
    await t.tap('view', fx: .03);
    t.check(
      !running &&
          (line - .35).abs() < .01 &&
          mark != null &&
          times[mark!] > times.first,
      'line and time cursor',
    );
    await t.tap('save');
    await t.until(() => !busy, 'PNG');
    t.check(saved?.existsSync() ?? false, 'saved timeline');
    await t.screenshot('strip');
  }
}

class _Line extends CustomPainter {
  _Line(this.x);
  final double? x;
  @override
  void paint(Canvas canvas, Size size) {
    if (x == null) return;
    final a = x! * size.width;
    canvas.drawLine(
      Offset(a, 0),
      Offset(a, size.height),
      Paint()
        ..color = Colors.yellowAccent
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_Line old) => x != old.x;
}
