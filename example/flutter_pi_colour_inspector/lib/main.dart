// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Colour inspector', builder: ColourInspector.new));
}

class ColourInspector extends InspectionPage {
  const ColourInspector(super.camera, {super.key});

  @override
  State<ColourInspector> createState() => _ColourInspectorState();
}

class _ColourInspectorState extends InspectionState<ColourInspector> {
  @override
  String get title => 'Colour inspector';

  Offset point = const Offset(.5, .5);
  Rgb? sample;
  int radius = 2;
  int count = 0;

  @override
  String get hint => 'Tap a colour to sample it. Freeze for a steady reading.';

  @override
  void Function(CameraFrame) get frameHandler => _onFrame;

  void _onFrame(CameraFrame frame) {
    if (count++ % 3 != 0) return;
    final value = sampleRgb(
      frame.pixels,
      frame.width,
      frame.height,
      point,
      radius: radius,
    );
    if (sample != value) setState(() => sample = value);
  }

  @override
  void tapImage(Offset position) {
    setState(() => point = position);
    if (frozen) readStill();
  }

  @override
  Future<void> toggleFreeze() async {
    await super.toggleFreeze();
    if (!mounted) return;
    if (frozen) readStill();
  }

  Future<void> readStill() => perform(() async {
    final image = current!;
    final bytes = await imagePixels(image);
    sample = sampleRgb(bytes, image.width, image.height, point, radius: radius);
  });

  @override
  CustomPainter get markings => _Target(point);

  @override
  List<Widget> controls() {
    final rgb = sample;
    if (rgb == null) return [const LinearProgressIndicator()];
    final colour = Color.fromARGB(255, rgb.r, rgb.g, rgb.b);
    final hsv = HSVColor.fromColor(colour);
    final opposite = hsv.withHue((hsv.hue + 180) % 360).toColor();
    Widget swatch(Color c, String name) => Container(
      padding: EdgeInsets.all(18 * unitOf(context)),
      decoration: BoxDecoration(
        color: c,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white24),
      ),
      child: DemoText(
        '$name\n${hex(c)}',
        size: 29,
        bold: true,
        color: c.computeLuminance() > .18 ? Colors.black : Colors.white,
      ),
    );
    final diameter = 2 * radius + 1;
    return [
      swatch(colour, colourName(hsv)),
      DemoText('RGB   ${rgb.r}   ${rgb.g}   ${rgb.b}', bold: true),
      DemoText(
        'HSV   ${hsv.hue.round() % 360}°   ${(100 * hsv.saturation).round()}%   ${(100 * hsv.value).round()}%',
        bold: true,
      ),
      swatch(opposite, 'Complement'),
      DemoChoice<int>(
        keyPrefix: 'patch',
        values: const [1, 5, 11],
        selected: diameter,
        label: (n) => '$n×$n',
        onSelected: (n) {
          setState(() => radius = n ~/ 2);
          if (frozen) readStill();
        },
      ),
      freezeButton,
    ];
  }

  @override
  Future<void> selfTest(SelfTest t) async {
    await t.tap('freeze');
    await t.until(() => !busy, 'frame read');
    await t.tap('patch-1');
    await t.until(() => !busy, 'single pixel');
    await t.tap('view', fx: .25, fy: .75);
    await t.until(() => !busy, 'colour sample');
    final img = current!;
    final x = (point.dx * img.width).floor(),
        y = (point.dy * img.height).floor();
    final index = (y * img.width + x) * 4;
    final data = await imagePixels(img);
    t.check(
      frozen &&
          radius == 0 &&
          (point - const Offset(.25, .75)).distance < .01 &&
          sample == (r: data[index], g: data[index + 1], b: data[index + 2]),
      'frozen sample matches pixel ($x, $y)',
    );
    await t.screenshot('sample');
    await t.tap('freeze');
    final before = count;
    await t.until(() => count > before + 3, 'live sampling');
  }
}

String hex(Color c) =>
    '#${(c.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase()}';

String colourName(HSVColor hsv) {
  if (hsv.value < .10) return 'Black';
  if (hsv.saturation < .12) return hsv.value > .92 ? 'White' : 'Grey';
  if (hsv.hue >= 15 && hsv.hue < 50 && hsv.value < .65) return 'Brown';
  const names = [
    'Red',
    'Orange',
    'Yellow',
    'Lime',
    'Green',
    'Jade',
    'Cyan',
    'Azure',
    'Blue',
    'Violet',
    'Magenta',
    'Rose',
  ];
  return names[(hsv.hue / 30).round() % 12];
}

class _Target extends CustomPainter {
  _Target(this.point);
  final Offset point;
  @override
  void paint(Canvas canvas, Size size) {
    final p = point.scale(size.width, size.height);
    final pen = Paint()..style = PaintingStyle.stroke;
    for (final width in [5.0, 2.0]) {
      pen
        ..strokeWidth = width
        ..color = width == 5 ? Colors.black : Colors.white;
      canvas.drawCircle(p, 15, pen);
      for (final d in const [
        Offset(1, 0),
        Offset(-1, 0),
        Offset(0, 1),
        Offset(0, -1),
      ]) {
        canvas.drawLine(p + d * 10, p + d * 24, pen);
      }
    }
  }

  @override
  bool shouldRepaint(_Target old) => old.point != point;
}
