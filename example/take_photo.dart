// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// Takes a photo at full resolution and a smaller, black and white one.
//
//   dart run example/take_photo.dart [photo.jpg]

import 'dart:io';

import 'package:dart_picam/dart_picam.dart';

Future<void> main(List<String> args) async {
  final path = args.isNotEmpty ? args.first : 'photo.jpg';
  final camera = PiCamera.open();
  try {
    final watch = Stopwatch()..start();
    await camera.takePhoto(path);
    print(
        '$path: ${File(path).lengthSync()} bytes in ${watch.elapsedMilliseconds} ms');
    print(camera.metadata);

    camera.greyscale = true;
    final small = PiCamera.numberedPath(path, 2);
    await camera.takePhoto(small,
        size: const Resolution(1296, 972), quality: 85);
    print('$small: ${File(small).lengthSync()} bytes');
  } finally {
    await camera.dispose();
  }
}
