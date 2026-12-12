// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:isolate';
import 'dart:math' as math;

import 'package:picam_demo_kit/picam_demo_kit.dart';

import 'code_content.dart';
import 'code_reader.dart';
import 'main.dart';
import 'scan_log.dart';
import 'test_codes.dart';

/// A drawn code and what the card has to say about it. [module] is the
/// width of the thinnest line in pixels of a picture 1280 pixels wide.
typedef _Case = ({
  (String, CodeFormat) code,
  CodeKind kind,
  String title,
  double module,
  double angle,
});

const List<_Case> _cases = [
  (
    code: TestCodes.wifi,
    kind: CodeKind.wifi,
    title: 'Demo Net',
    module: 5,
    angle: 12,
  ),
  (
    code: TestCodes.web,
    kind: CodeKind.web,
    title: 'https://pub.dev/packages/dart_picam',
    module: 4,
    angle: 33,
  ),
  (
    code: TestCodes.contact,
    kind: CodeKind.contact,
    title: 'Ada Lovelace',
    module: 4,
    angle: -8,
  ),
  (
    code: TestCodes.dataMatrix,
    kind: CodeKind.text,
    title: 'Data Matrix 0312',
    module: 6,
    angle: 8,
  ),
  (
    code: TestCodes.pdf417,
    kind: CodeKind.text,
    title: 'PDF417 holds a longer text in rows',
    module: 3,
    angle: 3,
  ),
  (
    code: TestCodes.ean13,
    kind: CodeKind.product,
    title: '4012345678901',
    module: 3.5,
    angle: 2,
  ),
  (
    code: TestCodes.isbn,
    kind: CodeKind.book,
    title: '9780306406157',
    module: 3.5,
    angle: -3,
  ),
  (
    code: TestCodes.ean8,
    kind: CodeKind.product,
    title: '40123455',
    module: 3.5,
    angle: 0,
  ),
  (
    code: TestCodes.upcA,
    kind: CodeKind.product,
    title: '036000291452',
    module: 3.5,
    angle: 1,
  ),
  (
    code: TestCodes.upcE,
    kind: CodeKind.product,
    title: '01234565',
    module: 3.5,
    angle: -1,
  ),
  (
    code: TestCodes.code128,
    kind: CodeKind.text,
    title: 'PICAM-0312',
    module: 3.5,
    angle: 2,
  ),
  (
    code: TestCodes.code93,
    kind: CodeKind.text,
    title: 'CODE 93',
    module: 3.5,
    angle: 0,
  ),
  (
    code: TestCodes.code39,
    kind: CodeKind.text,
    title: 'DART PICAM',
    module: 3.5,
    angle: -2,
  ),
  (
    code: TestCodes.itf,
    kind: CodeKind.text,
    title: '00123456789012',
    module: 3.5,
    angle: 1,
  ),
  (
    code: TestCodes.codabar,
    kind: CodeKind.text,
    title: '40156',
    module: 3.5,
    angle: 0,
  ),
  // a barcode held upright
  (
    code: TestCodes.ean13,
    kind: CodeKind.product,
    title: '4012345678901',
    module: 3.5,
    angle: 90,
  ),
];

/// Drawing a picture takes a moment: not on the thread of the screen.
Future<TestFrame> _drawn(
  String text,
  CodeFormat format,
  int width,
  int height,
  double module,
  double angle,
) => Isolate.run(
  () => drawCode(
    text,
    format,
    width: width,
    height: height,
    module: module,
    angle: angle,
  ),
);

/// Format, kind and length of a scan: what the camera reads belongs to
/// whoever holds it there and is not printed.
String _about(Scan scan) =>
    '${scan.code.format.label}${scan.code.upright ? ' (upright)' : ''}, '
    '${scan.content.kind.label}, ${scan.code.text.length} characters';

