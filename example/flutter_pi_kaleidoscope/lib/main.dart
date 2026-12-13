// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Kaleidoscope', builder: Kaleidoscope.new));
}

class Kaleidoscope extends InspectionPage {
  const Kaleidoscope(super.camera, {super.key});

  @override
  State<Kaleidoscope> createState() => _KaleidoscopeState();
}

class _KaleidoscopeState extends StudioState<Kaleidoscope> {
  @override
  String get title => 'Kaleidoscope';

  int segments = 8;
  double angle = 0;
  Offset source = const Offset(.5, .5);
  final buffer = PixelBuffer();
  Int32List? map;
  int width = 0;
  @override
  String get hint =>
      'Tap the pattern to move the source. Try changing the number of folds.';
  @override
  void tapImage(Offset position) => setState(() {
    source = position;
    map = null;
    message = null;
  });
  @override
  Uint8List render(CameraFrame f) {
    final out = buffer.forFrame(f);
    if (map == null || width != f.width || map!.length != f.width * f.height) {
      width = f.width;
      map = folds(f.width, f.height, source, segments, angle);
    }
    final offsets = map!;
    final src = f.pixels;
    for (var i = 0; i < offsets.length; i++) {
      final p = offsets[i], q = i * 4;
      out[q] = src[p];
      out[q + 1] = src[p + 1];
      out[q + 2] = src[p + 2];
      out[q + 3] = 255;
    }
    return out;
  }

  @override
  List<Widget> controls() => [
    const DemoText('Mirrored segments', bold: true),
    DemoChoice<int>(
      keyPrefix: 'fold',
      values: const [4, 6, 8, 12],
      selected: segments,
      onSelected: (v) => setState(() {
        segments = v;
        map = null;
      }),
    ),
    DemoButton(
      key: const ValueKey('turn'),
      label: 'Rotate 30°',
      icon: Icons.rotate_right,
      onPressed: () => setState(() {
        angle += math.pi / 6;
        map = null;
      }),
    ),
    DemoButton(
      key: const ValueKey('centre'),
      label: 'Centre source',
      onPressed: () => tapImage(const Offset(.5, .5)),
    ),
    saveButton(),
  ];
  @override
  Future<void> selfTest(SelfTest t) async {
    await t.tap('fold-6');
    await t.tap('view', fx: .3, fy: .4);
    await t.tap('turn');
    await t.until(() => map != null, 'remap');
    t.check(
      segments == 6 &&
          angle > 0 &&
          (source.dx - .3).abs() < .01 &&
          map!.every((i) => i >= 0 && i < buffer.bytes.length),
      'tap, rotation and valid pixel map',
    );
    await t.screenshot('pattern');
    await t.tap('save');
    await t.until(() => !busy, 'PNG');
    t.check(saved?.existsSync() ?? false, 'saved pattern');
  }
}

// Mirror at sensor edges to avoid empty wedges near a corner. Only redo
// the polar geometry when a control changes.
Int32List folds(int w, int h, Offset source, int segments, double angle) {
  final map = Int32List(w * h);
  final wedge = 2 * math.pi / segments;
  int mirrored(double x, int n) {
    final i = x.floor() % (2 * n);
    return i < n ? i : 2 * n - 1 - i;
  }

  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final dx = x + .5 - w / 2, dy = y + .5 - h / 2;
      final radius = math.sqrt(dx * dx + dy * dy);
      final alpha =
          (((math.atan2(dy, dx) + wedge) % (2 * wedge)) - wedge).abs() + angle;
      final u = mirrored(source.dx * w + radius * math.cos(alpha), w);
      final v = mirrored(source.dy * h + radius * math.sin(alpha), h);
      map[y * w + x] = (v * w + u) * 4;
    }
  }
  return map;
}
