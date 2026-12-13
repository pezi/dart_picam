// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Light painting', builder: LightPainting.new));
}

class LightPainting extends InspectionPage {
  const LightPainting(super.camera, {super.key});

  @override
  State<LightPainting> createState() => _LightPaintingState();
}

class _LightPaintingState extends TrailState<LightPainting> {
  @override
  String get title => 'Light painting';

  @override
  String get hint => running
      ? 'Move a light through the scene.'
      : frames > 0
      ? 'Save the painting or start again.'
      : 'Set the camera on a stand and darken the room.';
  @override
  List<Widget> settings() => [
    const DemoText('Light trails', bold: true),
    DemoChoice<int>(
      keyPrefix: 'decay',
      values: const [0, 2, 8],
      selected: decay,
      label: (v) => switch (v) {
        0 => 'Keep',
        2 => 'Slow fade',
        _ => 'Fast fade',
      },
      onSelected: (v) => setState(() => decay = v),
    ),
  ];
}
