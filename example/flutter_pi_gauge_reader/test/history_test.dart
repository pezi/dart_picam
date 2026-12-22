// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';

import 'package:flutter_pi_gauge_reader/dial.dart';
import 'package:flutter_pi_gauge_reader/history.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory folder;
  late GaugeLog log;
  final dial = Dial(
    const Offset(320, 240),
    const Offset(170, 240),
    null,
    false,
    Needle.red,
    0,
    10,
    'kWh',
  );
  final time = DateTime.utc(2026, 1, 1, 16, 5, 1);
  setUp(() {
    folder = Directory.systemTemp.createTempSync('gauge_test');
    log = GaugeLog(folder, dial, 1, 60);
  });
  tearDown(() => folder.deleteSync(recursive: true));

  test('interval, dial and latest timestamp survive restart', () async {
    expect(GaugeLog.load(folder), isNull);
    await log.save(10);
    expect(log.due(time), isTrue);
    await log.append(Reading(time, 4.2));
    final saved = GaugeLog.load(folder)!;
    expect(saved.dial.toJson(), dial.toJson());
    expect(saved.readings.single.value, 4.2);
    expect(saved.due(time.add(const Duration(seconds: 9))), isFalse);
    expect(saved.due(time.add(const Duration(seconds: 10))), isTrue);
    await saved.save(0);
    expect(
      GaugeLog.load(folder)!.due(time.add(const Duration(days: 1))),
      isFalse,
    );
  });

  test('bounded history skips corrupt records and preserves previous files', () async {
    await log.save(60);
    final rows = List.generate(
      2000,
      (i) =>
          '${time.add(Duration(seconds: i)).toIso8601String()},${i % 10},kWh\n',
    ).join();
    await log.csv.writeAsString(
      '${rows}bad\n2026-01-02,5,bar\n2026-01-03,NaN,kWh\n2026-01-03,32,kWh\n',
    );
    final saved = GaugeLog.load(folder)!;
    expect(saved.readings.length, GaugeLog.limit);
    expect(saved.readings.last.value, 9);
    expect(saved.readings.first.time, time.add(const Duration(seconds: 1700)));
    final next = GaugeLog(folder, dial, 2, 60);
    await next.save(60);
    expect(GaugeLog.load(folder)!.readings, isEmpty);
    expect(log.csv.existsSync(), isTrue);
  });

  test('a clock behind the last reading does not stop the log', () async {
    await log.append(Reading(time, 4.2));
    expect(log.due(time.add(const Duration(seconds: 59))), isFalse);
    expect(log.due(time.subtract(const Duration(days: 3))), isTrue);
  });
}
