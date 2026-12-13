// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Star trails', builder: StarTrails.new));
}

class StarTrails extends InspectionPage {
  const StarTrails(super.camera, {super.key});

  @override
  State<StarTrails> createState() => _StarTrailsState();
}

class _StarTrailsState extends TrailState<StarTrails> {
  @override
  String get title => 'Star trails';

  int shutter = 0;
  int gain = 0;
  @override
  Resolution get previewSize =>
      widget.camera.info.isUsb ? Resolution.vga : const Resolution(1280, 960);
  @override
  double get previewFps => 5;
  @override
  String get hint => running
      ? 'Stacking bright pixels. Keep the camera still.'
      : frames > 0
      ? 'Save before starting another exposure.'
      : 'Use a tripod. Set focus to infinity if your lens permits.';
  void exposure(int value, bool time) {
    try {
      if (time) {
        // Leave enough frame time for the requested shutter.
        if (!widget.camera.info.isUsb) {
          widget.camera.frameRate = value > 200 ? 1 : 5;
        }
        widget.camera.exposureTime = value == 0
            ? null
            : Duration(milliseconds: value);
        shutter = value;
      } else {
        widget.camera.analogueGain = value == 0 ? null : value.toDouble();
        gain = value;
      }
      setState(() => message = null);
    } catch (e) {
      setState(() => message = '$e');
    }
  }

  @override
  List<Widget> settings() => [
    const DemoText('Shutter per frame', bold: true),
    DemoChoice<int>(
      keyPrefix: 'shutter',
      values: const [0, 25, 100, 180, 950],
      selected: shutter,
      label: (v) => v == 0 ? 'Auto' : '$v ms',
      onSelected: (v) => exposure(v, true),
    ),
    const DemoText('Gain', bold: true),
    DemoChoice<int>(
      keyPrefix: 'gain',
      values: const [0, 2, 4, 8],
      selected: gain,
      label: (v) => v == 0 ? 'Auto' : '$v×',
      onSelected: (v) => exposure(v, false),
    ),
    const DemoText('Duration', bold: true),
    DemoChoice<int>(
      keyPrefix: 'min',
      values: const [0, 5, 15, 60],
      selected: minutes,
      label: (v) => v == 0 ? 'Open' : '$v min',
      onSelected: (v) => setState(() => minutes = v),
    ),
  ];
  @override
  Future<void> selfTest(SelfTest t) async {
    if (!widget.camera.info.isUsb) {
      await t.tap('shutter-950');
      await t.until(
        () => (widget.camera.metadata?.exposureTime.inMilliseconds ?? 0) > 500,
        'long shutter',
        seconds: 12,
      );
      t.log('exposure ${widget.camera.metadata?.exposureTime}');
    }
    await t.tap('shutter-25');
    await t.tap('gain-2');
    await t.tap('min-5');
    t.check(
      minutes == 5 &&
          (widget.camera.info.isUsb || (shutter == 25 && gain == 2)),
      'manual exposure and timer',
    );
    await super.selfTest(t);
  }
}
