// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

import 'outline.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Parcel measure', builder: ParcelMeasure.new));
}

class ParcelMeasure extends InspectionPage {
  const ParcelMeasure(super.camera, {super.key});

  @override
  State<ParcelMeasure> createState() => _ParcelMeasureState();
}

class _ParcelMeasureState extends InspectionState<ParcelMeasure> {
  @override
  String get title => 'Parcel measure';

  Reference reference = Reference.a4;
  Outline? box;
  double? scale;
  bool get calibrated => scale != null;

  @override
  String get hint {
    if (frozen && box == null) {
      return 'No rectangle. Try a plain contrasting surface with all edges visible.';
    }
    if (frozen) {
      return calibrated
          ? 'Check that the outline follows the parcel.'
          : 'Check the outline before setting the scale.';
    }
    return calibrated
        ? 'Replace the reference with one flat parcel.'
        : 'Place the reference flat under a fixed overhead camera.';
  }

  @override
  CustomPainter? get markings => box == null ? null : _Edges(box!.points);

  Future<void> detect() => perform(() async {
    if (!frozen) toggleFreeze();
    final image = current;
    if (image == null) throw StateError('Wait for a camera frame');
    box = findOutline(await imagePixels(image), image.width, image.height);
  });

  void resume() {
    box = null;
    toggleFreeze();
  }

  void calibrate() {
    final value = box!.scaleFor(reference.length, reference.width);
    if (value == null) {
      setState(
        () => message = 'Shape does not match the reference. Check the paper size and camera angle.',
      );
      return;
    }
    scale = value;
    resume();
  }

  @override
  List<Widget> controls() {
    final rect = box, mm = scale;
    return [
      if (mm == null) ...[
        const DemoText('1   Choose reference', bold: true),
        DemoChoice<Reference>(
          keyPrefix: 'ref',
          values: Reference.values,
          selected: reference,
          label: (v) => v.name.toUpperCase(),
          onSelected: (v) => setState(() {
            reference = v;
            message = null;
          }),
        ),
        DemoText(
          '${reference.length.round()} × ${reference.width.round()} mm',
          size: 30,
        ),
      ] else ...[
        const DemoText('2   Measure parcel', bold: true),
        DemoText(
          'Scale   ${mm.toStringAsFixed(3)} mm / px',
          color: DemoColors.good,
        ),
        if (rect != null)
          DemoPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const DemoText('Length × width', color: DemoColors.dim),
                DemoText(
                  '${(rect.length * mm).round()} × ${(rect.width * mm).round()} mm',
                  size: 35,
                  bold: true,
                ),
              ],
            ),
          ),
      ],
      const DemoText(
        'Keep the camera fixed. Measure at the same height as the reference.',
        size: 22,
        color: DemoColors.dim,
      ),
      if (!frozen)
        DemoButton(
          key: const ValueKey('detect'),
          label: calibrated ? 'Measure' : 'Find reference',
          primary: true,
          icon: Icons.crop_free,
          onPressed: detect,
        )
      else ...[
        if (!calibrated && rect != null)
          DemoButton(
            key: const ValueKey('calibrate'),
            label: 'Set scale',
            primary: true,
            onPressed: calibrate,
          ),
        DemoButton(
          key: const ValueKey('resume'),
          label: calibrated ? 'Next parcel' : 'Try again',
          onPressed: resume,
        ),
      ],
      if (calibrated)
        DemoButton(
          key: const ValueKey('reset'),
          height: 65,
          label: 'Reset scale',
          onPressed: () {
            if (frozen) resume();
            setState(() => scale = null);
          },
        ),
    ];
  }

  @override
  Future<void> selfTest(SelfTest t) async {
    await t.tap('detect');
    await t.until(() => !busy, 'camera outline');
    t.check(frozen, 'analysed the camera frame');
    await t.tap('resume');
    // Known dimensions in lieu of physical paper under the camera.
    Future<void> target(Size size, double angle, bool dark) async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawColor(dark ? Colors.white : Colors.black, BlendMode.src);
      canvas.translate(320, 240);
      canvas.rotate(angle);
      canvas.drawRect(
        Offset(-size.width / 2, -size.height / 2) & size,
        Paint()..color = dark ? Colors.black : Colors.white,
      );
      final drawing = recorder.endRecording();
      holdPhoto(await drawing.toImage(640, 480));
      drawing.dispose();
      await detect();
      await t.pause(300);
    }

    await target(const Size(445.5, 315), 0, false);
    t.check(
      box != null && box!.scaleFor(100, 100) == null,
      'reject a mismatched reference',
    );
    await t.tap('calibrate');
    t.check(calibrated && (scale! - 2 / 3).abs() < .01, 'A4 reference');
    await target(const Size(360, 180), .43, true);
    final rect = box!;
    t.check(
      (rect.length * scale! - 240).abs() < 2 &&
          (rect.width * scale! - 120).abs() < 2,
      'rotated dark parcel ${rect.length * scale!} × ${rect.width * scale!} mm, expected 240 × 120',
    );
    await t.screenshot('parcel');
    await t.tap('reset');
    t.check(!calibrated && !frozen && box == null, 'reset');
  }
}

enum Reference {
  a4(297, 210),
  a5(210, 148),
  a6(148, 105);

  const Reference(this.length, this.width);
  final double length, width;
}

class _Edges extends CustomPainter {
  _Edges(this.points);
  final List<Offset> points;
  @override
  void paint(Canvas canvas, Size size) {
    final corners = [for (final p in points) p.scale(size.width, size.height)];
    final path = Path()..addPolygon(corners, true);
    final pen = Paint()..color = DemoColors.good;
    canvas.drawPath(
      path,
      pen
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    for (final p in corners) {
      canvas.drawCircle(p, 6, pen..style = PaintingStyle.fill);
    }
  }

  @override
  bool shouldRepaint(_Edges old) => old.points != points;
}
