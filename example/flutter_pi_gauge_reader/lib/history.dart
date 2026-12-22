// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'dial.dart';

const intervals = {0: 'Manual', 10: '10 s', 60: '1 min', 3600: '1 h'};

class Reading {
  Reading(this.time, this.value);
  final DateTime time;
  final double value;
  String get clock => time.toLocal().toIso8601String().substring(11, 19);
}

/// One CSV per calibration. Previous files remain available for export.
class GaugeLog {
  GaugeLog(this.directory, this.dial, this.id, this.seconds);
  final Directory directory;
  final Dial dial;
  final int id;
  int seconds;
  final readings = <Reading>[];
  static const limit = 300;
  File get csv => File('${directory.path}/readings_$id.csv');

  static GaugeLog? load(Directory directory) {
    final config = File('${directory.path}/dial.json');
    if (!config.existsSync()) return null;
    final map = jsonDecode(config.readAsStringSync()) as Map<String, dynamic>;
    final log = GaugeLog(
      directory,
      Dial.fromJson(map),
      map['id'] as int,
      map['seconds'] as int,
    );
    if (!intervals.containsKey(log.seconds)) {
      throw const FormatException('Unknown interval');
    }
    if (!log.csv.existsSync()) return log;
    // Read only a bounded tail, even after months of automatic logging.
    final handle = log.csv.openSync();
    try {
      final start = max(0, handle.lengthSync() - 128 * (limit + 1));
      handle.setPositionSync(start);
      final lines = utf8
          .decode(handle.readSync(128 * (limit + 1)), allowMalformed: true)
          .split('\n');
      for (final line in lines.skip(start == 0 ? 0 : 1)) {
        final data = line.split(',');
        if (data.length != 3 || data[2] != log.dial.unit) continue;
        final time = DateTime.tryParse(data[0]);
        final value = double.tryParse(data[1]);
        if (time == null ||
            value == null ||
            !value.isFinite ||
            value < log.dial.minimum ||
            value > log.dial.maximum) {
          continue;
        }
        log._remember(Reading(time, value));
      }
    } finally {
      handle.closeSync();
    }
    return log;
  }

  Future<void> save(int interval) async {
    await directory.create(recursive: true);
    final config = File('${directory.path}/dial.json');
    final temp = File('${config.path}.tmp');
    await temp.writeAsString(
      jsonEncode({...dial.toJson(), 'id': id, 'seconds': interval}),
      flush: true,
    );
    await temp.rename(config.path);
    seconds = interval;
  }

  /// Also when the last reading lies in the future: without a clock of its
  /// own, a Pi can start with an older time after a power cut.
  bool due(DateTime now) {
    if (seconds <= 0) return false;
    if (readings.isEmpty) return true;
    final elapsed = now.difference(readings.last.time);
    return elapsed.isNegative || elapsed.inSeconds >= seconds;
  }

  void _remember(Reading reading) {
    readings.add(reading);
    if (readings.length > limit) readings.removeAt(0);
  }

  Future<void> append(Reading reading) async {
    final header = !await csv.exists() || await csv.length() == 0
        ? 'time_utc,value,unit\n'
        : '';
    await csv.writeAsString(
      '$header${reading.time.toUtc().toIso8601String()},${reading.value},${dial.unit}\n',
      mode: FileMode.append,
      flush: true,
    );
    _remember(reading);
  }
}
