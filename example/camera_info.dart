// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// Lists the attached cameras with their sensor modes and controls.
//
//   dart run example/camera_info.dart

import 'package:dart_picam/dart_picam.dart';

void main() {
  print('libpicam ${Picam.libraryVersion} (${Picam.libraryPath})');
  print('libcamera ${Picam.libcameraVersion}');

  final cameras = Picam.cameras;
  if (cameras.isEmpty) {
    print('no camera found');
    return;
  }
  for (final camera in cameras) {
    print('');
    print('Camera ${camera.index}: ${camera.model}');
    print('  id             : ${camera.id}');
    print('  sensor size    : ${camera.pixelArraySize}');
    print('  location       : ${camera.location?.name ?? 'unknown'}');
    print('  rotation       : ${camera.rotation}°');
    print('  pipeline       : ${camera.pipelineHandler ?? 'unknown'}');
    print('  H.264 encoder  : ${camera.hasH264Encoder ? 'yes' : 'no'}');
    print('  autofocus      : ${camera.hasAutofocus ? 'yes' : 'no'}');
    print('  sensor modes   :');
    for (final mode in camera.modes ?? const <SensorMode>[]) {
      print('    $mode');
    }
    print('  controls       :');
    final names = camera.controls.keys.toList()..sort();
    for (final name in names) {
      print('    ${name.padRight(22)} ${camera.controls[name]}');
    }
  }
  Picam.reset();
}
