// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';

import 'package:flutter_pi_weather_camera/weather.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'last-day history round trips and skips bad, stale and future readings',
    () {
      final dir = Directory.systemTemp.createTempSync('weather_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final log = File('${dir.path}/weather.csv');
      final now = DateTime.utc(2026, 12, 12);
      Reading point(int hours) =>
          Reading(now.add(Duration(hours: hours)), -2.5, 65.2, 1001);
      expect(recent(log, now), isEmpty);
      log.writeAsStringSync(
        [
          'broken',
          point(-25).csv,
          point(-24).csv,
          point(0).csv,
          Reading(now, 15, 35, 1210).csv,
          Reading(now, double.nan, 40, 980).csv,
          point(1).csv,
          'incomplete,0,',
        ].join('\n'),
      );
      expect(recent(log, now).map((r) => r.csv), [
        point(-24).csv,
        point(0).csv,
      ]);
    },
  );
}
