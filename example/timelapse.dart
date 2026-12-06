// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// Takes a numbered sequence of photos.
//
//   dart run example/timelapse.dart [count] [interval seconds]

import 'package:dart_picam/dart_picam.dart';

Future<void> main(List<String> args) async {
  final count = args.isNotEmpty ? int.parse(args[0]) : 5;
  final seconds = args.length > 1 ? int.parse(args[1]) : 2;

  final camera = PiCamera.open();
  try {
    final files = await camera.captureSequence(
      'timelapse.jpg',
      count: count,
      interval: Duration(seconds: seconds),
      size: Resolution.fullHd,
    );
    files.forEach(print);
  } finally {
    await camera.dispose();
  }
}
