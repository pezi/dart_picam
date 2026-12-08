// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';

/// The setting `PICAM_DEMO_<name>` from the environment, `null` when it is
/// not set or empty.
String? demoEnv(String name) {
  final value = Platform.environment['PICAM_DEMO_$name'];
  return value == null || value.isEmpty ? null : value;
}

/// [demoEnv] as a whole number within [min] and [max].
int demoInt(String name, int fallback, {int min = 0, int max = 1 << 31}) =>
    (int.tryParse(demoEnv(name) ?? '') ?? fallback).clamp(min, max);

/// [demoEnv] as a number.
double demoDouble(String name, double fallback) =>
    double.tryParse(demoEnv(name) ?? '') ?? fallback;

/// The directory `PICAM_DEMO_DIR`, or [name] in the home directory.
String demoDirectory(String name) =>
    demoEnv('DIR') ?? '${Platform.environment['HOME'] ?? '.'}/$name';

/// `20261208_142752` for [time].
String timeStamp([DateTime? time]) {
  final t = time ?? DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}${two(t.month)}${two(t.day)}_'
      '${two(t.hour)}${two(t.minute)}${two(t.second)}';
}

/// `1:05` or `2:03:04` for [d].
String clock(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  final s = d.inSeconds;
  return s >= 3600
      ? '${s ~/ 3600}:${two(s % 3600 ~/ 60)}:${two(s % 60)}'
      : '${s ~/ 60}:${two(s % 60)}';
}

/// `412 KB` or `3.2 MB` for [bytes].
String fileSize(int bytes) => bytes < 1000000
    ? '${(bytes / 1000).round()} KB'
    : '${(bytes / 1000000).toStringAsFixed(1)} MB';
