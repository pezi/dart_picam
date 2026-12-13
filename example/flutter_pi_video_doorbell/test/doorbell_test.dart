// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';

import 'package:flutter_pi_video_doorbell/doorbell.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('contact bounce and a held button only ring once until released', () {
    final button = DoorButton();
    expect(button.update(true, 5), isFalse);
    expect(button.update(false, 20), isFalse);
    expect(button.update(true, 25), isFalse);
    expect(button.update(true, 74), isFalse);
    expect(button.update(true, 75), isTrue);
    expect(button.update(true, 5000), isFalse);
    expect(button.update(false, 5001), isFalse);
    expect(button.update(true, 5020), isFalse);
    expect(button.update(false, 5030), isFalse);
    expect(button.update(false, 5100), isFalse);
    expect(button.update(true, 5110), isFalse);
    expect(button.update(true, 5160), isTrue);
  });

  test(
    'visitor history excludes partial snapshots, links and unrelated JPEGs',
    () {
      final dir = Directory.systemTemp.createTempSync('visitor_');
      addTearDown(() => dir.deleteSync(recursive: true));
      const first = 'visitor_20261212_000000_123456.jpg';
      const last = 'visitor_20261212_010000_123457.jpg';
      for (final name in [first, last, 'other.jpg', '$last.part']) {
        File('${dir.path}/$name').createSync();
      }
      Link('${dir.path}/visitor_20261212_000100_123458.jpg').createSync(first);
      expect(visitors(dir).map((file) => file.uri.pathSegments.last), [
        last,
        first,
      ]);
    },
  );
}
