// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:collection';
import 'dart:typed_data';

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Delayed mirror', builder: DelayedMirror.new));
}

class DelayedMirror extends InspectionPage {
  const DelayedMirror(super.camera, {super.key});

  @override
  State<DelayedMirror> createState() => _DelayedMirrorState();
}

class _DelayedMirrorState extends StudioState<DelayedMirror> {
  @override
  String get title => 'Delayed mirror';

  final history = Queue<({Duration at, Uint8List bytes})>();
  int delay = 3;
  bool ready = false;
  bool mirror = true;
  int age = 0;
  @override
  Resolution get previewSize => const Resolution(320, 240);
  @override
  double get previewFps => 10;
  @override
  String get hint => ready
      ? 'Watch your movement from $delay seconds ago.'
      : 'Filling the delay buffer…';
  @override
  Uint8List render(CameraFrame f) {
    final now = f.timestamp;
    final cutoff = now - Duration(seconds: delay);
    final stride = f.width * 4;
    // Subsample cameras that ignore fps. Keep at most 82 VGA-quarter frames.
    if (history.isEmpty || (now - history.last.at).inMilliseconds >= 90) {
      if (history.length >= 82) history.removeFirst();
      history.add((at: now, bytes: Uint8List.fromList(f.pixels)));
    }
    while (history.length > 1 && history.elementAt(1).at <= cutoff) {
      history.removeFirst();
    }
    final item = history.first;
    final valid = item.at <= cutoff;
    age = (now - item.at).inMilliseconds;
    if (ready != valid) setState(() => ready = valid);
    final data = valid ? item.bytes : f.pixels;
    if (!mirror) return data;
    final out = buffer.forFrame(f);
    for (var y = 0; y < f.height; y++) {
      for (var i = 0; i < stride; i += 4) {
        final p = y * stride + i, q = (y + 1) * stride - 4 - i;
        out[p] = data[q];
        out[p + 1] = data[q + 1];
        out[p + 2] = data[q + 2];
        out[p + 3] = 255;
      }
    }
    return out;
  }

  final buffer = PixelBuffer();
  @override
  List<Widget> controls() => [
    DemoText('$delay seconds', size: 38, bold: true),
    DemoChoice<int>(
      keyPrefix: 'delay',
      values: const [1, 3, 5, 7],
      selected: delay,
      label: (n) => '$n s',
      onSelected: (n) => setState(() {
        delay = n;
        ready = false;
      }),
    ),
    DemoButton(
      key: const ValueKey('flip'),
      label: 'Mirror',
      selected: mirror,
      onPressed: () => setState(() => mirror = !mirror),
    ),
    DemoText(
      ready ? 'Delayed playback' : 'Live while filling',
      color: DemoColors.good,
    ),
  ];
  @override
  Future<void> selfTest(SelfTest t) async {
    await t.tap('delay-1');
    await t.until(() => ready, 'one second');
    t.check(age >= 1000 && age < 1500, 'display age $age ms');
    await t.tap('flip');
    await t.tap('delay-3');
    await t.until(() => ready, 'three seconds');
    t.check(
      !mirror && age >= 3000 && history.length <= 82,
      'changed delay to $age ms',
    );
    await t.screenshot('delay');
  }
}
