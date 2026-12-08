// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';

import 'package:picam_demo_kit/picam_demo_kit.dart';

import 'main.dart';

/// Makes a film of a few photos with touch events: the previous photo
/// over the live picture, Undo, playing, saving, a new film.
Future<void> runSelfTest(SelfTest test, StopMotionPageState page) async {
  Future<void> capture() async {
    final before = page.frames.length;
    await test.tap('capture');
    await test.until(
      () => page.frames.length == before + 1 && !page.busy,
      'photo ${before + 1}',
    );
    await test.pause(400);
  }

  test.log('camera ${page.widget.camera.info.model}, photos ${page.photoSize}');
  await test.until(() => page.picture.total > 0, 'the first picture');
  await test.pause(2500);
  test.check(
    page.picture.shownFps.value > 10 && test.find('onion-image') == null,
    'live picture at ${page.picture.shownFps.value.toStringAsFixed(1)} fps, '
    'nothing over it yet',
  );
  await test.screenshot('empty');

  // 1. photos
  final times = <int>[];
  for (var i = 0; i < 5; i++) {
    await capture();
    times.add(page.captureMillis);
  }
  final first = page.frames.first;
  test.check(
    page.frames.length == 5 && page.frames.every((f) => File(f).existsSync()),
    '5 photos of ${test.imageSize(first)}, the camera needed '
    '${times.join(', ')} ms',
  );
  test.check(
    test.find('onion-image') != null,
    'the last photo lies over the live picture',
  );
  await test.pause(2500);
  test.check(
    page.picture.shownFps.value > 10,
    'live picture with the photo over it at '
    '${page.picture.shownFps.value.toStringAsFixed(1)} fps',
  );
  await test.screenshot('onion');
  await test.tap('onion');
  test.check(
    !page.onion && test.find('onion-image') == null,
    'tap on the layers button takes it away',
  );
  await test.tap('onion');

  // 2. undo
  final last = page.frames.last;
  await test.tap('undo');
  test.check(
    page.frames.length == 4 && !File(last).existsSync(),
    'Undo removes photo 5 and deletes its file',
  );
  await capture();
  test.check(
    page.frames.length == 5 && page.frames.last != last,
    'the next photo gets a new file name',
  );

  // 3. play
  await test.tap('fps-6');
  await test.tap('play');
  test.check(page.playing, 'tap on Play starts the film');
  final player = page.playerKey.currentState!;
  await test.until(() => !page.playing, 'the end of the film', seconds: 10);
  test.check(
    player.shown + player.skipped == 5,
    'the film of 5 photos at 6 fps played: ${player.shown} shown, '
    '${player.skipped} left out; the live picture is back',
  );

  // 4. save
  await test.tap('export');
  await test.until(() => page.filmPath != null && !page.busy, 'the film');
  final header = readAviHeader(page.filmPath!);
  test.check(
    header.frames == 5 &&
        header.fps == 6 &&
        header.width == page.photoSize.width &&
        header.height == page.photoSize.height,
    'film ${page.filmPath}: ${header.frames} frames, ${header.fps} fps, '
    '${header.width}x${header.height}, '
    '${fileSize(File(page.filmPath!).lengthSync())}',
  );
  await test.screenshot('saved');

  // 5. a new film needs two taps
  await test.tap('new');
  test.check(page.frames.length == 5, 'one tap on New only asks');
  await test.tap('new');
  test.check(
    page.frames.isEmpty && File(first).existsSync(),
    'the second tap starts a new film; the old photos stay on the disk',
  );
}
