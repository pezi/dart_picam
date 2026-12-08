// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';

import 'package:dartcv4/dartcv.dart' as cv;
import 'package:picam_demo_kit/picam_demo_kit.dart';

import 'main.dart';
import 'motion_detector.dart';

/// Nobody moves in front of the camera on command, so the self test tells
/// the app that something moves ([MotionCameraPageState.testMotion]) and
/// checks what follows: recording, clip, list, deleting, standby. The
/// detector itself is checked with drawn pictures.
///
/// Start with `PICAM_DEMO_QUIET=2` for short clips.
Future<void> runSelfTest(SelfTest test, MotionCameraPageState page) async {
  String clipText(int i) {
    final c = page.clips[i];
    return '${c.seconds.toStringAsFixed(1)} s, ${c.frames} frames, '
        '${fileSize(c.bytes)}';
  }

  /// "Motion" until a recording runs for [millis], then quiet until it
  /// has ended.
  Future<void> record(int millis) async {
    page.testMotion = 0.2;
    await test.until(() => page.recording, 'the recording');
    await test.pause(millis);
    page.testMotion = 0;
    await test.until(() => page.current == null, 'the end of the recording');
  }

  test.log(
    'camera ${page.widget.camera.info.model}, OpenCV '
    '${MotionDetector.openCvVersion}, a clip ends after '
    '${page.trigger.quiet.inSeconds} s without motion',
  );
  final before = page.clips.length;
  // no recordings from the room while the app is tested
  page.testMotion = 0;
  await test.until(() => page.picture.total > 0, 'the first picture');
  await test.pause(3000);
  test.check(
    page.picture.shownFps.value > 10,
    'live picture at ${page.picture.shownFps.value.toStringAsFixed(1)} fps, '
    'motion detection ${(page.detectMicros / page.frames / 1000).toStringAsFixed(2)} '
    'ms per frame',
  );

  // 1. the detector, with a bright disc on a dark picture
  final detector = MotionDetector();
  cv.Mat disc(double x) {
    final image = cv.Mat.zeros(120, 160, cv.MatType.CV_8UC1);
    cv.circle(
      image,
      cv.Point((x * 160).round(), 60),
      20,
      cv.Scalar.all(255),
      thickness: -1,
    );
    return image;
  }

  detector.addGrey(disc(0.3));
  final still = detector.addGrey(disc(0.3));
  final moved = detector.addGrey(disc(0.6));
  detector.dispose();
  test.check(
    still.area == 0 && moved.area > 0.08 && (moved.x - 0.45).abs() < 0.05,
    'OpenCV: a disc that stays gives ${still.area}, one that moves '
    '${(moved.area * 100).toStringAsFixed(1)} % of the picture around '
    'x ${moved.x.toStringAsFixed(2)}',
  );

  // 2. motion starts a recording, quiet ends it
  page.testMotion = 0.2;
  await test.until(() => page.current != null, 'the start');
  final picture = page.current!.picture;
  await test.until(() => page.recording, 'the recording');
  test.check(
    File(picture).existsSync(),
    'motion starts a recording after ${page.startMillis} ms; still picture '
    '${test.imageSize(picture)}',
  );
  await test.pause(1500);
  await test.screenshot('recording');
  await test.pause(1500);
  page.testMotion = 0;
  final watch = Stopwatch()..start();
  await test.until(() => page.current == null, 'the end of the recording');
  final quiet = watch.elapsedMilliseconds;
  test.check(
    page.clips.length == before + 1 &&
        page.clips.first.frames > 30 &&
        page.clips.first.bytes > 10000,
    'it ends $quiet ms after the motion: ${clipText(0)}',
  );
  test.check(
    page.picture.shownFps.value > 10,
    'the live picture ran on: ${page.picture.shownFps.value.toStringAsFixed(1)} fps',
  );

  // 3. a second clip; the camera is in video mode already
  await test.pause(2500);
  await record(1000);
  test.check(
    page.clips.length == before + 2,
    'second recording after ${page.startMillis} ms: ${clipText(0)}',
  );
  await test.pause(500);
  await test.screenshot('clips');
  final video = page.clips.first.video;
  test.log('video for a check elsewhere: $video');

  // 4. the detail of a clip, and deleting it
  await test.tap('clip-1');
  test.check(page.selected == page.clips[1], 'tap on a clip opens it');
  await test.pause(500);
  await test.screenshot('detail');
  final doomed = page.selected!;
  await test.tap('delete');
  test.check(
    page.clips.length == before + 1 &&
        !File(doomed.video).existsSync() &&
        !File(doomed.picture).existsSync() &&
        !File(doomed.info).existsSync(),
    'Delete removes the clip and its three files',
  );

  // 5. standby
  await test.pause(2500);
  await test.tap('armed');
  page.testMotion = 0.2;
  await test.pause(1500);
  test.check(
    !page.armed && page.current == null,
    'in standby motion starts nothing',
  );
  page.testMotion = 0;
  await test.tap('armed');
  await test.tap('sensitivity-high');
  test.check(
    page.armed && page.trigger.minArea == Sensitivity.high.minArea,
    'watching again, sensitivity high: '
    '${page.trigger.minArea * 100} % of the picture',
  );

  // 6. the real picture, for information
  page
    ..testMotion = null
    ..largestMotion = 0;
  final clipsBefore = page.clips.length;
  await test.pause(5000);
  final started = page.current != null || page.clips.length > clipsBefore;
  test.log(
    'the room for 5 s: at most '
    '${(page.largestMotion * 100).toStringAsFixed(2)} % of the picture '
    'moved, ${started ? 'a recording started' : 'no recording'}',
  );
  if (page.current != null) {
    page.setArmed(false);
    await test.until(() => page.current == null, 'the end of the recording');
  }
}
