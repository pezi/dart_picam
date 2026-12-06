// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// Receives the live stream as RGBA frames and measures the frame rate. The
// same stream feeds the preview of the flutter-pi example.
//
//   dart run example/frame_stream.dart [frames] [width] [height]

import 'dart:async';

import 'package:dart_picam/dart_picam.dart';

Future<void> main(List<String> args) async {
  final count = args.isNotEmpty ? int.parse(args[0]) : 100;
  final size = args.length > 2
      ? Resolution(int.parse(args[1]), int.parse(args[2]))
      : Resolution.vga;

  final camera = PiCamera.open();
  final watch = Stopwatch();
  var received = 0;
  var dropped = 0;
  final done = Completer<void>();

  final subscription = camera.frames(size: size).listen((frame) {
    if (received == 0) {
      watch.start();
      print(
          'first frame: ${frame.width}x${frame.height}, ${frame.pixels.length} bytes');
    }
    received++;
    dropped += frame.dropped;
    if (received == count && !done.isCompleted) {
      // RGBA of the pixel in the centre
      final offset =
          (frame.height ~/ 2) * frame.stride + (frame.width ~/ 2) * 4;
      print('centre pixel: ${frame.pixels.sublist(offset, offset + 4)}');
      done.complete();
    }
    frame.release();
  }, onError: (Object error) {
    print(error);
    if (!done.isCompleted) {
      done.complete();
    }
  });

  await done.future;
  watch.stop();
  await subscription.cancel();
  if (received > 1) {
    final fps = (received - 1) * 1000 / watch.elapsedMilliseconds;
    print('$received frames, ${fps.toStringAsFixed(1)} fps, $dropped dropped');
  }
  print(camera.metadata);
  await camera.dispose();
}
