// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';
import 'dart:typed_data';

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Plant growth', builder: PlantMonitor.new));
}

class PlantMonitor extends InspectionPage {
  const PlantMonitor(super.camera, {super.key});

  @override
  State<PlantMonitor> createState() => _PlantMonitorState();
}

class _PlantMonitorState extends StudioState<PlantMonitor> {
  @override
  String get title => 'Plant growth';

  final history = <Reading>[];
  Reading? currentReading;
  late final File file;
  int minutes = 1440;
  bool mask = false;
  int frames = 0;
  DateTime retry = DateTime(1970);
  final buffer = PixelBuffer();
  @override
  String get hint =>
      'Keep the same overhead view, plain background and lighting. Coverage is the visible leaf area.';
  @override
  void initState() {
    super.initState();
    final test = demoEnv('SELFTEST') != null;
    file = File(
      '${demoDirectory('plant_growth')}/${test ? 'test_' : ''}growth.csv',
    );
    try {
      if (file.existsSync()) {
        final lines = file.readAsLinesSync();
        for (final line in lines) {
          final r = Reading.parse(line);
          if (r != null) history.add(r);
        }
        if (history.length > 300) history.removeRange(0, history.length - 300);
      }
    } catch (e) {
      message = '$e';
    }
  }

  @override
  Uint8List render(CameraFrame frame) {
    final show = mask;
    final out = show ? buffer.forFrame(frame) : null;
    if (++frames % 10 == 0 || show) {
      final r = measure(frame.pixels, DateTime.now(), out: out);
      if (frames % 10 == 0) {
        setState(() => currentReading = r);
        if (minutes > 0 &&
            frames >= 30 &&
            !busy &&
            r.time.isAfter(retry) &&
            (history.isEmpty ||
                r.time.difference(history.last.time).inMinutes >= minutes)) {
          store(r);
        }
      }
    }
    return out ?? frame.pixels;
  }

  Future<void> store(Reading r) => perform(() async {
    retry = r.time.add(const Duration(minutes: 1));
    await file.parent.create(recursive: true);
    await file.writeAsString('${r.csv}\n', mode: FileMode.append, flush: true);
    history.add(r);
    if (history.length > 300) history.removeAt(0);
    message = 'Logged ${r.stamp}';
  });

  @override
  List<Widget> controls() {
    final r = currentReading;
    final previous = history.isEmpty ? null : history.first;
    final delta = r == null || previous == null
        ? null
        : r.cover - previous.cover;
    return [
      if (r != null) ...[
        DemoText(
          '${r.cover.toStringAsFixed(2)}% leaf area',
          bold: true,
          size: 30,
          color: DemoColors.good,
        ),
        Row(
          children: [
            Container(width: 32, height: 24, color: r.colour),
            DemoText('   RGB   ${r.red}  ${r.green}  ${r.blue}', size: 21),
          ],
        ),
        if (delta != null)
          DemoText(
            '${delta >= 0 ? "+" : ""}${delta.toStringAsFixed(2)} pp since ${previous!.stamp}',
            size: 19,
          ),
      ],
      if (history.isNotEmpty) ...[
        SizedBox(
          height: 92 * unitOf(context),
          child: CustomPaint(painter: GrowthPlot(List.of(history))),
        ),
        for (final sample in history.reversed.take(3))
          Row(
            children: [
              Container(width: 22, height: 16, color: sample.colour),
              DemoText(
                '   ${sample.stamp}   ${sample.cover.toStringAsFixed(2)}%',
                size: 19,
              ),
            ],
          ),
      ],
      DemoChoice<int>(
        keyPrefix: 'interval',
        values: const [0, 60, 1440],
        selected: minutes,
        label: (v) => v == 0
            ? 'Manual'
            : v == 60
            ? 'Hourly'
            : 'Daily',
        onSelected: (v) => setState(() => minutes = v),
      ),
      DemoButton(
        key: const ValueKey('mask'),
        label: 'Highlight leaves',
        height: 65,
        selected: mask,
        onPressed: () => setState(() => mask = !mask),
      ),
      DemoButton(
        key: const ValueKey('log'),
        label: 'Log now',
        height: 75,
        primary: true,
        onPressed: r == null ? null : () => store(r),
      ),
    ];
  }

