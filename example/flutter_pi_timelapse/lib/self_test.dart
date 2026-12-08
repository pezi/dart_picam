// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';
import 'dart:math' as math;

import 'package:picam_demo_kit/picam_demo_kit.dart';

import 'main.dart';

/// Records a short time-lapse with touch events, checks the photos, their
/// timing and the film, then a second one that is ended early.
///
/// Start with `PICAM_DEMO_FRAMES=6` for a short first film.
Future<void> runSelfTest(SelfTest test, TimelapsePageState page) async {
  String film(String path) {
    final h = readAviHeader(path);
    return '${h.frames} frames, ${h.fps} fps, ${h.width}x${h.height}, '
        '${fileSize(File(path).lengthSync())}';
  }

  test.log('camera ${page.widget.camera.info.model}, photos ${page.photoSize}');
  await test.until(() => page.picture.total > 0, 'the first picture');
  await test.pause(2500);
  test.check(
    page.picture.shownFps.value > 10,
    'live picture at ${page.picture.shownFps.value.toStringAsFixed(1)} fps',
  );

  // 1. a film of a few photos, one per second
  final count = page.counts.first;
  await test.tap('interval-1');
  await test.tap('frames-$count');
  await test.tap('fps-12');
  test.check(
    page.interval == 1 && page.count == count && page.fps == 12,
    'chosen: a photo every second, $count photos, 12 fps',
  );
  await test.screenshot('setup');
  await test.tap('start');
  test.check(page.stage == Stage.running, 'tap on Start begins the recording');
  await test.until(() => page.frames.length >= 3, 'three photos');
  await test.screenshot('running');
  await test.until(
    () => page.stage == Stage.done,
    'the film',
    seconds: count * 3 + 30,
  );
  final frames = List.of(page.frames);
  test.check(
    frames.length == count && frames.every((f) => File(f).existsSync()),
    '$count photos saved, the first is ${test.imageSize(frames.first)}, '
    '${fileSize(File(frames.first).lengthSync())}',
  );
  // the time between two photos should be the interval
  var worst = 0;
  for (var i = 1; i < page.shotMillis.length; i++) {
    worst = math.max(
      worst,
      (page.shotMillis[i] - page.shotMillis[i - 1] - 1000).abs(),
    );
  }
  test.check(
    worst < 300,
    'photos ${page.shotMillis.join(', ')} ms after the start: at most '
    '$worst ms off the interval; the camera needed '
    '${page.captureMillis.join(', ')} ms each',
  );
  final path = page.filmPath!;
  var header = readAviHeader(path);
  test.check(
    header.frames == count &&
        header.fps == 12 &&
        header.width == page.photoSize.width &&
        header.height == page.photoSize.height,
    'film $path: ${film(path)}',
  );
  await test.pause(3000);
  final player = page.playerKey.currentState!;
  test.check(
    player.shown > 5,
    'the film plays on the screen: ${player.shown} frames shown, '
    '${player.skipped} left out in 3 s at 12 fps',
  );
  await test.screenshot('done');

  // 2. another speed for the same film
  await test.tap('fps-24');
  await test.until(() => !page.exporting, 'the film at the new speed');
  header = readAviHeader(path);
  test.check(
    header.fps == 24 && header.frames == count,
    'tap on 24 fps writes the film again: ${film(path)}',
  );

  // 3. a longer film, ended early
  await test.tap('new');
  test.check(page.stage == Stage.setup, 'tap on New film returns to the setup');
  await test.pause(1500);
  await test.tap('frames-30');
  await test.tap('start');
  await test.until(() => page.frames.length >= 2, 'two photos');
  await test.tap('stop');
  await test.until(() => page.stage == Stage.done, 'the short film');
  final short = page.filmPath!;
  test.check(
    page.frames.length < 30 &&
        readAviHeader(short).frames == page.frames.length &&
        short != path,
    'Finish now after ${page.frames.length} of 30 photos: ${film(short)}',
  );
}
