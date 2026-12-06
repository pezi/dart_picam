// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// Builds the native library libpicam.so on the Raspberry Pi.
//
//   dart run dart_picam:build_native [--output <directory>]
//
// The library ends up in <package>/native/build, where dart_picam finds it,
// and is copied to the --output directory if one is given (for example the
// asset bundle of a flutter-pi app).

import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

Future<void> main(List<String> args) async {
  String? output;
  for (var i = 0; i < args.length; i++) {
    if ((args[i] == '--output' || args[i] == '-o') && i + 1 < args.length) {
      output = args[++i];
    } else {
      stderr.writeln(
          'usage: dart run dart_picam:build_native [--output <directory>]');
      exit(2);
    }
  }
  if (!Platform.isLinux) {
    stderr.writeln(
        'libpicam.so has to be built on the Raspberry Pi (Linux with libcamera), '
        'not on ${Platform.operatingSystem}.');
    exit(1);
  }

  final lib = await Isolate.resolvePackageUri(
      Uri.parse('package:dart_picam/dart_picam.dart'));
  if (lib == null) {
    stderr.writeln('cannot locate the dart_picam package');
    exit(1);
  }
  final native =
      p.normalize(p.join(p.dirname(lib.toFilePath()), '..', 'native'));

  final process = await Process.start('sh', [p.join(native, 'build.sh')],
      mode: ProcessStartMode.inheritStdio);
  final code = await process.exitCode;
  if (code != 0) {
    exit(code);
  }

  final built = p.join(native, 'build', 'libpicam.so');
  if (output != null) {
    final target = p.join(output, 'libpicam.so');
    File(built).copySync(target);
    stdout.writeln('copied to $target');
  }
}