  @override
  Future<void> selfTest(SelfTest t) async {
    final test = measure(
      Uint8List.fromList([20, 150, 30, 255, 90, 90, 90, 255]),
      DateTime.now(),
    );
    t.check(test.cover == 50 && test.green == 150, 'one leaf in two pixels');
    await t.tap('interval-0');
    await t.tap('mask');
    final n = history.length;
    await t.tap('log');
    await t.until(() => !busy, 'sample');
    final last = Reading.parse(file.readAsLinesSync().last);
    t.check(
      minutes == 0 &&
          mask &&
          history.length == (n + 1).clamp(0, 300) &&
          last?.csv == history.last.csv,
      'area and colour persisted',
    );
    await t.screenshot('growth');
  }
}

class Reading {
  Reading(this.time, this.cover, this.red, this.green, this.blue);
  final DateTime time;
  final double cover;
  final int red, green, blue;
  Color get colour => Color.fromARGB(255, red, green, blue);
  String get stamp =>
      time.toIso8601String().substring(5, 16).replaceFirst('T', ' ');
  String get csv => '${time.toIso8601String()},$cover,$red,$green,$blue';
  static Reading? parse(String line) {
    final f = line.split(',');
    if (f.length != 5) return null;
    try {
      final value = Reading(
        DateTime.parse(f[0]),
        double.parse(f[1]),
        int.parse(f[2]),
        int.parse(f[3]),
        int.parse(f[4]),
      );
      if (value.cover >= 0 && value.cover <= 100) return value;
    } on FormatException {
      return null;
    }
    return null;
  }
}

Reading measure(Uint8List rgba, DateTime time, {Uint8List? out}) {
  int n = 0, r = 0, g = 0, b = 0;
  for (int i = 0; i < rgba.length; i += 4) {
    final red = rgba[i], green = rgba[i + 1], blue = rgba[i + 2];
    final leaf =
        green > 40 &&
        green > blue + 20 &&
        green * 10 >= red * 9 &&
        green * 2 - red - blue > 28;
    if (leaf) {
      n++;
      r += red;
      g += green;
      b += blue;
    }
    if (out != null) {
      out[i] = leaf ? 20 : red ~/ 2;
      out[i + 1] = leaf ? 240 : green ~/ 2;
      out[i + 2] = leaf ? 125 : blue ~/ 2;
      out[i + 3] = 255;
    }
  }
  return Reading(
    time,
    400 * n / rgba.length,
    n == 0 ? 0 : r ~/ n,
    n == 0 ? 0 : g ~/ n,
    n == 0 ? 0 : b ~/ n,
  );
}

class GrowthPlot extends CustomPainter {
  GrowthPlot(this.history);
  final List<Reading> history;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..strokeWidth = 2
      ..color = DemoColors.good;
    final peak = history
        .map((r) => r.cover)
        .reduce((a, b) => a > b ? a : b)
        .clamp(1.0, 100.0);
    Offset? prev;
    for (final (i, sample) in history.indexed) {
      final x = i * size.width / (history.length - 1).clamp(1, 300);
      final point = Offset(x, (size.height - 15) * (1 - sample.cover / peak));
      if (prev != null) canvas.drawLine(prev, point, pen);
      canvas.drawCircle(point, 3, pen);
      final step = size.width / history.length;
      canvas.drawRect(
        Rect.fromLTWH(i * step, size.height - 10, step, 10),
        Paint()..color = sample.colour,
      );
      prev = point;
    }
  }

  @override
  bool shouldRepaint(GrowthPlot old) =>
      old.history.length != history.length || old.history.last != history.last;
}
