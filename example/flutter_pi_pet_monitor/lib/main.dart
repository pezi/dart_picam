// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Pet monitor', builder: PetMonitor.new));
}

class PetMonitor extends InspectionPage {
  const PetMonitor(super.camera, {super.key});

  @override
  State<PetMonitor> createState() => _PetMonitorState();
}

class _PetMonitorState extends VisionState<PetMonitor> {
  @override
  String get title => 'Pet monitor';

  List<Detection> pets = [];
  final history = <String>[];
  final last = <String, ({DateTime time, Offset centre})>{};
  final logged = <String, DateTime>{};
  int threshold = 40;
  late final File logFile;
  @override
  void initState() {
    super.initState();
    final dir = demoDirectory('pet_activity');
    logFile = File(
      '$dir/${demoEnv('SELFTEST') == null ? 'activity' : 'test_activity'}.log',
    );
    try {
      if (logFile.existsSync()) {
        final file = logFile.openSync();
        try {
          final size = file.lengthSync();
          if (size > 2048) file.setPositionSync(size - 2048);
          final lines = String.fromCharCodes(file.readSync(2048))
              .split('\n')
              .skip(size > 2048 ? 1 : 0);
          history.addAll(
            lines.where((s) => s.isNotEmpty).toList().reversed.take(8),
          );
        } finally {
          file.closeSync();
        }
      }
    } catch (e) {
      message = '$e';
    }
  }

  @override
  String get hint =>
      'A fixed view works best. Visits and movement are logged locally.';
  @override
  CustomPainter get markings => Boxes(pets);
  @override
  void analyse(ModelInput input, List<Float32List> tensors) {
    pets = detections(
      input,
      tensors,
      threshold / 100,
    ).where((p) => p.label == 'cat' || p.label == 'dog').toList();
    update(pets, DateTime.now());
  }

  void update(List<Detection> seen, DateTime now) {
    final handled = <String>{};
    for (final p in seen) {
      final kind = p.label;
      if (!handled.add(kind)) continue;
      final previous = last[kind];
      final away =
          previous == null || now.difference(previous.time).inSeconds >= 10;
      final moved = !away && (previous.centre - p.rect.center).distance > .08;
      final gap = now.difference(logged[kind] ?? DateTime(1970)).inSeconds;
      if (away || (moved && gap >= 3) || gap >= 60) {
        record(
          now,
          kind,
          away
              ? 'arrived'
              : moved
              ? 'moved'
              : 'present',
        );
        last[kind] = (time: now, centre: p.rect.center);
      } else {
        last[kind] = (time: now, centre: previous.centre);
      }
    }
    for (final kind in last.keys.toList()) {
      if (now.difference(last[kind]!.time).inSeconds >= 10) {
        record(now, kind, 'out of view');
        last.remove(kind);
      }
    }
  }

  void record(DateTime now, String kind, String action) {
    final line =
        '${now.toIso8601String().substring(0, 19).replaceFirst("T", " ")} $kind $action';
    logged[kind] = now;
    history.insert(0, line);
    if (history.length > 8) history.removeLast();
    try {
      logFile.parent.createSync(recursive: true);
      logFile.writeAsStringSync('$line\n', mode: FileMode.append);
    } catch (e) {
      message = 'Log unavailable • $e';
    }
  }

  @override
  List<Widget> controls() => [
    speed,
    DemoText(
      pets.isEmpty ? 'Watching' : pets.map((p) => p.label).join(' • '),
      size: 30,
      bold: true,
      color: DemoColors.good,
    ),
    DemoChoice<int>(
      keyPrefix: 'score',
      values: const [30, 40, 60],
      selected: threshold,
      label: (v) => '$v%',
      onSelected: (v) => setState(() => threshold = v),
    ),
    const DemoText('Activity timeline', bold: true),
    if (history.isEmpty)
      const DemoText('Waiting for a cat or dog.', color: DemoColors.dim),
    for (final event in history) DemoText(event, size: 19),
  ];
  @override
  Future<void> selfTest(SelfTest t) async {
    await t.tap('score-30');
    await checkInference(t);
    if (testing) t.check(pets.any((p) => p.label == 'dog'), 'dog recognized');
    final now = DateTime.now();
    last.clear();
    const dog = (label: 'dog', score: .95, rect: Rect.fromLTWH(.2, .2, .3, .3));
    update([dog], now);
    update([
      (label: 'dog', score: .95, rect: dog.rect.shift(const Offset(.3, 0))),
    ], now.add(const Duration(seconds: 5)));
    update([], now.add(const Duration(seconds: 16)));
    t.check(
      history[0].endsWith('out of view') &&
          history[1].endsWith('moved') &&
          history[2].endsWith('arrived') &&
          logFile.existsSync(),
      'persisted activity timeline',
    );
  }
}
