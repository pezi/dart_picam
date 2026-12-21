// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Object detection', builder: ObjectDetection.new));
}

class ObjectDetection extends InspectionPage {
  const ObjectDetection(super.camera, {super.key});

  @override
  State<ObjectDetection> createState() => _ObjectDetectionState();
}

class _ObjectDetectionState extends VisionState<ObjectDetection> {
  @override
  String get title => 'Object detection';

  int threshold = 40;
  List<Detection> items = [];
  @override
  String get hint => 'Frame an everyday object and hold the camera steady.';
  @override
  void analyse(ModelInput input, List<Float32List> tensors) {
    items = detections(input, tensors, threshold / 100);
  }

  @override
  CustomPainter get markings => Boxes(items);
  @override
  List<Widget> controls() => [
    speed,
    const DemoText('Minimum confidence', bold: true),
    DemoChoice<int>(
      keyPrefix: 'score',
      values: const [25, 40, 60, 80],
      selected: threshold,
      label: (v) => '$v%',
      onSelected: (v) => setState(() {
        threshold = v;
        items = [];
      }),
      enabled: !frozen,
    ),
    DemoText('${items.length} detected', size: 32, bold: true),
    if (items.isEmpty)
      const DemoText(
        'Try a lower threshold or move closer.',
        color: DemoColors.dim,
      ),
    for (final item in items.take(5))
      DemoText(
        '${item.label}    ${(item.score * 100).round()}%',
        color: DemoColors.good,
      ),
    freezeButton,
  ];
  @override
  Future<void> toggleFreeze() async {
    await super.toggleFreeze();
    if (!mounted) return;
    items = [];
    if (frozen) perform(() => analyseStill(current!));
  }

  @override
  Future<void> selfTest(SelfTest t) async {
    await t.tap('score-25');
    await t.until(() => results >= 1 || message != null, 'detector');
    await t.tap('freeze');
    final before = results;
    await t.until(() => results > before && !busy, 'frozen inference');
    t.check(frozen, 'analysed the frozen image');
    await t.tap('freeze');
    await checkInference(t);
    t.check(results >= 2 && threshold == 25, 'local detector active');
    if (testing) {
      t.check(items.any((d) => d.label == 'dog'), 'Labrador detected • $items');
    }
  }
}
