// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'package:flutter_pi_code_reader/code_content.dart';
import 'package:flutter_pi_code_reader/code_reader.dart';
import 'package:flutter_pi_code_reader/scan_log.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  var now = DateTime(2026, 12, 12, 10);
  void later(int milliseconds) =>
      now = now.add(Duration(milliseconds: milliseconds));
  ScanLog newLog({int length = 50}) =>
      ScanLog(length: length, clock: () => now);

  const qr = ScannedCode('https://example.org', CodeFormat.qr, []);
  const qrAgain = ScannedCode('https://example.org', CodeFormat.qr, [
    (x: 0.5, y: 0.5),
  ]);
  const ean = ScannedCode('4012345678901', CodeFormat.ean13, []);
  const itf = ScannedCode('00123456789012', CodeFormat.itf, []);
  const otherItf = ScannedCode('123456', CodeFormat.itf, []);

  test('a new code is a scan with its content and the time', () {
    final log = newLog();
    final scan = log.add(qr);
    expect(scan, isNotNull);
    expect(scan!.content.kind, CodeKind.web);
    expect(scan.time, now);
    expect(scan.clockTime, '10:00:00');
    expect(log.scans, [scan]);
    expect(log.inView, qr);
  });

  test('a code that stays in front of the camera is one scan', () {
    final log = newLog();
    expect(log.add(qr), isNotNull);
    for (var i = 0; i < 40; i++) {
      later(170);
      // read in most pictures, somewhere else in the picture each time
      expect(log.add(i % 4 == 3 ? null : qrAgain), isNull);
    }
    expect(log.scans, hasLength(1));
    expect(log.inView, qrAgain);
  });

  test('a code counts again after three seconds without it', () {
    final log = newLog();
    log.add(qr);
    later(2900);
    expect(log.add(qr), isNull, reason: 'seen again in time');
    later(2900);
    expect(log.add(qr), isNull, reason: 'the time runs from the last sight');
    later(3000);
    expect(log.add(qr), isNotNull);
    expect(log.scans, hasLength(2));
  });

  test('two codes in the picture are two scans, however they alternate', () {
    final log = newLog();
    expect(log.add(qr), isNotNull);
    later(200);
    expect(log.add(ean), isNotNull, reason: 'another code counts at once');
    for (var i = 0; i < 40; i++) {
      later(200);
      expect(log.add(i.isEven ? qr : ean), isNull);
    }
    expect(log.scans.map((s) => s.code.text), [
      '4012345678901',
      'https://example.org',
    ]);
    // the first goes away, the second stays
    for (var i = 0; i < 16; i++) {
      later(200);
      expect(log.add(ean), isNull);
    }
    expect(log.add(qr), isNotNull);
  });

  test('the outline goes after three pictures without the code', () {
    final log = newLog();
    log.add(qr);
    log.add(null);
    log.add(null);
    expect(log.inView, qr);
    log.add(null);
    expect(log.inView, isNull);
    expect(log.seen, isNull);
  });

  test('a format without a proper check needs two pictures that agree', () {
    final log = newLog();
    expect(log.add(itf), isNull);
    expect(log.inView, isNull, reason: 'not believed yet');
    expect(log.seen, itf);
    expect(log.add(itf), isNotNull);
    expect(log.inView, itf);
    // held: no third picture needed, and no new scan
    expect(log.add(itf), isNull);
    expect(log.scans, hasLength(1));
  });

  test('two different such codes, or one picture in between, do not agree', () {
    final log = newLog();
    expect(log.add(itf), isNull);
    expect(log.add(otherItf), isNull);
    expect(log.add(itf), isNull);
    expect(log.add(null), isNull);
    expect(log.add(itf), isNull);
    expect(log.scans, isEmpty);
    expect(log.add(itf), isNotNull);
  });

  test('the list keeps the newest scans', () {
    final log = newLog(length: 3);
    for (var i = 0; i < 5; i++) {
      log.add(ScannedCode('code $i', CodeFormat.qr, const []));
    }
    expect(log.scans.map((s) => s.code.text), ['code 4', 'code 3', 'code 2']);
  });

  test('clear empties the list; the code in view does not come back', () {
    final log = newLog();
    log.add(qr);
    log.clear();
    expect(log.scans, isEmpty);
    later(500);
    expect(log.add(qr), isNull);
    later(3100);
    expect(log.add(qr), isNotNull);
  });
}
