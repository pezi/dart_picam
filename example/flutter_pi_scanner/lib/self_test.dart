// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';
import 'dart:math' as math;

import 'package:picam_demo_kit/picam_demo_kit.dart';

import 'document_finder.dart';
import 'main.dart';

/// There is no page under the camera during a self test. The page finder
/// is therefore checked with a drawn photo of a page seen at an angle,
/// which goes the way of a real photo; then the camera scans whatever it
/// sees.
Future<void> runSelfTest(SelfTest test, ScannerPageState page) async {
  test.log('camera ${page.widget.camera.info.model}, OpenCV $openCvVersion');
  await test.until(() => page.picture.total > 0, 'the first picture');
  await test.pause(3000);
  test.check(
    page.picture.shownFps.value > 10,
    'live picture at ${page.picture.shownFps.value.toStringAsFixed(1)} fps, '
    'looking for a page takes '
    '${(page.lookMicros / page.looked / 1000).toStringAsFixed(1)} ms '
    '(every third frame)',
  );
  // for information: what is right depends on what lies under the camera
  test.log(
    'the camera sees ${page.liveQuad.value == null ? 'no page' : 'a page'} '
    'in the live picture',
  );
  await test.screenshot('live');

  // 1. a drawn photo: a white page at an angle on a dark table
  final (drawn, corners) = drawnPhoto();
  await page.scanBytes(drawn);
  final scan = page.scan!;
  var worst = 0.0;
  if (scan.quad != null) {
    for (var i = 0; i < 4; i++) {
      worst = math.max(
        worst,
        math.max(
          (scan.quad![i].x - corners[i].x).abs(),
          (scan.quad![i].y - corners[i].y).abs(),
        ),
      );
    }
  }
  test.check(
    scan.quad != null && worst < 0.01,
    'drawn photo of 1600x1200: page found, corners at most '
    '${(worst * 100).toStringAsFixed(2)} % of the picture off, in '
    '${page.scanMillis} ms',
  );
  // the page is 0.59 x 0.61 of the photo at its longest edges
  test.check(
    (scan.width - 940).abs() < 20 && (scan.height - 728).abs() < 20,
    'straightened to ${scan.width}x${scan.height} (expected about 940x728)',
  );
  final colour = meanBrightness(scan.jpeg);
  test.check(
    colour > 200,
    'the dark table is gone: mean brightness ${colour.toStringAsFixed(0)} '
    'of 255 (the photo had ${meanBrightness(drawn).toStringAsFixed(0)})',
  );
  await test.pause(600);
  await test.screenshot('drawn');
  await test.tap('mode-blackWhite');
  await test.until(() => !page.busy, 'black and white');
  final bw = page.scan!;
  test.check(
    page.mode == ScanMode.blackWhite &&
        bw.width == scan.width &&
        bw.path == scan.path &&
        meanBrightness(bw.jpeg) > 220,
    'tap on Black & white scans the same photo again: mean brightness '
    '${meanBrightness(bw.jpeg).toStringAsFixed(0)}, '
    '${fileSize(bw.jpeg.length)} instead of ${fileSize(scan.jpeg.length)}',
  );
  await test.pause(600);
  await test.screenshot('drawn_bw');
  await test.tap('discard');
  test.check(
    page.scan == null && !File(scan.path).existsSync(),
    'Discard deletes the file and returns to the live picture',
  );

  // 2. the camera
  await test.tap('mode-colour');
  await test.pause(1500);
  await test.tap('scan');
  await test.until(() => page.scan != null && !page.busy, 'the scan');
  final real = page.scan!;
  test.check(
    File(real.path).existsSync(),
    'photo in ${page.captureMillis} ms, scan in ${page.scanMillis} ms: '
    '${real.quad == null ? 'no page, the whole photo' : 'a page'}, '
    '${test.imageSize(real.path)}, ${fileSize(real.jpeg.length)}',
  );
  await test.pause(600);
  await test.screenshot('scan');
  await test.tap('save');
  test.check(
    page.scan == null && page.saved == 1 && File(real.path).existsSync(),
    'Save keeps ${real.path}',
  );
  await test.pause(2000);
  test.check(page.picture.shownFps.value > 10, 'the live picture runs again');
}
