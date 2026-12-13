// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';
import 'dart:isolate';

import 'package:dart_periphery/dart_periphery.dart';

/// The sensor's forced conversion and I²C operations block the calling thread.
/// Keep the entire bus lifetime in the worker.
Future<Reading> readSensor(int bus, int address) => Isolate.run(() {
  final i2c = I2C(bus);
  try {
    final sensor = BME680(i2c, address);
    final result = sensor.getValues();
    final sample = Reading(
      DateTime.now(),
      result.temperature,
      result.humidity,
      result.pressure,
    );
    if (!sample.valid) {
      throw StateError('BME680 returned invalid data: ${sample.csv}');
    }
    return sample;
  } finally {
    i2c.dispose();
  }
});

class Reading {
  const Reading(this.time, this.temperature, this.humidity, this.pressure);
  final DateTime time;
  final double temperature, humidity, pressure;
  bool get valid =>
      temperature >= -40 &&
      temperature <= 85 &&
      humidity >= 0 &&
      humidity <= 100 &&
      pressure >= 300 &&
      pressure <= 1100;
  String get csv =>
      '${time.toUtc().toIso8601String()},$temperature,$humidity,$pressure';
  String get stamp =>
      time.toLocal().toIso8601String().substring(0, 19).replaceFirst('T', ' ');
  String get temp => '${temperature.toStringAsFixed(1)} °C';
  String get rh => '${humidity.toStringAsFixed(1)}% RH';
  String get air => '${pressure.toStringAsFixed(1)} hPa';
  static Reading? parse(String line) {
    final f = line.split(',');
    if (f.length != 4) return null;
    try {
      final r = Reading(
        DateTime.parse(f.first),
        double.parse(f[1]),
        double.parse(f[2]),
        double.parse(f[3]),
      );
      return r.valid ? r : null;
    } on FormatException {
      return null;
    }
  }
}

/// Only the last day is plotted. The CSV keeps older samples.
List<Reading> recent(File file, DateTime now) {
  if (!file.existsSync()) return [];
  final input = file.openSync();
  try {
    final length = input.lengthSync();
    const limit = 256 * 1024;
    if (length > limit) input.setPositionSync(length - limit);
    final lines = String.fromCharCodes(input.readSync(limit)).split('\n');
    return [
      for (final line in lines.skip(length > limit ? 1 : 0))
        if (Reading.parse(line) case final r?)
          if (!r.time.isAfter(now) &&
              now.difference(r.time) <= const Duration(days: 1))
            r,
    ];
  } finally {
    input.closeSync();
  }
}
