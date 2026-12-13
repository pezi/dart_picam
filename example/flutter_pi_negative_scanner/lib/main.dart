// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

import 'film.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Film scanner', builder: NegativeScanner.new));
}

class NegativeScanner extends InspectionPage {
  const NegativeScanner(super.camera, {super.key});

  @override
  State<NegativeScanner> createState() => _NegativeScannerState();
}

class _NegativeScannerState extends InspectionState<NegativeScanner> {
  @override
  String get title => 'Film scanner';

  Uint8List? photo;
  Rgb base = clearFilm;
  double ev = 0;
  bool original = false;
  File? saved;

  @override
  String get hint => frozen
      ? 'Tap an unexposed film edge to remove its colour cast.'
      : 'Backlight the negative evenly and fill the frame.';

  @override
  ColorFilter? get filter =>
      original ? null : ColorFilter.matrix(filmMatrix(base, ev));

  Future<void> capture() => perform(() async {
    final jpeg = await widget.camera.capturePhoto();
    final codec = await ui.instantiateImageCodec(
      jpeg,
      targetWidth: 800,
      allowUpscaling: false,
    );
    try {
      final frame = await codec.getNextFrame();
      photo = jpeg;
      holdPhoto(frame.image);
    } finally {
      codec.dispose();
    }
  });

  @override
  void tapImage(Offset position) {
    if (!frozen) return;
    perform(() async {
      final image = current!;
      final bytes = await imagePixels(image);
      final value = sampleRgb(
        bytes,
        image.width,
        image.height,
        position,
        radius: 4,
      );
      if (value.r < 16 || value.g < 16 || value.b < 16) {
        message = 'Too dark. Choose a clear, backlit edge.';
        return;
      }
      base = value;
      original = false;
    });
  }

  Future<void> save() => perform(() async {
    final converted = await positive(photo!, base, ev);
    saved = await saveImage('film_scans', 'jpg', converted);
    message = 'Saved ${saved!.path}';
  });

  @override
  List<Widget> controls() => [
    DemoChoice<bool>(
      keyPrefix: 'show',
      values: const [false, true],
      selected: original,
      label: (v) => v ? 'Negative' : 'Positive',
      onSelected: (v) => setState(() => original = v),
    ),
    DemoText('Exposure   ${ev.toStringAsFixed(1)} EV', bold: true),
    Row(
      children: [
        DemoButton(
          key: const ValueKey('less'),
          icon: Icons.remove,
          onPressed: ev <= -2
              ? null
              : () => setState(() {
                  original = false;
                  ev -= .5;
                }),
        ),
        Expanded(
          child: Center(
            child: DemoButton(
              label: 'Reset',
              height: 65,
              onPressed: () => setState(() => ev = 0),
            ),
          ),
        ),
        DemoButton(
          key: const ValueKey('more'),
          icon: Icons.add,
          onPressed: ev >= 2
              ? null
              : () => setState(() {
                  original = false;
                  ev += .5;
                }),
        ),
      ],
    ),
    DemoText('Film base   ${base.r}  ${base.g}  ${base.b}', bold: true),
    DemoButton(
      key: const ValueKey('clear'),
      label: 'Reset colour',
      height: 65,
      onPressed: base == clearFilm
          ? null
          : () => setState(() => base = clearFilm),
    ),
    if (!frozen)
      DemoButton(
        key: const ValueKey('capture'),
        label: busy ? 'Capturing…' : 'Capture',
        primary: true,
        icon: Icons.camera_alt_outlined,
        onPressed: capture,
      )
    else ...[
      DemoButton(
        key: const ValueKey('save'),
        label: busy ? 'Saving…' : 'Save positive',
        primary: true,
        icon: Icons.save_outlined,
        onPressed: save,
      ),
      DemoButton(
        key: const ValueKey('retake'),
        label: 'Next negative',
        height: 70,
        onPressed: () {
          photo = null;
          original = false;
          toggleFreeze();
        },
      ),
    ],
  ];

  @override
  Future<void> selfTest(SelfTest t) async {
    t.check(
      checkTransform(),
      'OpenCV inverts the film base and preserves BGR channel order',
    );
    await t.tap('capture');
    await t.until(() => !busy, 'photo');
    t.check(frozen && photo != null, 'captured a full photo');
    await t.tap('show-true');
    await t.tap('view');
    await t.until(() => !busy, 'base sample');
    t.check(
      base != clearFilm || message != null || !original,
      'sampled film base or rejected dark pixel',
    );
    await t.tap('more');
    t.check(!original && ev == .5, 'adjusted exposure');
    await t.screenshot('positive');
    await t.tap('save');
    await t.until(() => !busy, 'export');
    final result = saved;
    if (result == null) throw StateError(message ?? 'No JPEG');
    final size = jpegSize(photo!);
    t.check(
      t.imageSize(result.path) == '${size.width}x${size.height}',
      'full-size positive ${t.imageSize(result.path)}',
    );
    await t.tap('retake');
    t.check(!frozen && photo == null, 'next negative');
  }
}
