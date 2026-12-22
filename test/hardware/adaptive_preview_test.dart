// Copyright (c) 2026, the dart_picam authors. BSD-style license, see LICENSE.
@TestOn('linux')
@Tags(['hardware'])
library;

import 'dart:io';

import 'package:dart_picam/dart_picam.dart';
import 'package:test/test.dart';

import 'util.dart';

void main() {
  tearDownAll(Picam.reset);
  for (final info in Picam.cameras) {
    test('adaptive preview during recording on ${info.model}', () async {
      final camera = PiCamera.open(info.index);
      addTearDown(camera.dispose);
      expect(camera.adaptivePreview, isFalse);
      camera.adaptivePreview = true;
      await camera
          .configure(const CameraConfig.video(previewSize: Resolution.hd));
      if (camera.activeConfig!.previewSize != Resolution.hd ||
          camera.activeConfig!.size != Resolution.hd ||
          !info.hasH264Encoder) {
        markTestSkipped('needs 720p preview and recording');
        return;
      }
      await camera.start();
      final path = '${testOutputDirectory().path}/adaptive-${info.index}.mp4';
      await camera.startRecording(path);
      Future<CameraFrame> next() async {
        while (true) {
          final frame = camera.tryAcquireFrame();
          if (frame != null) {
            expect(frame.pixels.length, frame.width * frame.height * 4);
            return frame;
          }
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      }

      final held = await next();
      expect(held.width, 1280);
      final sample = held.pixels.first;
      var reduced = false;
      for (var i = 0; i < 22; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 350));
        final frame = await next();
        reduced = frame.width == 640 && frame.height == 360;
        frame.release();
        if (reduced) break;
      }
      expect(reduced, isTrue);
      expect(held.pixels.first, sample);
      held.release();
      var recovered = false;
      for (var i = 0; i < 70; i++) {
        final frame = await next();
        recovered = frame.width == 1280 && frame.height == 720;
        frame.release();
        if (recovered) break;
      }
      expect(recovered, isTrue);
      camera.adaptivePreview = false;
      expect(camera.activeConfig!.previewSize, Resolution.hd);
      final stats = await camera.stopRecording();
      expect(mp4SampleCount(File(path).readAsBytesSync()), stats.frames);
    }, timeout: const Timeout(Duration(seconds: 45)));
  }
}