/// There is no code in front of the camera on command. The reader is
/// therefore checked with drawn pictures of codes, which go the way of a
/// frame of the camera; before and after, the camera is scanned as it is.
///
/// With `PICAM_DEMO_SELFTEST_CAMERA=30` the test then waits 30 seconds
/// for codes held in front of the camera and says what it read.
Future<void> runSelfTest(SelfTest test, ReaderPageState page) async {
  test.log(
    'camera ${page.widget.camera.info.model}, looking for '
    '${page.formats.map((f) => f.label).join(', ')}',
  );
  await test.until(
    () => page.picture.total > 0 && page.reader != null,
    'the first picture and the code reader',
  );
  await test.pause(4000);
  final width = page.frameWidth, height = page.frameHeight;
  test.check(
    page.picture.shownFps.value > 5 && page.scans > 5,
    'live picture of ${width}x$height at '
    '${page.picture.shownFps.value.toStringAsFixed(1)} fps, '
    '${page.scansPerSecond.value.toStringAsFixed(1)} scans per second, '
    '${(page.scanMicros / page.scans / 1000).toStringAsFixed(0)} ms each',
  );
  // for information: what is right depends on what the camera looks at
  test.log(
    'the camera sees '
    '${page.current == null ? 'no code' : _about(page.current!)}',
  );
  await test.screenshot('live');
  page.clear();

  // 1. drawn pictures of every format
  // drawn for a picture 1280 pixels wide and not smaller in a smaller one:
  // a code needs its two pixels and more for the thinnest line
  final scale = math.max(1.0, width / 1280);
  TestFrame? lastFrame;
  var read = 0;
  for (final c in _cases) {
    final (text, format) = c.code;
    if (!page.formats.contains(format)) {
      test.log('${format.label} is not looked for, left out');
      continue;
    }
    final frame = await _drawn(
      text,
      format,
      width,
      height,
      c.module * scale,
      c.angle,
    );
    final before = page.history.length;
    final result = await page.scanDrawn(frame);
    final scan = page.current;
    final ok =
        result.added &&
        scan != null &&
        scan.code.text == text &&
        scan.code.format == format &&
        scan.code.upright == (c.angle == 90) &&
        scan.content.kind == c.kind &&
        scan.content.title == c.title &&
        page.history.length == before + 1;
    test.check(
      ok,
      '${format.label}${c.angle == 90 ? ' held upright' : ''}: '
      '${ok
          ? 'read in scan ${result.scans} of its picture as '
                '"${c.kind.label}"'
          : result.added
          ? 'read as something else'
          : 'not read in ${result.scans} scans'}, '
      '${(result.micros / 1000).round()} ms',
    );
    if (ok) {
      read++;
      lastFrame = frame;
    }
    if (identical(c, _cases.first) && ok) {
      await test.pause(120);
      test.check(
        (test.find('card-title')?.widget as DemoText?)?.text == 'Demo Net' &&
            (test.find('card-kind')?.widget as DemoText?)?.text ==
                'Wi-Fi network' &&
            scan.content.detail('Security') == 'WPA' &&
            scan.content.detail('Password') == 'pass;word 42',
        'the card shows the Wi-Fi network with its name, security and '
        'password',
      );
      await test.screenshot('wifi');
    }
    if (identical(c.code, TestCodes.ean13) && c.angle != 90 && ok) {
      await test.pause(120);
      await test.screenshot('product');
    }
  }
  test.check(
    page.decoderErrors == 0,
    'the decoder failed ${page.decoderErrors} times in ${page.scans} scans',
  );

  // 2. the list
  if (lastFrame != null && page.history.length >= 3) {
    final before = page.history.length;
    final again = await page.scanDrawn(lastFrame, attempts: 3);
    test.check(
      !again.added &&
          page.history.length == before &&
          page.history.first.code.sameAs(page.log.seen),
      'the same code again is read and is not a new scan: '
      '$before scans in the list',
    );
    await test.pause(200);
    await test.screenshot('list');
    await test.tap('history-2');
    test.check(
      identical(page.current, page.history[2]) &&
          (test.find('card-title')?.widget as DemoText?)?.text ==
              page.history[2].content.title,
      'a tap on the third scan of the list shows it on the card',
    );
    await test.tap('clear');
    test.check(
      page.history.isEmpty &&
          page.current == null &&
          test.find('card-title') == null,
      'Clear empties the list and the card',
    );
  } else {
    test.check(false, 'the list: only $read codes were read');
  }

  // 3. the camera again
  final scansBefore = page.scans;
  page.resumeCamera();
  await test.pause(3000);
  test.check(
    page.picture.shownFps.value > 5 && page.scans > scansBefore + 3,
    'the camera is scanned again: '
    '${page.picture.shownFps.value.toStringAsFixed(1)} fps, '
    '${page.scansPerSecond.value.toStringAsFixed(1)} scans per second',
  );

  // 4. on request: codes held in front of the camera
  final seconds = demoInt('SELFTEST_CAMERA', 0, max: 600);
  if (seconds > 0) {
    test.log('hold codes in front of the camera now, for $seconds seconds');
    final known = <Scan>{};
    final from = page.scans;
    final watch = Stopwatch()..start();
    while (watch.elapsed.inSeconds < seconds) {
      await test.pause(100);
      for (final scan in page.history.reversed.toList()) {
        if (known.add(scan)) {
          test.log(
            'read after ${(watch.elapsedMilliseconds / 1000).toStringAsFixed(1)} '
            's: ${_about(scan)}',
          );
          if (known.length <= 4) {
            await test.screenshot('camera_${known.length}');
          }
        }
      }
    }
    test.log(
      '${known.length} code(s) read from the camera in $seconds seconds '
      'and ${page.scans - from} scans',
    );
  }
}
