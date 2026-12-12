// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';

import 'package:picam_demo_kit/picam_demo_kit.dart';

import 'main.dart';

/// Moves the sliders with touch events and checks in the live picture and
/// in the reports of the camera that each setting does what it says.
Future<void> runSelfTest(SelfTest test, ControlsPageState page) async {
  double brightness() => page.stats.value!.brightness;
  String b(double v) => v.toStringAsFixed(0);

  /// The mean over about a second, after the camera had time to react.
  /// [redShare] is red / (red + blue): 0.5 for a neutral picture.
  Future<({double brightness, double colour, double redShare})> settle([
    int wait = 1500,
  ]) async {
    await test.pause(wait);
    var sumB = 0.0, sumC = 0.0, sumR = 0.0;
    const n = 10;
    for (var i = 0; i < n; i++) {
      final s = page.stats.value!;
      sumB += s.brightness;
      sumC += s.colour;
      sumR += s.red / (s.red + s.blue + 1);
      await test.pause(100);
    }
    return (brightness: sumB / n, colour: sumC / n, redShare: sumR / n);
  }

  test.log('camera ${page.widget.camera.info.model}');
  await test.until(() => page.stats.value != null, 'the first picture');
  await test.until(() => page.metadata != null, 'the first report');
  final start = await settle(3000);
  test.check(
    page.picture.shownFps.value > 10,
    'live picture at ${page.picture.shownFps.value.toStringAsFixed(1)} fps, '
    'brightness ${b(start.brightness)} of 255',
  );
  await test.screenshot('start');

  // brightness
  await test.tap('slider-brightness', fx: 0.85);
  var now = await settle();
  test.check(
    page.brightness > 0.4 && now.brightness > start.brightness + 15,
    'brightness slider at ${page.brightness.toStringAsFixed(2)}: picture '
    '${b(start.brightness)} -> ${b(now.brightness)}',
  );
  await test.tap('slider-brightness', fx: 0.5);

  // saturation. Without colour the image processor of the Pi delivers both
  // colour planes as 127 instead of 128, which makes green 3 of 255 more
  // than red and blue in every pixel: a difference of 6.0 whatever the
  // camera looks at.
  await test.tap('slider-saturation', fx: 0.03);
  now = await settle();
  test.check(
    page.saturation < 0.1 && now.colour < 6.5 && now.colour < start.colour,
    'saturation slider at ${page.saturation.toStringAsFixed(2)}: colour '
    '${start.colour.toStringAsFixed(1)} -> ${now.colour.toStringAsFixed(1)} '
    '(grey: 6.0 is what the camera leaves)',
  );
  await test.tap('reset');
  final afterReset = await settle();
  test.check(
    page.saturation == 1 &&
        page.brightness == 0 &&
        (afterReset.brightness - start.brightness).abs() < 25,
    'reset: brightness ${b(afterReset.brightness)} again',
  );

  // manual exposure
  await test.tap('exposure-true');
  test.check(
    page.manualExposure && test.find('slider-shutter') != null,
    'manual exposure starts at 1/${(1000000 / page.shutterMicros).round()} s, '
    'gain ${page.gain.toStringAsFixed(1)}',
  );
  await test.tap('slider-shutter', fx: 0.3);
  final dark = await settle();
  final wanted = page.shutterMicros;
  final reported = page.metadata!.exposureTime.inMicroseconds;
  test.check(
    (reported - wanted).abs() < wanted * 0.25 + 100,
    'shutter set to ${wanted.round()} us, the camera reports $reported us',
  );
  await test.tap('slider-shutter', fx: 0.9);
  final bright = await settle();
  test.check(
    bright.brightness > dark.brightness + 10,
    'longer shutter (${page.shutterMicros.round()} us): picture '
    '${b(dark.brightness)} -> ${b(bright.brightness)}',
  );
  await test.tap('slider-gain', fx: 0.03);
  final lowGain = await settle();
  test.check(
    lowGain.brightness < bright.brightness - 10 &&
        (page.metadata!.analogueGain - page.gain).abs() < 0.3,
    'gain ${page.gain.toStringAsFixed(1)} (the camera reports '
    '${page.metadata!.analogueGain.toStringAsFixed(2)}): picture '
    '${b(bright.brightness)} -> ${b(lowGain.brightness)}',
  );
  await test.screenshot('manual');
  await test.tap('exposure-false');
  now = await settle(2500);
  test.check(
    !page.manualExposure && (now.brightness - start.brightness).abs() < 25,
    'automatic exposure again: brightness ${b(now.brightness)}',
  );

  // white balance by hand
  await test.tap('wb-manual');
  await test.tap('slider-red', fx: 0.9);
  await test.tap('slider-blue', fx: 0.1);
  final red = await settle();
  test.check(
    red.redShare > start.redShare + 0.15,
    'manual white balance red ${page.redGain.toStringAsFixed(2)} blue '
    '${page.blueGain.toStringAsFixed(2)}: share of red in the picture '
    '${start.redShare.toStringAsFixed(2)} -> ${red.redShare.toStringAsFixed(2)}',
  );
  await test.screenshot('white_balance');
  await test.tap('wb-auto');
  now = await settle(2500);
  test.check(
    (now.redShare - start.redShare).abs() < 0.08,
    'automatic white balance again: share of red '
    '${now.redShare.toStringAsFixed(2)}',
  );

  // zoom: set without an error; what it shows is not measured here
  await test.tap('slider-zoom', fx: 0.5);
  await test.pause(800);
  test.check(
    page.zoom > 2 && page.message == null,
    'zoom ${page.zoom.toStringAsFixed(1)}x accepted by the camera',
  );
  await test.screenshot('zoom');
  await test.tap('reset');

  // a photo with the settings
  await test.tap('photo');
  await test.until(() => page.photoPath != null, 'the photo');
  final path = page.photoPath!;
  test.check(
    File(path).existsSync(),
    'photo $path, ${fileSize(File(path).lengthSync())}, '
    '${test.imageSize(path)}',
  );
  await test.pause(1500);
  // the picture of a USB webcam is back two seconds after its restart
  final back = Stopwatch()..start();
  while (page.picture.shownFps.value <= 10 && back.elapsedMilliseconds < 5000) {
    await test.pause(100);
  }
  test.check(
    page.picture.shownFps.value > 10 && brightness() > 0,
    'the live picture continues after the photo',
  );
}
