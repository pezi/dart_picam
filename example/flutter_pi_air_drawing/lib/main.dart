// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:typed_data';

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Air drawing', builder: AirDrawing.new));
}

class AirDrawing extends InspectionPage {
  const AirDrawing(super.camera, {super.key});

  @override
  State<AirDrawing> createState() => _AirDrawingState();
}

class _AirDrawingState extends StudioState<AirDrawing> {
  @override
  String get title => 'Air drawing';

  Rgb target = (r: 225, g: 35, b: 25);
  Offset? sample;
  Offset? tip;
  bool drawing = false;
  Color ink = Colors.yellowAccent;
  final strokes = <Stroke>[];
  int points = 0;
  bool start = true;
  @override
  String get hint =>
      'Hold up a vivid marker, tap its tip and switch on Draw. Hide it to lift the pen.';
  @override
  void tapImage(Offset position) => sample = position;
  @override
  void Function(CameraFrame) get frameHandler => _onFrame;

  void _onFrame(CameraFrame frame) {
    final p = sample;
    if (p != null) {
      sample = null;
      final value = sampleRgb(frame.pixels, frame.width, frame.height, p);
      final hsv = HSVColor.fromColor(
        Color.fromARGB(255, value.r, value.g, value.b),
      );
      if (hsv.saturation < .35 || hsv.value < .25) {
        message = 'Choose a brighter, more saturated marker.';
      } else {
        target = value;
        message = null;
        start = true;
      }
    }
    track(locate(frame.pixels, frame.width, frame.height, target));
    setState(() {});
  }

  void track(Offset? point) {
    if (point == null || tip == null || (point - tip!).distance > .18) {
      start = true;
    }
    tip = point;
    if (!drawing || point == null) return;
    if (points >= 12000) {
      drawing = false;
      message = 'Canvas full. Save or clear the drawing.';
      return;
    }
    if (start) {
      strokes.add(Stroke(ink));
      start = false;
    }
    final line = strokes.last.points;
    if (line.isEmpty || (line.last - point).distance > .004) {
      line.add(point);
      points++;
    }
  }

  @override
  CustomPainter get markings => InkLayer(strokes, tip);
  @override
  void drawOverlay(Canvas canvas, Size size) =>
      InkLayer(strokes, null).paint(canvas, size);
  @override
  List<Widget> controls() => [
    Row(
      children: [
        Icon(
          Icons.circle,
          color: Color.fromARGB(255, target.r, target.g, target.b),
          size: 38 * unitOf(context),
        ),
        DemoText(tip == null ? '  Looking for marker' : '  Tracking marker'),
      ],
    ),
    const DemoText('Ink colour', bold: true),
    Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        for (final c in const [
          Colors.yellowAccent,
          Colors.cyanAccent,
          Colors.pinkAccent,
          Colors.white,
        ])
          IconButton(
            icon: Icon(
              ink == c ? Icons.check_circle : Icons.circle,
              color: c,
              size: 40 * unitOf(context),
            ),
            onPressed: () => setState(() {
              ink = c;
              start = true;
            }),
          ),
      ],
    ),
    DemoButton(
      key: const ValueKey('pen'),
      label: drawing ? 'Lift pen' : 'Draw',
      selected: drawing,
      onPressed: () => setState(() {
        drawing = !drawing;
        start = true;
        message = null;
      }),
    ),
    DemoButton(
      key: const ValueKey('undo'),
      label: 'Undo stroke',
      height: 65,
      onPressed: strokes.isEmpty
          ? null
          : () => setState(() {
              points -= strokes.removeLast().points.length;
              start = true;
            }),
    ),
    DemoButton(
      key: const ValueKey('clear'),
      label: 'Clear',
      height: 65,
      onPressed: () => setState(() {
        strokes.clear();
        points = 0;
        start = true;
        message = null;
        drawing = false;
      }),
    ),
    saveButton(enabled: points > 0),
  ];
  @override
  Future<void> selfTest(SelfTest t) async {
    await t.tap('pen');
    final data = Uint8List(160 * 120 * 4);
    for (var y = 52; y < 68; y++) {
      for (var x = 32; x < 48; x++) {
        data[(y * 160 + x) * 4] = 240;
      }
    }
    final p = locate(data, 160, 120, (r: 240, g: 0, b: 0));
    t.check(
      drawing && p != null && (p - const Offset(.25, .5)).distance < .04,
      'red marker centroid',
    );
    track(null);
    track(p);
    track(const Offset(.35, .55));
    track(null);
    track(const Offset(.65, .5));
    t.check(strokes.length >= 2, 'lost marker lifts pen');
    await t.tap('pen');
    await t.tap('save');
    await t.until(() => !busy, 'saved drawing');
    t.check(saved?.existsSync() ?? false, 'saved strokes');
    await t.tap('clear');
    t.check(points == 0 && !drawing, 'clear');
  }
}

class Stroke {
  Stroke(this.colour);
  final Color colour;
  final points = <Offset>[];
}

class InkLayer extends CustomPainter {
  InkLayer(this.strokes, this.tip);
  final List<Stroke> strokes;
  final Offset? tip;
  @override
  void paint(Canvas canvas, Size size) {
    Offset at(Offset p) => p.scale(size.width, size.height);
    final pen = Paint()
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final s in strokes) {
      pen.color = s.colour;
      if (s.points.length == 1) {
        canvas.drawCircle(
          at(s.points.first),
          3,
          pen..style = PaintingStyle.fill,
        );
      } else {
        canvas.drawPath(
          Path()..addPolygon(s.points.map(at).toList(), false),
          pen..style = PaintingStyle.stroke,
        );
      }
    }
    if (tip != null) {
      canvas.drawCircle(
        at(tip!),
        13,
        pen
          ..style = PaintingStyle.stroke
          ..color = Colors.white
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(InkLayer old) => true;
}

/// Largest connected patch of matching chromaticity on a quarter-size grid.
/// Comparing channel fractions makes moderate brightness changes tolerable.
Offset? locate(Uint8List pixels, int width, int height, Rgb colour) {
  final w = width ~/ 4, h = height ~/ 4;
  final mask = Uint8List(w * h);
  final total = colour.r + colour.g + colour.b;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = (y * width + x) * 16;
      final r = pixels[i], g = pixels[i + 1], b = pixels[i + 2];
      final sum = r + g + b;
      if (sum < 100) continue;
      final diff =
          (r * total - colour.r * sum).abs() +
          (g * total - colour.g * sum).abs() +
          (b * total - colour.b * sum).abs();
      if (diff * 5 < sum * total) mask[y * w + x] = 1;
    }
  }
  int best = 5;
  Offset? centre;
  final queue = Int32List(mask.length);
  for (var i = 0; i < mask.length; i++) {
    if (mask[i] == 0) continue;
    var n = 1, sx = 0, sy = 0;
    queue[0] = i;
    mask[i] = 0;
    void visit(int p) {
      if (mask[p] != 0) {
        mask[p] = 0;
        queue[n++] = p;
      }
    }

    for (var j = 0; j < n; j++) {
      final p = queue[j], x = p % w, y = p ~/ w;
      sx += x;
      sy += y;
      if (x > 0) visit(p - 1);
      if (x < w - 1) visit(p + 1);
      if (y > 0) visit(p - w);
      if (y < h - 1) visit(p + w);
    }
    if (n > best && n < mask.length ~/ 5) {
      best = n;
      centre = Offset(sx / n / w, sy / n / h);
    }
  }
  return centre;
}
