// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// Tests against a USB webcam. Run on the Raspberry Pi:
//   dart test -t hardware --concurrency=1 test/hardware/webcam_test.dart
// Without a webcam the tests are skipped.

@TestOn('linux')
@Tags(['hardware'])
library;

import 'dart:async';
import 'dart:io';

import 'package:dart_picam/dart_picam.dart';
import 'package:test/test.dart';

import 'util.dart';

void main() {
  final out = testOutputDirectory();
  final webcams = Picam.cameras.where((c) => c.isUsb).toList();
  final skip = webcams.isEmpty ? 'no USB webcam attached' : null;

  tearDownAll(Picam.reset);

  group('webcam', skip: skip, () {
    late CameraInfo info;
    late PiCamera camera;
    late Set<Resolution> sizes;

    setUp(() {
      info = webcams.first;
      camera = PiCamera.open(info.index);
      sizes = {for (final mode in camera.info.modes!) mode.size};
    });
    tearDown(() => camera.dispose());

    test('information', () {
      expect(info.pipelineHandler, 'uvcvideo');
      expect(info.pixelArraySize, isNotNull);
      final formats = {for (final mode in camera.info.modes!) mode.format};
      expect(formats.intersection({'YUYV', 'MJPEG'}), isNotEmpty);
      expect(sizes, contains(info.pixelArraySize));
    });

    test('photo at full resolution', () async {
      final path = '${out.path}/webcam_full.jpg';
      await camera.takePhoto(path);
      expect(jpegSize(File(path).readAsBytesSync()), info.pixelArraySize);
      expect(camera.isRunning, isFalse);
    });

    test('a size the camera does not have gives the nearest smaller one',
        () async {
      final data = await camera.capturePhoto(size: const Resolution(700, 500));
      final size = jpegSize(data);
      expect(sizes, contains(size));
      expect(size.width, lessThanOrEqualTo(700));
      expect(size.height, lessThanOrEqualTo(500));
    });

    test('frame stream delivers RGBA frames', () async {
      final watch = Stopwatch();
      var count = 0;
      var colours = 0;
      final done = Completer<void>();
      final subscription = camera.frames(size: Resolution.vga).listen((frame) {
        if (count == 0) {
          watch.start();
          expect(frame.width, 640);
          expect(frame.height, 480);
          expect(frame.pixels.length, 640 * 480 * 4);
          final seen = <int>{};
          for (var i = 0; i < frame.pixels.length; i += 4 * 997) {
            expect(frame.pixels[i + 3], 0xFF);
            seen.add(frame.pixels[i] >> 4 << 8 |
                frame.pixels[i + 1] >> 4 << 4 |
                frame.pixels[i + 2] >> 4);
          }
          colours = seen.length;
        }
        count++;
        frame.release();
        if (count == 30 && !done.isCompleted) {
          watch.stop();
          done.complete();
        }
      });
      await done.future.timeout(const Duration(seconds: 15));
      await subscription.cancel();
      expect(colours, greaterThan(8));
      // the camera lowers its rate in dim light
      final fps = 29 * 1000 / watch.elapsedMilliseconds;
      expect(fps, inInclusiveRange(4, 33));
    });

    test('flipped frames have the same size', () async {
      await camera.flip(horizontal: true, vertical: true);
      final frame = await camera.frames(size: Resolution.vga).first;
      expect(Resolution(frame.width, frame.height), Resolution.vga);
      frame.release();
      await camera.flip(horizontal: false, vertical: false);
    });

    test('photo while the stream is running, stream continues', () async {
      var count = 0;
      final subscription = camera.frames().listen((frame) {
        count++;
        frame.release();
      });
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(count, greaterThan(3));
      final data = await camera.capturePhoto();
      expect(jpegSize(data), info.pixelArraySize);
      final before = count;
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(count, greaterThan(before + 3));
      await subscription.cancel();
    });

    test('MP4 recording with a smaller preview', () async {
      final path = '${out.path}/webcam.mp4';
      var previewFrames = 0;
      Resolution? previewSize;
      final subscription =
          camera.frames(size: const Resolution(640, 360)).listen((frame) {
        previewFrames++;
        previewSize = Resolution(frame.width, frame.height);
        frame.release();
      });
      await camera.startRecording(path, size: Resolution.hd);
      expect(camera.isRecording, isTrue);
      expect(camera.activeConfig!.size, Resolution.hd);
      previewFrames = 0;
      await Future<void>.delayed(const Duration(seconds: 3));
      final stats = await camera.stopRecording();
      await subscription.cancel();
      expect(previewSize, const Resolution(640, 360));
      // few frames, but some: many webcams slow down a lot in a dark room
      expect(previewFrames, greaterThan(5));
      expect(stats.frames, inInclusiveRange(6, 100));
      final data = File(path).readAsBytesSync();
      final root = parseMp4(data);
      expect(root.children.map((b) => b.type), ['ftyp', 'mdat', 'moov']);
      expect(mp4SampleCount(data), stats.frames);
    });

    test('recording restores the requested size after a USB preview fallback',
        () async {
      // Exercise software scaling even on webcams with a native 640x360 mode.
      const requested = Resolution(512, 288);
      final first = Completer<Resolution>();
      Resolution? latest;
      final subscription = camera.frames(size: requested).listen((frame) {
        final size = Resolution(frame.width, frame.height);
        frame.release();
        if (!first.isCompleted) first.complete(size);
        latest = size;
      });
      addTearDown(subscription.cancel);
      final initial = await first.future.timeout(const Duration(seconds: 8));
      expect(sizes, contains(initial));
      expect(camera.activeConfig!.previewSize, initial);

      await camera.startRecording('${out.path}/webcam_scaled.mp4',
          size: Resolution.vga);
      final configured = camera.activeConfig!.previewSize;
      latest = null;
      await Future<void>.delayed(const Duration(seconds: 3));
      final stats = await camera.stopRecording();
      expect(configured, requested);
      expect(latest, requested);
      expect(stats.frames, greaterThan(0));
    });

    test('MP4 recording with the software encoder', () async {
      if (!info.hasSoftwareH264Encoder) {
        markTestSkipped('libpicam.so was built without OpenH264');
        return;
      }
      final path = '${out.path}/webcam_software.mp4';
      await camera.startRecording(path,
          size: Resolution.vga,
          options: const VideoOptions(encoder: VideoEncoder.software));
      await Future<void>.delayed(const Duration(seconds: 3));
      final stats = await camera.stopRecording();
      expect(stats.encoder, VideoEncoder.software);
      expect(stats.frames, greaterThan(12));
      final data = File(path).readAsBytesSync();
      expect(parseMp4(data).find('avc1'), isNotNull);
      expect(mp4SampleCount(data), stats.frames);
    });

    test('MP4 recording with the sound of the built-in microphone', () async {
      if (info.microphone == null) {
        markTestSkipped('this webcam has no microphone');
        return;
      }
      expect(Picam.microphones.map((m) => m.device), contains(info.microphone));
      final path = '${out.path}/webcam_sound.mp4';
      await camera.startRecording(path,
          size: Resolution.hd,
          options: const VideoOptions(audio: AudioOptions()));
      await Future<void>.delayed(const Duration(seconds: 3));
      final stats = await camera.stopRecording();
      printOnFailure('$stats, sound ${stats.audioDuration}');
      expect(stats.frames, greaterThan(12));
      // both tracks begin together and end within a few frames of each other
      expect((stats.audioDuration - stats.duration).inMilliseconds.abs(),
          lessThan(300));
      expect(stats.audioGaps, 0);
      final data = File(path).readAsBytesSync();
      final moov = parseMp4(data).find('moov')!;
      expect(moov.children.where((b) => b.type == 'trak'), hasLength(2));
      expect(moov.find('avc1'), isNotNull);
      final opus = moov.find('Opus');
      expect(opus, isNotNull);
      expect(opus!.find('dOps'), isNotNull);
    });

    test('a microphone in use by another program fails at once', () async {
      final microphone = info.microphone;
      if (microphone == null) {
        markTestSkipped('this webcam has no microphone');
        return;
      }
      // arecord holds the device, as another recording program would
      final other = await Process.start('arecord',
          ['-q', '-D', microphone, '-f', 'S16_LE', '-r', '48000', '/dev/null']);
      try {
        await Future<void>.delayed(const Duration(seconds: 1));
        final watch = Stopwatch()..start();
        await expectLater(
            camera.startRecording('${out.path}/busy.mp4',
                options: const VideoOptions(audio: AudioOptions())),
            throwsA(isA<PicamException>()
                .having((e) => e.errorCode, 'errorCode', PicamErrorCode.io)
                .having((e) => e.errorMsg, 'errorMsg', contains('in use'))));
        expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
        expect(camera.isRecording, isFalse);
      } finally {
        other.kill();
        await other.exitCode;
      }
      // and the camera is still usable, with sound, afterwards; long enough
      // for a webcam whose picture starts two seconds late (Logitech C270)
      final stats = await camera.recordVideo('${out.path}/after_busy.mp4',
          duration: const Duration(seconds: 5),
          options: const VideoOptions(audio: AudioOptions()));
      expect(stats.audioDuration, greaterThan(const Duration(seconds: 1)));
    });

    test('sound needs an MP4 file and an existing microphone', () async {
      if (info.microphone == null) {
        markTestSkipped('this webcam has no microphone');
        return;
      }
      await expectLater(
          camera.startRecording('${out.path}/sound.h264',
              options: const VideoOptions(audio: AudioOptions())),
          throwsA(isA<PicamException>().having((e) => e.errorCode, 'errorCode',
              PicamErrorCode.invalidArgument)));
      await expectLater(
          camera.startRecording('${out.path}/sound.mp4',
              options: const VideoOptions(
                  audio: AudioOptions(device: 'plughw:CARD=none'))),
          throwsA(isA<PicamException>()
              .having((e) => e.errorCode, 'errorCode', PicamErrorCode.io)));
      expect(camera.isRecording, isFalse);
      expect(File('${out.path}/sound.mp4').existsSync(), isFalse);
    });

    test('brightness changes the picture', () async {
      final range = info.controls['Brightness'];
      final min = range?.min, max = range?.max;
      if (min is! num || max is! num || max - min < 0.5) {
        markTestSkipped('no usable brightness control: $range');
        return;
      }
      // the mean of the green channel after the camera had time to react
      Future<double> picture(double brightness) async {
        camera.brightness = brightness;
        var count = 0;
        var mean = 0.0;
        await for (final frame in camera.frames(size: Resolution.vga)) {
          var sum = 0;
          for (var i = 1; i < frame.pixels.length; i += 4 * 101) {
            sum += frame.pixels[i];
          }
          mean = sum / (frame.pixels.length / (4 * 101));
          frame.release();
          if (++count == 25) {
            break;
          }
        }
        return mean;
      }

      final dark = await picture(min + (max - min) * 0.25);
      final bright = await picture(min + (max - min) * 0.75);
      printOnFailure('brightness low $dark, high $bright');
      expect(bright, greaterThan(dark + 5));
      final normal = range?.defaultValue;
      camera.brightness = normal is num ? normal.toDouble() : 0;
    });

    test('controls', () async {
      if (info.supports('Brightness')) {
        camera.brightness = 0;
      }
      expect(
          () => camera.lensPosition = 1,
          throwsA(isA<PicamException>().having(
              (e) => e.errorCode, 'errorCode', PicamErrorCode.unsupported)));
      if (!info.supports('FrameDurationLimits')) {
        expect(
            () => camera.frameRate = 15,
            throwsA(isA<PicamException>().having(
                (e) => e.errorCode, 'errorCode', PicamErrorCode.unsupported)));
      }
      await camera.capturePhoto(size: Resolution.vga);
    });
  });
}
