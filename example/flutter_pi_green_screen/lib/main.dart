// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Green screen', builder: GreenScreen.new));
}

class GreenScreen extends InspectionPage {
  const GreenScreen(super.camera, {super.key});

  @override
  State<GreenScreen> createState() => _GreenScreenState();
}

class _GreenScreenState extends StudioState<GreenScreen> {
  @override
  String get title => 'Green screen';

  final output = PixelBuffer();
  Uint8List? backdrop;
  bool blue = false;
  int tolerance = 40;
  bool original = false;
  bool captureNext = false;
  String background = 'Sunset';
  @override
  String get hint =>
      'Place the subject in front of a saturated, evenly lit green or blue screen.';
  @override
  void initState() {
    super.initState();
    if (demoEnv('BACKGROUND') != null) load();
  }

  Future<void> load() => perform(() async {
    final codec = await ui.instantiateImageCodec(
      await File(demoEnv('BACKGROUND')!).readAsBytes(),
      targetWidth: previewSize.width,
      targetHeight: previewSize.height,
    );
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        backdrop = await imagePixels(image);
      } finally {
        image.dispose();
      }
      background = 'Photo';
      original = false;
    } finally {
      codec.dispose();
    }
  });
  @override
  Uint8List render(CameraFrame f) {
    final src = f.pixels;
    if (captureNext) {
      captureNext = false;
      backdrop = Uint8List.fromList(src);
      setState(() {
        background = 'Captured';
        original = false;
      });
    }
    if (original) return src;
    final out = output.forFrame(f);
    if (backdrop == null || backdrop!.length != src.length) {
      backdrop = sky(f.width, f.height, background == 'Night');
    }
    composite(src, backdrop!, out, blue, tolerance);
    return out;
  }

  @override
  List<Widget> controls() => [
    DemoChoice<bool>(
      keyPrefix: 'key',
      values: const [false, true],
      selected: blue,
      label: (v) => v ? 'Blue' : 'Green',
      onSelected: (v) => setState(() => blue = v),
    ),
    const DemoText('Key strength', bold: true),
    DemoChoice<int>(
      keyPrefix: 'strength',
      values: const [70, 40, 15],
      selected: tolerance,
      label: (v) => v == 70
          ? 'Low'
          : v == 40
          ? 'Mid'
          : 'High',
      onSelected: (v) => setState(() => tolerance = v),
    ),
    DemoText('Backdrop   •   $background', bold: true),
    DemoChoice<String>(
      keyPrefix: 'scene',
      values: const ['Sunset', 'Night'],
      selected: background,
      onSelected: (v) => setState(() {
        background = v;
        backdrop = null;
        original = false;
      }),
    ),
    if (demoEnv('BACKGROUND') != null)
      DemoButton(label: 'Load photo', height: 62, onPressed: load),
    DemoButton(
      key: const ValueKey('take'),
      label: 'Use scene as backdrop',
      height: 66,
      onPressed: () => captureNext = true,
    ),
    DemoButton(
      key: const ValueKey('raw'),
      label: 'Show original',
      selected: original,
      height: 62,
      onPressed: () => setState(() => original = !original),
    ),
    saveButton(enabled: !original),
  ];
  @override
  Future<void> selfTest(SelfTest t) async {
    final sample = Uint8List.fromList([20, 240, 40, 255, 170, 20, 50, 255]);
    final out = Uint8List(8);
    composite(sample, Uint8List(8), out, false, 40);
    t.check(
      out[1] == 0 && out[4] == 170,
      'keyed background retains foreground',
    );
    if (demoEnv('BACKGROUND') != null) {
      await t.until(() => !busy, 'photo loading');
      t.check(background == 'Photo', 'loaded supplied background');
    }
    await t.tap('take');
    await t.until(() => background == 'Captured', 'scene');
    await t.tap('scene-Night');
    await t.tap('key-true');
    await t.tap('strength-15');
    t.check(
      background == 'Night' && blue && tolerance == 15,
      'backdrop and key controls',
    );
    await t.screenshot('key');
    await t.tap('save');
    await t.until(() => !busy, 'PNG');
    t.check(saved?.existsSync() ?? false, 'saved composite');
  }
}

void composite(
  Uint8List source,
  Uint8List bg,
  Uint8List out,
  bool blue,
  int threshold,
) {
  for (var i = 0; i < out.length; i += 4) {
    final a = source[i], b = source[i + (blue ? 1 : 2)];
    final excess = source[i + (blue ? 2 : 1)] - (a > b ? a : b);
    final mix = ((excess - threshold) * 8).clamp(0, 256);
    for (var j = i; j < i + 3; j++) {
      out[j] = (source[j] * (256 - mix) + bg[j] * mix) >> 8;
    }
    out[i + 3] = 255;
  }
}

Uint8List sky(int w, int h, bool night) {
  final pixels = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final p = (y * w + x) * 4;
      final v = y * 160 ~/ h;
      final star = night && ((x * 911 + y * 37 + x * y) % 1151 == 0);
      final sun =
          !night &&
          (x - w * .72) * (x - w * .72) + (y - h * .61) * (y - h * .61) <
              h * h * .01;
      final hill = y > h * .87 - ((x - w * .4).abs() * .28);
      pixels[p] = hill
          ? 23
          : star || sun
          ? 255
          : night
          ? 12 + v ~/ 5
          : 85 + v;
      pixels[p + 1] = hill
          ? 25
          : star || sun
          ? 234
          : night
          ? 20 + v ~/ 4
          : 45 + v ~/ 2;
      pixels[p + 2] = hill
          ? 54
          : star
          ? 255
          : night
          ? 56 + v ~/ 2
          : 154 - v ~/ 3;
      pixels[p + 3] = 255;
    }
  }
  return pixels;
}
