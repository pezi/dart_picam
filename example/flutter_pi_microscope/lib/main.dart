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
  runApp(DemoApp(title: 'Microscope', builder: Microscope.new));
}

class Microscope extends InspectionPage {
  const Microscope(super.camera, {super.key});

  @override
  State<Microscope> createState() => _MicroscopeState();
}

class _MicroscopeState extends InspectionState<Microscope> {
  @override
  Resolution get previewSize =>
      !widget.camera.info.isUsb ? const Resolution(1280, 960) : Resolution.vga;

  @override
  String get title => 'Microscope';

  Tool tool = Tool.measure;
  final marks = <Mark>[];
  Offset? start;
  int reference = 10;
  double? mmPerPixel;
  File? saved;

  @override
  String get hint {
    if (!frozen) return 'Freeze a detail to measure it or add numbered pins.';
    if (tool == Tool.pin) return 'Tap to add a numbered pin.';
    final target = tool == Tool.calibrate
        ? 'a $reference mm span'
        : 'the distance';
    return 'Tap the ${start == null ? 'start' : 'end'} of $target. Drag to pan.';
  }

  @override
  Future<void> toggleFreeze() async {
    await super.toggleFreeze();
    if (!mounted) return;
    marks.clear();
    start = null;
  }

  @override
  void tapImage(Offset position) {
    if (!frozen) return;
    setState(() {
      message = null;
      if (tool == Tool.pin) {
        final n = marks.where((m) => m.end == null).length + 1;
        marks.add(Mark(position, null, '$n'));
        return;
      }
      final first = start;
      if (first == null) {
        start = position;
        return;
      }
      final px = (first - position)
          .scale(current!.width.toDouble(), current!.height.toDouble())
          .distance;
      if (px < 1 || (tool == Tool.calibrate && px < 20)) {
        message = 'Choose a longer span for accuracy.';
        return;
      }
      start = null;
      if (tool == Tool.calibrate) {
        mmPerPixel = reference / px;
        marks.clear();
        tool = Tool.measure;
        message = 'Calibrated using $reference mm. Keep the camera fixed.';
      } else {
        final scale = mmPerPixel;
        marks.add(
          Mark(
            first,
            position,
            scale == null
                ? '${px.toStringAsFixed(1)} px'
                : '${(px * scale).toStringAsFixed(2)} mm',
          ),
        );
      }
    });
  }

  @override
  CustomPainter get markings => MarkPainter(List.of(marks), start);

  Future<void> save() => perform(() async {
    final image = current!;
    final size = Size(image.width.toDouble(), image.height.toDouble());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImage(image, Offset.zero, Paint());
    markings.paint(canvas, size);
    final drawing = recorder.endRecording();
    try {
      final annotated = await drawing.toImage(image.width, image.height);
      try {
        final png = await annotated.toByteData(format: ui.ImageByteFormat.png);
        saved = await saveImage(
          'microscope',
          'png',
          Uint8List.sublistView(png!),
        );
        message = 'Saved ${saved!.path}';
      } finally {
        annotated.dispose();
      }
    } finally {
      drawing.dispose();
    }
  });

