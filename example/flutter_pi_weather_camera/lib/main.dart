// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

import 'weather.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Weather camera', builder: WeatherCamera.new));
}

class WeatherCamera extends InspectionPage {
  const WeatherCamera(super.camera, {super.key});

  @override
  State<WeatherCamera> createState() => _WeatherCameraState();
}

class _WeatherCameraState extends InspectionState<WeatherCamera> {
  @override
  String get title => 'Weather camera';

  final bus = demoInt('I2C_BUS', 1, max: 255);
  final address = demoInt('BME680_ADDRESS', 0x76, max: 127);
  late final File logFile;
  final List<Reading> readings = [];
  Timer? timer;
  DateTime? lastRead;
  int interval = 0;
  DateTime? next;
  Reading? sample;
  File? saved;
  String? sensorError;

  @override
  String get hint =>
      sensorError ??
      'Orange shows temperature. Blue shows humidity. Each line uses its own range.';
  @override
  void initState() {
    super.initState();
    logFile = File(
      '${demoDirectory('weather_camera')}/${demoEnv("SELFTEST") == null ? "weather" : "test_weather"}.csv',
    );
    try {
      readings.addAll(recent(logFile, DateTime.now()));
    } catch (e) {
      message = '$e';
    }
    refresh();
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (busy) return;
      final due = next;
      final now = DateTime.now();
      if (due != null && !now.isBefore(due)) {
        next = now.add(Duration(minutes: interval));
        capture();
      } else if (lastRead == null ||
          now.difference(lastRead!) >= const Duration(minutes: 1)) {
        refresh();
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> refresh() => perform(measure);

  Future<void> measure() async {
    lastRead = DateTime.now();
    try {
      final reading = await readSensor(bus, address);
      sample = reading;
      sensorError = null;
      readings.removeWhere(
        (r) => reading.time.difference(r.time) > const Duration(days: 1),
      );
      readings.add(reading);
    } catch (e) {
      sample = null;
      sensorError =
          'Check BME680 on bus $bus at 0x${address.toRadixString(16)}';
      rethrow;
    }
    await logFile.parent.create(recursive: true);
    await logFile.writeAsString(
      '${sample!.csv}\n',
      mode: FileMode.append,
      flush: true,
    );
  }

  Future<void> capture() => perform(() async {
    await measure();
    if (!mounted) return;
    final jpeg = await widget.camera.capturePhoto(
      size: const Resolution(1280, 960),
    );
    final codec = await ui.instantiateImageCodec(
      jpeg,
      targetWidth: 1280,
      allowUpscaling: false,
    );
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawImage(image, Offset.zero, Paint());
        WeatherOverlay(
          readings,
        ).paint(canvas, Size(image.width.toDouble(), image.height.toDouble()));
        final scene = recorder.endRecording();
        try {
          final png = await scene.toImage(image.width, image.height);
          try {
            final data = await png.toByteData(format: ui.ImageByteFormat.png);
            saved = await saveImage(
              'weather_camera',
              'png',
              Uint8List.sublistView(data!),
            );
            message = 'Saved ${saved!.uri.pathSegments.last}';
          } finally {
            png.dispose();
          }
        } finally {
          scene.dispose();
        }
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  });

  @override
  CustomPainter? get markings =>
      sample == null ? null : WeatherOverlay(List.of(readings));
  @override
  List<Widget> controls() => [
    DemoText(
      'BME680   •   I²C $bus / 0x${address.toRadixString(16)}',
      color: sample == null ? DemoColors.dim : DemoColors.good,
    ),
    if (sample case final r?) ...[
      DemoText('${r.temp}    ${r.rh}', size: 30, bold: true),
      DemoText(r.air),
    ] else
      DemoText(sensorError ?? 'Reading sensor…'),
    DemoText(
      '${readings.length} samples in 24 h',
      size: 21,
      color: DemoColors.dim,
    ),
    DemoButton(
      key: const ValueKey('refresh'),
      label: 'Read sensor',
      height: 68,
      onPressed: refresh,
    ),
    const DemoText('Automatic photos', bold: true),
    DemoChoice<int>(
      keyPrefix: 'interval',
      values: const [0, 5, 15, 60],
      selected: interval,
      label: (v) => v == 0 ? 'Off' : '$v min',
      onSelected: (v) => setState(() {
        interval = v;
        next = v == 0 ? null : DateTime.now().add(Duration(minutes: v));
      }),
    ),
    DemoButton(
      key: const ValueKey('photo'),
      label: 'Weather photo',
      icon: Icons.camera_alt,
      primary: true,
      onPressed: capture,
    ),
  ];

  @override
  Future<void> selfTest(SelfTest t) async {
    await t.until(() => !busy, 'sensor ready');
    if (sample == null) throw StateError(message ?? 'No BME680');
    await t.tap('refresh');
    await t.until(() => !busy, 'second measurement');
    final r = sample!;
    t.check(
      r.valid && readings.length >= 2,
      'BME680 ${r.temp}, ${r.rh}, ${r.air}',
    );
    await t.tap('interval-5');
    t.check(next != null, 'automatic photos armed');
    next = DateTime.now();
    await t.until(() => saved != null && !busy, 'scheduled weather photo');
    t.check(next!.isAfter(DateTime.now()), 'next photo scheduled');
    await t.tap('interval-0');
    saved = null;
    await t.tap('photo');
    await t.until(() => !busy, 'weather photo');
    if (saved == null) throw StateError(message ?? 'No image');
    final png = ByteData.sublistView(await saved!.readAsBytes());
    t.check(
      png.getUint32(0) == 0x89504e47 &&
          recent(logFile, DateTime.now()).last.csv == sample!.csv,
      'photo ${png.getUint32(16)} × ${png.getUint32(20)} and sensor history',
    );
    await t.screenshot('weather');
  }
}

class WeatherOverlay extends CustomPainter {
  WeatherOverlay(this.samples);
  final List<Reading> samples;
  @override
  void paint(Canvas canvas, Size size) {
    if (samples.isEmpty) return;
    final r = samples.last;
    final u = size.width / 640;
    final box = Rect.fromLTWH(0, size.height - 112 * u, size.width, 112 * u);
    canvas.drawRect(box, Paint()..color = const Color(0xd9111721));
    void label(String text, double y, double font) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: Colors.white,
            fontSize: font * u,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(canvas, Offset(14 * u, box.top + y * u));
      painter.dispose();
    }

    label('${r.temp}    ${r.rh}    ${r.air}', 10, 20);
    label(r.stamp, 48, 18);
    label('BME680   •   last 24 h', 78, 16);
    final plot = Rect.fromLTWH(365 * u, box.top + 18 * u, 252 * u, 76 * u);
    canvas.drawRect(plot, Paint()..color = Colors.white10);
    void trace(double Function(Reading) value, Color color) {
      final low = samples.map(value).reduce(math.min);
      final high = samples.map(value).reduce(math.max);
      final span = math.max(1.0, high - low);
      final period = math.max(
        60000,
        r.time.difference(samples.first.time).inMilliseconds,
      );
      final paint = Paint()
        ..color = color
        ..strokeWidth = 2.5 * u;
      Offset? prev;
      for (final point in samples) {
        final x =
            plot.right -
            plot.width * r.time.difference(point.time).inMilliseconds / period;
        final y =
            plot.center.dy -
            plot.height * .85 * (value(point) - (low + high) / 2) / span;
        final p = Offset(x, y);
        if (prev != null) canvas.drawLine(prev, p, paint);
        prev = p;
      }
      canvas.drawCircle(prev!, 4 * u, paint);
    }

    trace((v) => v.temperature, DemoColors.accent2);
    trace((v) => v.humidity, Colors.lightBlueAccent);
  }

  @override
  bool shouldRepaint(WeatherOverlay old) => old.samples.last != samples.last;
}
