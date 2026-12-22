// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

@TestOn('linux')
@Tags(['hardware'])
library;

import 'dart:io';

import 'package:dart_picam/dart_picam.dart';
import 'package:test/test.dart';

import 'util.dart';

Future<void> waitForVideo(PiCamera camera) async {
  final watch = Stopwatch()..start();
  while (!camera.recordingHasFrames) {
    if (watch.elapsed > const Duration(seconds: 8)) fail('no encoded video');
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
}

void main() {
  final out = testOutputDirectory();
  tearDownAll(Picam.reset);
  for (final info in Picam.cameras) {
    group('${info.index} ${info.model}', () {
      late PiCamera camera;
      setUp(() => camera = PiCamera.open(info.index));
      tearDown(() => camera.dispose());

      test('focus region capability, reset and input validation', () async {
        expect(() => camera.setFocusPoint(double.nan, .5), throwsArgumentError);
        expect(() => camera.setFocusPoint(.1, 1.1), throwsArgumentError);
        if (!camera.info.supportsFocusPoint) {
          expect(
              () => camera.setFocusPoint(.2, .8),
              throwsA(isA<PicamException>().having(
                  (e) => e.errorCode, 'code', PicamErrorCode.unsupported)));
          return;
        }
        camera.autofocusMode = AutofocusMode.continuous;
        camera.setFocusPoint(.1, .9);
        await camera.start();
        camera.zoom = 2;
        camera.setFocusPoint(1, 0);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        camera.resetFocusPoint();
      });

      test('pause before first frame and snapshot without preview', () async {
        final path = '${out.path}/controls_${info.index}.h264';
        await camera.startRecording(path, size: Resolution.vga);
        await camera.pauseRecording();
        final size = camera.activeConfig!.size;
        expect(jpegSize(await camera.capturePhoto(size: size)), size);
        await camera.resumeRecording();
        await waitForVideo(camera);
        await Future<void>.delayed(const Duration(milliseconds: 650));
        final stats = await camera.stopRecording();
        expect(stats.audioDuration, Duration.zero);
        expect(h264FrameCount(File(path).readAsBytesSync()), stats.frames);
      });

      for (final encoder in [
        VideoEncoder.auto,
        if (info.hasSoftwareH264Encoder) VideoEncoder.software
      ]) {
        test('snapshots, two pauses, resume and stop paused ($encoder)',
            () async {
          final prefix = '${out.path}/controls_${info.index}_${encoder.name}';
          final sound = info.microphone != null;
          final path = '$prefix.mp4';
          await expectLater(
              camera.pauseRecording(), throwsA(isA<PicamException>()));
          var frames = 0;
          final sub =
              camera.frames(size: const Resolution(640, 360)).listen((frame) {
            frames++;
            frame.release();
          });
          addTearDown(sub.cancel);
          await camera.startRecording(path,
              size: Resolution.hd,
              options: VideoOptions(
                  encoder: encoder,
                  audio: sound ? const AudioOptions() : null));
          await waitForVideo(camera);
          final size = camera.activeConfig!.size;
          await expectLater(
              camera.takePhoto(path), throwsA(isA<PicamException>()));
          await expectLater(camera.capturePhoto(size: const Resolution(42, 42)),
              throwsA(isA<PicamException>()));
          final watch = Stopwatch()..start();
          await camera.takePhoto('$prefix.jpg');
          expect(jpegSize(File('$prefix.jpg').readAsBytesSync()), size);
          for (var i = 0; i < 2; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 950));
            await camera.pauseRecording();
            watch.stop();
            await camera.pauseRecording();
            expect(camera.isRecording, isTrue);
            expect(camera.isRecordingPaused, isTrue);
            final before = frames;
            expect(jpegSize(await camera.capturePhoto()), size);
            await Future<void>.delayed(const Duration(milliseconds: 900));
            expect(frames, greaterThan(before));
            await camera.resumeRecording();
            watch.start();
            expect(camera.isRecordingPaused, isFalse);
          }
          await Future<void>.delayed(const Duration(milliseconds: 950));
          await camera.pauseRecording();
          watch.stop();
          await Future<void>.delayed(const Duration(milliseconds: 650));
          final stats = await camera.stopRecording();
          print(
              'active ${watch.elapsed}, $stats, audio ${stats.audioDuration}, gaps ${stats.audioGaps}');
          expect(camera.isRecordingPaused, isFalse);
          expect(camera.recordingHasFrames, isFalse);
          expect((stats.duration - watch.elapsed).inMilliseconds.abs(),
              lessThan(650));
          expect(mp4SampleCount(File(path).readAsBytesSync()), stats.frames);
          if (sound) {
            expect((stats.duration - stats.audioDuration).inMilliseconds.abs(),
                lessThan(300));
            expect(stats.audioGaps, 0);
          }
          await expectLater(
              camera.resumeRecording(), throwsA(isA<PicamException>()));
        });
      }
    });
  }
}
