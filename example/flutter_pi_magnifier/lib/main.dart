// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Reading lens', builder: Magnifier.new));
}

class Magnifier extends InspectionPage {
  const Magnifier(super.camera, {super.key});

  @override
  State<Magnifier> createState() => _MagnifierState();
}

class _MagnifierState extends InspectionState<Magnifier> {
  @override
  Resolution get previewSize =>
      !widget.camera.info.isUsb ? const Resolution(1280, 960) : Resolution.vga;

  @override
  String get title => 'Reading lens';

  bool contrast = false;
  bool inverted = false;
  double band = .25;
  double position = .5;

  @override
  String get hint => 'Tap to move the guide. Drag to pan when enlarged.';

  @override
  ColorFilter? get filter {
    if (!contrast && !inverted) return null;
    final gain = (contrast ? 3.0 : 1.0) * (inverted ? -1 : 1);
    final bias = 127.5 * (1 - gain);
    return ColorFilter.matrix([
      for (var channel = 0; channel < 3; channel++) ...[
        if (contrast) ...[
          .299 * gain,
          .587 * gain,
          .114 * gain,
        ] else
          for (var c = 0; c < 3; c++) c == channel ? gain : 0,
        0,
        bias,
      ],
      0,
      0,
      0,
      1,
      0,
    ]);
  }

  @override
  void tapImage(Offset position) {
    // A guide belongs to the screen, even while the text moves beneath it.
    setState(() {
      if (band == 0) band = .25;
      this.position = viewportPoint(position).dy;
    });
  }

  @override
  Widget? get guide {
    if (band == 0) return null;
    final top = (position - band / 2).clamp(0.0, 1 - band);
    const shade = ColoredBox(color: Colors.black54, child: SizedBox.expand());
    return LayoutBuilder(
      builder: (_, box) => Column(
        children: [
          SizedBox(height: top * box.maxHeight, child: shade),
          Container(
            height: band * box.maxHeight,
            decoration: const BoxDecoration(
              border: Border.symmetric(
                horizontal: BorderSide(width: 2, color: Colors.yellowAccent),
              ),
            ),
          ),
          Expanded(child: shade),
        ],
      ),
    );
  }

  @override
  List<Widget> controls() => [
    zoomButtons,
    DemoButton(
      key: const ValueKey('contrast'),
      label: 'High contrast',
      height: 90,
      selected: contrast,
      onPressed: () => setState(() => contrast = !contrast),
    ),
    DemoButton(
      key: const ValueKey('invert'),
      label: 'Invert colours',
      height: 90,
      selected: inverted,
      onPressed: () => setState(() => inverted = !inverted),
    ),
    const DemoText('Reading guide', size: 28, bold: true),
    DemoChoice<double>(
      keyPrefix: 'guide',
      values: const [0, .15, .25, .45],
      selected: band,
      label: (v) => v == 0 ? 'Off' : '${(v * 100).round()}%',
      height: 65,
      onSelected: (v) => setState(() => band = v),
    ),
    freezeButton,
  ];

  @override
  Future<void> selfTest(SelfTest t) async {
    await t.tap('zoom-4');
    await t.tap('contrast');
    await t.tap('invert');
    await t.tap('guide-0.15');
    await t.tap('view', fy: .7);
    await t.tap('freeze');
    await t.until(() => frozen && !busy, 'frozen frame');
    t.check(
      zoom == 4 && contrast && inverted && frozen,
      '4× high contrast, inverted, frozen',
    );
    t.check(
      band == .15 && (position - .7).abs() < .02,
      'guide follows the tap at 4×',
    );
    await t.screenshot('reading');
    await t.tap('freeze');
    t.check(!frozen, 'resumed');
  }
}
