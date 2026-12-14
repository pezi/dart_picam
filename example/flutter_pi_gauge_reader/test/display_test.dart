// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';

import 'package:flutter_pi_gauge_reader/dial.dart';
import 'package:flutter_pi_gauge_reader/display.dart';
import 'package:flutter_pi_gauge_reader/history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget page(Widget child) => MaterialApp(
    home: Scaffold(body: SizedBox(width: 250, child: child)),
  );
  testWidgets('a chart tap uses elapsed time and reports the nearest sample', (
    tester,
  ) async {
    final log = GaugeLog(
      Directory('.'),
      Dial(
        const Offset(320, 240),
        const Offset(480, 240),
        null,
        true,
        Needle.dark,
        0,
        100,
        '°C',
      ),
      1,
      10,
    );
    final start = DateTime(2026, 1, 1, 10);
    for (final i in [0, 5, 100]) {
      log.readings.add(Reading(start.add(Duration(seconds: i)), i.toDouble()));
    }
    await tester.pumpWidget(page(Trend(log)));
    final chart = tester.getRect(find.byKey(const ValueKey('chart')));
    await tester.tapAt(
      chart.topLeft + Offset(chart.width * .1, chart.height / 2),
    );
    await tester.pump();
    expect(find.text('10:00:05'), findsOneWidget);
    expect(find.text('5 °C'), findsOneWidget);
    await tester.tapAt(
      chart.topLeft + Offset(chart.width * .1, chart.height / 2),
    );
    await tester.pump();
    expect(find.text('Tap to inspect'), findsOneWidget);
  });
  testWidgets('touch keypad accepts signed fractional limits', (tester) async {
    double? result;
    await tester.pumpWidget(
      page(NumberPad('Minimum', 0, (value) => result = value)),
    );
    for (final key in [
      'digit-±',
      'digit-2',
      'digit-.',
      'digit-.',
      'digit-5',
      'done',
    ]) {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }
    expect(result, -2.5);
  });
}
