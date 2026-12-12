// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_pi_code_reader/code_reader.dart';
import 'package:flutter_pi_code_reader/test_codes.dart';
import 'package:flutter_test/flutter_test.dart';

/// Scans [frame] up to [scans] times, as the app scans the pictures of a
/// camera one after the other, and returns the code and the number of the
/// scan that read it.
(ScannedCode?, int) readWithin(
  CodeDecoder decoder,
  TestFrame frame,
  int scans,
) {
  final grey = greyOf(frame.rgba, frame.width, frame.height);
  for (var n = 1; n <= scans; n++) {
    final code = decoder.read(grey, frame.width, frame.height);
    if (code != null) {
      return (code, n);
    }
  }
  return (null, scans);
}

void main() {
  group('drawn codes', () {
    for (final (text, format) in TestCodes.everyFormat) {
      test('${format.label} is read', () {
        final decoder = CodeDecoder(formats: CodeFormat.values.toSet());
        final frame = drawCode(
          text,
          format,
          module: format.isBarcode ? 3.5 : 5,
        );
        final (code, _) = readWithin(decoder, frame, 4);
        expect(code?.text, text);
        expect(code?.format, format);
        expect(code?.upright, isFalse);
        expect(decoder.errors, 0);
      });
    }

    test('a QR code is read at any angle', () {
      final decoder = CodeDecoder();
      for (final angle in [0.0, 17, 30, 45, 90, 135, 200, 311]) {
        final (text, format) = TestCodes.web;
        final frame = drawCode(text, format, angle: angle.toDouble());
        final (code, _) = readWithin(decoder, frame, 4);
        expect(code?.text, text, reason: 'turned by $angle degrees');
      }
    });

    test('a QR code is read away from the middle of the picture', () {
      final decoder = CodeDecoder();
      final (text, format) = TestCodes.contact;
      final frame = drawCode(text, format, centreX: 0.25, centreY: 0.7);
      expect(readWithin(decoder, frame, 4).$1?.text, text);
    });

    test('the outline of a QR code is where the code is', () {
      final decoder = CodeDecoder();
      for (final angle in [0.0, 30.0]) {
        final (text, format) = TestCodes.web;
        final frame = drawCode(text, format, module: 6, angle: angle);
        final (code, _) = readWithin(decoder, frame, 4);
        expect(code, isNotNull);
        expect(code!.outline, hasLength(4));
        // every drawn corner has a corner of the outline within 1.5 % of
        // the picture
        for (final corner in frame.corners) {
          final nearest = code.outline
              .map(
                (p) => math.max((p.x - corner.x).abs(), (p.y - corner.y).abs()),
              )
              .reduce(math.min);
          expect(nearest, lessThan(0.015), reason: 'turned by $angle degrees');
        }
      }
    });

    test('a barcode is read upright, in both directions', () {
      final decoder = CodeDecoder();
      for (final angle in [90.0, 270.0]) {
        final (text, format) = TestCodes.ean13;
        final frame = drawCode(text, format, module: 3.5, angle: angle);
        final (code, _) = readWithin(decoder, frame, 4);
        expect(code?.text, text, reason: 'turned by $angle degrees');
        expect(code!.upright, isTrue);
        // a line from top to bottom through the code
        expect(code.outline, hasLength(2));
        final xs = frame.corners.map((c) => c.x);
        final ys = frame.corners.map((c) => c.y);
        for (final p in code.outline) {
          expect(
            p.x,
            inInclusiveRange(xs.reduce(math.min), xs.reduce(math.max)),
          );
          expect(
            p.y,
            inInclusiveRange(
              ys.reduce(math.min) - 0.02,
              ys.reduce(math.max) + 0.02,
            ),
          );
        }
        expect((code.outline[0].x - code.outline[1].x).abs(), lessThan(0.01));
        expect((code.outline[0].y - code.outline[1].y).abs(), greaterThan(0.2));
      }
    });

    test('the line of a barcode lies on the barcode', () {
      final decoder = CodeDecoder();
      final (text, format) = TestCodes.code128;
      final frame = drawCode(text, format, module: 3.5, centreY: 0.45);
      final (code, _) = readWithin(decoder, frame, 4);
      expect(code?.text, text);
      expect(code!.outline, hasLength(2));
      for (final p in code.outline) {
        expect(p.x, inInclusiveRange(frame.corners[0].x, frame.corners[1].x));
        expect(p.y, inInclusiveRange(frame.corners[0].y, frame.corners[3].y));
      }
    });

    test('a picture without a code gives nothing', () {
      final decoder = CodeDecoder(formats: CodeFormat.values.toSet());
      // a module of a hundredth of a pixel: a grey dot
      final frame = drawCode('x', CodeFormat.qr, module: 0.01);
      expect(readWithin(decoder, frame, 8).$1, isNull);
      expect(decoder.errors, 0);
    });

    test('only the formats asked for are read', () {
      final (text, format) = TestCodes.ean13;
      final frame = drawCode(text, format, module: 3.5);
      expect(
        readWithin(CodeDecoder(formats: {CodeFormat.qr}), frame, 4).$1,
        isNull,
      );
      expect(
        readWithin(CodeDecoder(formats: {CodeFormat.ean13}), frame, 4).$1?.text,
        text,
      );
    });

    test('Aztec is not looked for unless asked for', () {
      final (text, format) = TestCodes.aztec;
      final frame = drawCode(text, format, module: 5);
      expect(CodeFormat.defaults, isNot(contains(CodeFormat.aztec)));
      expect(readWithin(CodeDecoder(), frame, 4).$1, isNull);
    });
  });

  // How often zxing_lib reads a code that is somewhere in the picture, at
  // some size, a little out of focus and noisy. The numbers of the first
  // run are in the README; the limits here are well below them.
  group('random pictures, read within four scans', () {
    final groups = {
      'QR code': ([TestCodes.wifi, TestCodes.web, TestCodes.contact], 0.75),
      'product barcode': (
        [
          TestCodes.ean13,
          TestCodes.ean8,
          TestCodes.upcA,
          TestCodes.upcE,
          TestCodes.isbn,
        ],
        0.7,
      ),
      'Code 128 and 93': ([TestCodes.code128, TestCodes.code93], 0.6),
      'Code 39, ITF, Codabar': (
        [TestCodes.code39, TestCodes.itf, TestCodes.codabar],
        0.7,
      ),
    };
    for (final MapEntry(key: name, value: (codes, limit)) in groups.entries) {
      test(name, () {
        const pictures = 30;
        final decoder = CodeDecoder();
        final random = math.Random(42);
        var read = 0;
        for (var k = 0; k < pictures; k++) {
          final (text, format) = codes[k % codes.length];
          final frame = drawCode(
            text,
            format,
            module: format.isBarcode
                ? 2.2 + random.nextDouble() * 2.3
                : 3 + random.nextDouble() * 4,
            angle: format.isBarcode
                ? random.nextDouble() * 12 - 6
                : random.nextDouble() * 360,
            centreX: 0.38 + random.nextDouble() * 0.24,
            centreY: format.isBarcode
                ? 0.42 + random.nextDouble() * 0.16
                : 0.38 + random.nextDouble() * 0.24,
            blur: 1 + random.nextInt(2),
            noise: 4 + random.nextInt(8),
            seed: k,
          );
          final (code, _) = readWithin(decoder, frame, 4);
          if (code != null) {
            // what is read has to be right
            expect(code.text, text);
            expect(code.format, format);
            read++;
          }
        }
        printOnFailure('$name: $read of $pictures read');
        expect(read / pictures, greaterThanOrEqualTo(limit));
        expect(decoder.errors, 0);
      });
    }
  });

  test('grey values of an RGBA picture', () {
    final rgba = Uint8List.fromList([
      255, 255, 255, 255, // white
      0, 0, 0, 255, // black
      255, 0, 0, 255, // red
      0, 255, 0, 255, // green
    ]);
    expect(greyOf(rgba, 2, 2), [255, 0, 63, 127]);
  });

  test('a list of formats from a setting', () {
    final (formats, unknown) = CodeFormat.parseList('qr, EAN-13,code_128,foo,');
    expect(formats, {CodeFormat.qr, CodeFormat.ean13, CodeFormat.code128});
    expect(unknown, ['foo']);
  });

  group('reader isolate', () {
    test('reads a picture and skips one while it is busy', () async {
      final reader = await CodeReader.start();
      final (text, format) = TestCodes.web;
      final frame = drawCode(text, format);
      final first = reader.scan(frame.rgba, frame.width, frame.height);
      expect(first, isNotNull);
      expect(reader.isBusy, isTrue);
      // still busy with the first picture
      expect(reader.scan(frame.rgba, frame.width, frame.height), isNull);
      var result = await first!;
      expect(reader.isBusy, isFalse);
      for (var n = 1; n < 4 && result.code == null; n++) {
        result = await reader.scan(frame.rgba, frame.width, frame.height)!;
      }
      expect(result.code?.text, text);
      expect(result.code?.format, format);
      expect(result.micros, greaterThan(0));
      expect(result.errors, 0);
      await reader.close();
      expect(reader.scan(frame.rgba, frame.width, frame.height), isNull);
    });

    test('a picture that is too small is refused', () async {
      final reader = await CodeReader.start(formats: {CodeFormat.qr});
      expect(() => reader.scan(Uint8List(16), 640, 480), throwsArgumentError);
      expect(reader.isBusy, isFalse);
      await reader.close();
    });
  });
}
