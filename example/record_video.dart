// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// Records a video with the H.264 hardware encoder.
//
//   dart run example/record_video.dart [video.mp4] [seconds]
//
// The extension selects the format: .mp4, or .h264 for a raw stream.

import 'package:dart_picam/dart_picam.dart';

Future<void> main(List<String> args) async {
  final path = args.isNotEmpty ? args[0] : 'video.mp4';
  final seconds = args.length > 1 ? int.parse(args[1]) : 5;

  final camera = PiCamera.open();
  try {
    if (!camera.info.hasH264Encoder) {
      print('No H.264 encoder: this Raspberry Pi has no hardware encoder, '
          'and libpicam.so was built without libopenh264-dev.');
      return;
    }
    print('recording $seconds s to $path ...');
    final stats = await camera.recordVideo(
      path,
      duration: Duration(seconds: seconds),
      size: Resolution.hd,
    );
    print(stats);
    print('${stats.fps.toStringAsFixed(1)} fps, '
        '${(stats.bytes * 8 / stats.duration.inMilliseconds).toStringAsFixed(0)} kbit/s');
  } finally {
    await camera.dispose();
  }
}
