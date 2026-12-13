// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:typed_data';

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Retro camera', builder: RetroCamera.new));
}

class RetroCamera extends InspectionPage {
  const RetroCamera(super.camera, {super.key});

  @override
  State<RetroCamera> createState() => _RetroCameraState();
}

class _RetroCameraState extends StudioState<RetroCamera> {
  @override
  String get title => 'Retro camera';

  final output = PixelBuffer();
  int block = 3;
  Look look = Look.handheld;
  @override
  String get hint => 'Choose a palette and the size of the square pixels.';
  @override
  Uint8List render(CameraFrame f) {
    final out = output.forFrame(f);
    stylise(f.pixels, out, f.width, f.height, block, look);
    return out;
  }

  @override
  List<Widget> controls() => [
    const DemoText('Palette', bold: true),
    DemoChoice<Look>(
      keyPrefix: 'look',
      values: Look.values,
      selected: look,
      label: (v) => v.label,
      onSelected: (v) => setState(() {
        look = v;
        message = null;
      }),
    ),
    const DemoText('Pixel size', bold: true),
    DemoChoice<int>(
      keyPrefix: 'block',
      values: const [1, 3, 6, 12],
      selected: block,
      onSelected: (v) => setState(() => block = v),
    ),
    saveButton(),
  ];
  @override
  Future<void> selfTest(SelfTest t) async {
    await t.tap('look-grey');
    await t.tap('block-6');
    final before = picture.total;
    await t.until(() => picture.total > before + 2, 'monochrome');
    final out = output.bytes;
    t.check(
      look == Look.grey &&
          block == 6 &&
          out[0] == out[1] &&
          out[1] == out[2] &&
          out[0] == out[20],
      'monochrome pixel blocks',
    );
    await t.tap('look-vintage');
    await t.tap('look-arcade');
    await t.tap('look-handheld');
    await t.screenshot('retro');
    await t.tap('save');
    await t.until(() => !busy, 'PNG');
    t.check(saved?.existsSync() ?? false, 'saved filtered image');
  }
}

enum Look {
  handheld('Handheld'),
  arcade('Pixel art'),
  grey('Mono'),
  vintage('Vintage');

  const Look(this.label);
  final String label;
}

void stylise(Uint8List src, Uint8List out, int w, int h, int block, Look look) {
  const dither = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5];
  const palette = [0x102f30, 0x34634d, 0x83a953, 0xd9ed85];
  for (var y = 0; y < h; y += block) {
    for (var x = 0; x < w; x += block) {
      final i = (y * w + x) * 4;
      int r = src[i], g = src[i + 1], b = src[i + 2];
      final l = (77 * r + 150 * g + 29 * b) >> 8;
      switch (look) {
        case Look.handheld:
          final threshold = dither[(y ~/ block % 4) * 4 + x ~/ block % 4];
          final c = palette[(l * 3 + threshold * 16) >> 8];
          r = c >> 16;
          g = (c >> 8) & 255;
          b = c & 255;
        case Look.arcade:
          r = (r >> 5) * 36;
          g = (g >> 5) * 36;
          b = (b >> 6) * 85;
        case Look.grey:
          r = g = b = l;
        case Look.vintage:
          r = (r * 3 + l) ~/ 5 + 46;
          g = (g * 3 + l) ~/ 5 + 27;
          b = (b * 2 + l) ~/ 4 + 26;
      }
      for (var j = y; j < y + block && j < h; j++) {
        for (var k = x; k < x + block && k < w; k++) {
          final p = (j * w + k) * 4;
          out[p] = r;
          out[p + 1] = g;
          out[p + 2] = b;
          out[p + 3] = 255;
        }
      }
    }
  }
}
