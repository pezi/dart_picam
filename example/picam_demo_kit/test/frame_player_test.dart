// Copyright (c) 2026, the dart_picam authors. BSD-style license, see LICENSE.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  testWidgets('an unreadable image does not stop the film', (tester) async {
    final directory = Directory.systemTemp.createTempSync('player_test');
    addTearDown(() => directory.deleteSync(recursive: true));
    final shown = <int>[];
    var done = false;
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xff00ff00), BlendMode.src);
      final image = await recorder.endRecording().toImage(4, 4);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final good = png!.buffer.asUint8List();
      final frames = [for (var i = 0; i < 4; i++) '${directory.path}/$i.png'];
      File(frames[0]).writeAsBytesSync(good);
      File(frames[1]).writeAsBytesSync(good.sublist(0, 20)); // cut off
      // 2 is missing
      File(frames[3]).writeAsBytesSync(good);
      await tester.pumpWidget(
        FramePlayer(
          frames: frames,
          fps: 5,
          decodeWidth: 4,
          loop: false,
          onFrame: shown.add,
          onDone: () => done = true,
        ),
      );
      for (var i = 0; i < 50 && !done; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    });
    expect(done, isTrue);
    expect(shown, [0, 3]);
    await tester.pumpWidget(const SizedBox());
  });
}