  @override
  List<Widget> controls() => [
    zoomButtons,
    freezeButton,
    DemoText(
      mmPerPixel == null
          ? 'Scale   •   pixels'
          : 'Scale   •   ${(mmPerPixel! * 100).toStringAsFixed(2)} mm / 100 px',
      color: DemoColors.good,
    ),
    if (frozen) ...[
      DemoChoice<Tool>(
        keyPrefix: 'tool',
        values: Tool.values,
        selected: tool,
        label: (v) => switch (v) {
          Tool.measure => 'Measure',
          Tool.pin => 'Pin',
          Tool.calibrate => 'Calibrate',
        },
        onSelected: (v) => setState(() {
          tool = v;
          start = null;
          message = null;
        }),
      ),
      if (tool == Tool.calibrate) ...[
        const DemoText('Known distance (mm)'),
        DemoChoice<int>(
          keyPrefix: 'ref',
          values: const [1, 5, 10, 50],
          selected: reference,
          onSelected: (v) => setState(() {
            reference = v;
            start = null;
          }),
        ),
      ] else if (marks.isNotEmpty)
        DemoText(
          marks.last.end == null ? 'Pin ${marks.last.label}' : marks.last.label,
          size: 34,
          bold: true,
        ),
      Row(
        children: [
          Expanded(
            child: DemoButton(
              key: const ValueKey('undo'),
              label: 'Undo',
              height: 65,
              icon: Icons.undo,
              onPressed: start == null && marks.isEmpty
                  ? null
                  : () => setState(() {
                      if (start != null) {
                        start = null;
                      } else {
                        marks.removeLast();
                      }
                      message = null;
                    }),
            ),
          ),
          SizedBox(width: 8 * unitOf(context)),
          Expanded(
            child: DemoButton(
              key: const ValueKey('save'),
              label: busy ? 'Saving…' : 'Save PNG',
              height: 65,
              onPressed: start != null ? null : save,
            ),
          ),
        ],
      ),
    ],
    if (mmPerPixel != null)
      DemoButton(
        label: 'Reset scale & clear marks',
        height: 62,
        onPressed: () => setState(() {
          mmPerPixel = null;
          marks.clear();
          start = null;
          message = null;
        }),
      ),
  ];

  @override
  Future<void> selfTest(SelfTest t) async {
    await t.tap('freeze');
    await t.until(
      () => frozen && !busy && t.find('tool-calibrate') != null,
      'frozen frame and calibration controls',
    );
    await t.tap('tool-calibrate');
    await t.tap('view', fx: .25);
    await t.tap('view', fx: .75);
    await t.tap('zoom-2');
    await t.tap('view', fx: .25);
    await t.tap('view', fx: .75);
    t.check(
      frozen &&
          mmPerPixel != null &&
          marks.length == 1 &&
          (double.parse(marks.first.label.split(' ').first) - 5).abs() < .1,
      'half the 10 mm span at 2×',
    );
    await t.tap('tool-pin');
    await t.tap('view', fy: .3);
    await t.tap('view', fy: .7);
    await t.tap('undo');
    t.check(marks.length == 2 && marks.last.label == '1', 'pin and undo');
    await t.tap('save');
    await t.until(() => !busy, 'PNG');
    t.check(
      saved != null && saved!.lengthSync() > 100,
      'annotated PNG ${saved?.path}',
    );
    await t.screenshot('marked');
    await t.tap('freeze');
    t.check(
      !frozen && marks.isEmpty && mmPerPixel != null,
      'resume clears marks and keeps scale',
    );
  }
}

enum Tool { measure, pin, calibrate }

class Mark {
  const Mark(this.start, this.end, this.label);
  final Offset start;
  final Offset? end;
  final String label;
}

class MarkPainter extends CustomPainter {
  MarkPainter(this.marks, this.start);
  final List<Mark> marks;
  final Offset? start;

  @override
  void paint(Canvas canvas, Size size) {
    Offset at(Offset p) => p.scale(size.width, size.height);
    final paint = Paint()
      ..color = Colors.yellowAccent
      ..strokeWidth = 2;
    void dot(Offset p) {
      canvas.drawCircle(p, 6, Paint());
      canvas.drawCircle(p, 4, paint);
    }

    if (start != null) dot(at(start!));
    for (final mark in marks) {
      final a = at(mark.start);
      final b = at(mark.end ?? mark.start);
      if (mark.end != null) {
        canvas.drawLine(a, b, Paint()..strokeWidth = 4);
        canvas.drawLine(a, b, paint);
        dot(b);
      }
      dot(a);
      final label = TextPainter(
        text: TextSpan(
          text: mark.label,
          style: const TextStyle(
            color: Colors.yellowAccent,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final mid = (a + b) / 2;
      final pos = Offset(
        (mid.dx - label.width / 2).clamp(5.0, size.width - label.width - 5),
        mid.dy < label.height + 18 ? mid.dy + 10 : mid.dy - label.height - 10,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          (pos & label.size).inflate(4),
          const Radius.circular(5),
        ),
        Paint()..color = Colors.black87,
      );
      label.paint(canvas, pos);
      label.dispose();
    }
  }

  @override
  bool shouldRepaint(MarkPainter old) => true;
}
