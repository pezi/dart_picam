// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// Tests against a real camera. Run on the Raspberry Pi:
//   dart test -t hardware --concurrency=1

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

  tearDownAll(Picam.reset);

  group('information', () {
    test('versions', () {
      expect(Picam.libraryVersion, matches(RegExp(r'^\d+\.\d+\.\d+$')));
      expect(Picam.libcameraVersion, isNotEmpty);
      expect(Picam.libraryPath, endsWith('libpicam.so'));
    });

    test('camera list with sensor modes and controls', () {
      expect(Picam.cameraCount, greaterThan(0));
      final cameras = Picam.cameras;
      expect(cameras, hasLength(Picam.cameraCount));
      final camera = cameras.first;
      expect(camera.index, 0);
      expect(camera.model, isNotEmpty);
      expect(camera.pixelArraySize, isNotNull);
      expect(camera.modes, isNotEmpty);
      for (final mode in camera.modes!) {
        expect(mode.bitDepth, greaterThanOrEqualTo(8));
        expect(mode.maxFps, greaterThan(1));
      }
      expect(camera.supports('Brightness'), isTrue);
      expect(camera.supports('ExposureTime'), isTrue);
    });

    test('listCameras matches cameras', () async {
      final sync = Picam.cameras;
      final async = await Picam.listCameras();
      expect(async.map((c) => c.id), sync.map((c) => c.id));
      expect(async.first.modes!.length, sync.first.modes!.length);
    });

    test('opening an unknown camera fails', () {
      expect(
          () => PiCamera.open(99),
          throwsA(isA<PicamException>().having(
              (e) => e.errorCode, 'errorCode', PicamErrorCode.noCamera)));
    });

    test('a camera from before Picam.reset() cannot touch a later one',
        () async {
      final old = PiCamera.open();
      Picam.reset();
      final camera = PiCamera.open();
      try {
        // the handle of `old` is gone and must not stand for the new camera
        await expectLater(old.dispose(), throwsA(isA<PicamException>()));
        final data = await camera.capturePhoto(size: Resolution.vga);
        expect(jpegSize(data), Resolution.vga);
      } finally {
        await camera.dispose();
      }
    });
  });

  group('camera', () {
    late PiCamera camera;

    setUp(() => camera = PiCamera.open());
    tearDown(() => camera.dispose());

    test('a camera cannot be opened twice', () {
      expect(
          () => PiCamera.open(),
          throwsA(isA<PicamException>()
              .having((e) => e.errorCode, 'errorCode', PicamErrorCode.busy)));
    });

    test('photo at full resolution', () async {
      final path = '${out.path}/full.jpg';
      expect(await camera.takePhoto(path), path);
      final size = jpegSize(File(path).readAsBytesSync());
      expect(size, camera.info.pixelArraySize);
      expect(camera.isRunning, isFalse);
      expect(camera.metadata, isNotNull);
      expect(camera.metadata!.exposureTime, greaterThan(Duration.zero));
    });

    test('photo with a smaller size, in memory', () async {
      final data = await camera.capturePhoto(
          size: const Resolution(1296, 972), quality: 80);
      expect(jpegSize(data), const Resolution(1296, 972));
      expect(data.length, greaterThan(10000));
    });

    test('manual exposure is applied and reopening restores auto exposure',
        () async {
      camera.exposureTime = const Duration(milliseconds: 5);
      camera.analogueGain = 2;
      await camera.capturePhoto(size: Resolution.vga);
      final metadata = camera.metadata!;
      expect(metadata.exposureTime.inMicroseconds, closeTo(5000, 500));
      expect(metadata.analogueGain, closeTo(2, 0.3));
      // Reopen in the same process, without resetting the camera manager.
      await camera.dispose();
      camera = PiCamera.open();
      await camera.capturePhoto(size: Resolution.vga);
      expect(camera.metadata!.autoExposureState,
          anyOf(AutoExposureState.searching, AutoExposureState.converged));
    });

    test('automatic white balance replaces manual gains, also after a restart',
        () async {
      bool manual() {
        final m = camera.metadata!;
        return (m.colourGainRed - 3.5).abs() < 0.05 &&
            (m.colourGainBlue - 1.1).abs() < 0.05;
      }

      camera.setColourGains(3.5, 1.1);
      await camera.capturePhoto(size: Resolution.vga);
      expect(manual(), isTrue, reason: 'the gains are applied');
      await camera.capturePhoto(size: Resolution.vga);
      expect(manual(), isTrue, reason: 'the gains survive a restart');
      camera.whiteBalance = WhiteBalance.auto;
      await camera.capturePhoto(size: Resolution.vga);
      expect(manual(), isFalse, reason: 'automatic again');
      // both before a frame could take the first of them
      camera.setColourGains(3.5, 1.1);
      camera.whiteBalance = WhiteBalance.auto;
      await camera.capturePhoto(size: Resolution.vga);
      expect(manual(), isFalse);
      camera.setColourGains(3.5, 1.1);
      await camera.capturePhoto(size: Resolution.vga);
      expect(manual(), isTrue);
      await camera.dispose();
      camera = PiCamera.open();
      await camera.capturePhoto(size: Resolution.vga);
      expect(manual(), isFalse, reason: 'a new session starts automatic');
    });

    test('a photo waits for a long exposure', () async {
      final range = camera.info.controls['ExposureTime']!;
      final longest = Duration(microseconds: (range.max! as num).toInt());
      const wanted = Duration(seconds: 5);
      final exposure = longest < wanted ? longest : wanted;
      camera.exposureTime = exposure;
      camera.analogueGain = 1;
      await camera.capturePhoto();
      // the mode with all pixels can end earlier than the range says: the
      // OV5647 at 3.1 of 4.6 seconds
      expect(camera.metadata!.exposureTime.inMilliseconds,
          inInclusiveRange(2900, exposure.inMilliseconds * 1.05));
      final files = await camera.captureSequence('${out.path}/long.jpg',
          count: 1, size: Resolution.vga);
      expect(files, hasLength(1));
    });

    test('the state getters do not wait for a photo', () async {
      final photo = camera.takePhoto('${out.path}/state.jpg');
      var done = false;
      final finished = photo.whenComplete(() => done = true);
      var longest = Duration.zero;
      while (!done) {
        final watch = Stopwatch()..start();
        expect(camera.isRecording, isFalse);
        expect(camera.isRunning, isFalse);
        if (watch.elapsed > longest) {
          longest = watch.elapsed;
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await finished;
      expect(longest, lessThan(const Duration(milliseconds: 100)));
    });

    test('a refused configuration leaves the camera as it was', () async {
      // the preview must not be larger than the video
      const refused = CameraConfig(
          useCase: CameraUseCase.video,
          size: Resolution.vga,
          previewSize: Resolution.hd,
          hflip: true);
      final fails = throwsA(isA<PicamException>()
          .having((e) => e.errorCode, 'errorCode', PicamErrorCode.config));
      await expectLater(camera.configure(refused), fails);
      expect(camera.activeConfig, isNull);
      await camera.start();
      expect(camera.activeConfig!.hflip, isFalse);

      var count = 0;
      final subscription = camera.frames().listen((frame) {
        count++;
        frame.release();
      });
      await expectLater(camera.configure(refused), fails);
      expect(camera.isRunning, isTrue);
      expect(camera.activeConfig!.useCase, CameraUseCase.preview);
      expect(camera.activeConfig!.size, Resolution.vga);
      count = 0;
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(count, greaterThan(10), reason: 'the preview goes on');
      await subscription.cancel();
    });

    test('unsupported control and disposed camera', () async {
      if (!camera.info.hasAutofocus) {
        expect(
            () => camera.lensPosition = 1,
            throwsA(isA<PicamException>().having(
                (e) => e.errorCode, 'errorCode', PicamErrorCode.unsupported)));
      }
      final other = camera;
      await other.dispose();
      expect(() => other.brightness = 0.1, throwsA(isA<PicamException>()));
      expect(other.isRunning, isFalse);
      camera = PiCamera.open();
    });

    test('frame stream delivers RGBA frames at about 30 fps', () async {
      final watch = Stopwatch();
      var count = 0;
      var colours = 0;
      var opaque = false;
      final done = Completer<void>();
      final subscription = camera.frames(size: Resolution.vga).listen((frame) {
        if (count == 0) {
          watch.start();
          expect(frame.width, 640);
          expect(frame.height, 480);
          expect(frame.stride, 640 * 4);
          expect(frame.pointer.address, isNot(0));
          expect(frame.pixels.length, 640 * 480 * 4);
        }
        count++;
        if (count == 60) {
          watch.stop();
          // a real image, even in a dark room: not one constant colour
          final pixels = frame.pixels;
          final seen = <int>{};
          opaque = true;
          for (var i = 0; i < pixels.length; i += 4) {
            seen.add(pixels[i] << 16 | pixels[i + 1] << 8 | pixels[i + 2]);
            opaque = opaque && pixels[i + 3] == 255;
          }
          colours = seen.length;
        }
        frame.release();
        expect(frame.isReleased, isTrue);
        expect(() => frame.pixels, throwsStateError);
        expect(() => frame.pointer, throwsStateError);
        if (count == 60 && !done.isCompleted) {
          done.complete();
        }
      }, onError: done.completeError);
      await done.future.timeout(const Duration(seconds: 15));
      expect(camera.isRunning, isTrue);
      expect(camera.activeConfig!.previewSize, Resolution.vga);
      // cancelling the only user stops the camera
      await subscription.cancel();
      expect(camera.isRunning, isFalse);
      expect(opaque, isTrue);
      expect(colours, greaterThan(8));
      final fps = 59 * 1000 / watch.elapsedMilliseconds;
      expect(fps, inInclusiveRange(27, 33));
    });

    test('photo while the stream is running, stream continues', () async {
      var count = 0;
      final subscription = camera.frames().listen((frame) {
        count++;
        frame.release();
      });
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(count, greaterThan(5));
      final data = await camera.capturePhoto();
      expect(jpegSize(data), camera.info.pixelArraySize);
      final before = count;
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(count, greaterThan(before + 5));
      await subscription.cancel();
    });

    test('H.264 recording', () async {
      final path = '${out.path}/video.h264';
      final stats =
          await camera.recordVideo(path, duration: const Duration(seconds: 3));
      expect(stats.path, path);
      expect(stats.frames, inInclusiveRange(70, 100));
      expect(stats.dropped, lessThan(5));
      final data = File(path).readAsBytesSync();
      final types = nalTypes(data);
      expect(types.first, 7, reason: 'the stream starts with an SPS');
      expect(types, contains(8));
      expect(h264FrameCount(data, idrOnly: true), greaterThanOrEqualTo(3),
          reason: 'one key frame per second');
      // pictures, not slices: the software encoder writes several per picture
      expect(h264FrameCount(data), inInclusiveRange(70, 100));
      expect(camera.isRecording, isFalse);
      expect(camera.isRunning, isFalse);
    });

    test('MP4 recording with the software encoder', () async {
      if (!camera.info.hasSoftwareH264Encoder) {
        markTestSkipped('libpicam.so was built without OpenH264');
        return;
      }
      final path = '${out.path}/video_software.mp4';
      final stats = await camera.recordVideo(path,
          duration: const Duration(seconds: 3),
          size: Resolution.vga,
          options: const VideoOptions(encoder: VideoEncoder.software));
      expect(stats.encoder, VideoEncoder.software);
      expect(stats.frames, inInclusiveRange(70, 100));
      expect(stats.dropped, lessThan(5));
      final data = File(path).readAsBytesSync();
      final root = parseMp4(data);
      expect(root.children.map((b) => b.type), ['ftyp', 'mdat', 'moov']);
      for (final box in ['avc1', 'avcC', 'stts', 'stss', 'stsz', 'co64']) {
        expect(root.find(box), isNotNull, reason: 'box $box');
      }
      expect(mp4SampleCount(data), stats.frames);
    });

    test('raw H.264 stream of the software encoder', () async {
      if (!camera.info.hasSoftwareH264Encoder) {
        markTestSkipped('libpicam.so was built without OpenH264');
        return;
      }
      final path = '${out.path}/video_software.h264';
      final stats = await camera.recordVideo(path,
          duration: const Duration(seconds: 3),
          size: Resolution.vga,
          options: const VideoOptions(encoder: VideoEncoder.software));
      expect(stats.encoder, VideoEncoder.software);
      final data = File(path).readAsBytesSync();
      final types = nalTypes(data);
      expect(types.first, 7, reason: 'the stream starts with an SPS');
      expect(types, contains(8));
      expect(types.where((t) => t == 5), isNotEmpty);
      expect(types.where((t) => t == 1), isNotEmpty);
      expect(h264FrameCount(data), stats.frames);
    });

    test('the hardware encoder is used when there is one', () async {
      if (!camera.info.hasHardwareH264Encoder) {
        markTestSkipped('no hardware encoder on this system');
        return;
      }
      final stats = await camera.recordVideo('${out.path}/video_auto.mp4',
          duration: const Duration(seconds: 1));
      expect(stats.encoder, VideoEncoder.hardware);
    });

    test('MP4 recording with preview frames', () async {
      final path = '${out.path}/video.mp4';
      var previewFrames = 0;
      final subscription = camera.frames(size: Resolution.vga).listen((frame) {
        previewFrames++;
        frame.release();
      });
      await camera.startRecording(path, size: Resolution.hd);
      expect(camera.isRecording, isTrue);
      expect(camera.activeConfig!.size, Resolution.hd);
      expect(camera.activeConfig!.previewSize, isNotNull);
      await expectLater(
          camera.takePhoto('${out.path}/busy.jpg', size: Resolution.vga),
          throwsA(isA<PicamException>()));
      previewFrames = 0;
      await Future<void>.delayed(const Duration(seconds: 3));
      final stats = await camera.stopRecording();
      expect(previewFrames, greaterThan(60));
      await subscription.cancel();

      expect(stats.frames, inInclusiveRange(70, 100));
      final data = File(path).readAsBytesSync();
      final root = parseMp4(data);
      expect(root.children.map((b) => b.type), ['ftyp', 'mdat', 'moov']);
      for (final box in ['avc1', 'avcC', 'stts', 'stss', 'stsz', 'co64']) {
        expect(root.find(box), isNotNull, reason: 'box $box');
      }
      expect(mp4SampleCount(data), inInclusiveRange(70, 100));
    });

    test('a write failure reaches errors without a frame listener', () async {
      final error = camera.errors.first;
      // a device that takes no data: writing the video fails
      await camera.startRecording('/dev/full');
      final e = await error.timeout(const Duration(seconds: 10));
      expect(e.errorCode, PicamErrorCode.io);
      await expectLater(
          camera.stopRecording(),
          throwsA(isA<PicamException>()
              .having((e) => e.errorCode, 'errorCode', PicamErrorCode.io)));
      expect(camera.isRecording, isFalse);
    });

    test('dispose reports a recording that could not be finished', () async {
      await camera.startRecording('/dev/full');
      await Future<void>.delayed(const Duration(seconds: 1));
      await expectLater(
          camera.dispose(),
          throwsA(isA<PicamException>()
              .having((e) => e.errorCode, 'errorCode', PicamErrorCode.io)));
      expect(camera.isDisposed, isTrue);
      // released all the same
      camera = PiCamera.open();
    });

    test('recordVideo stops only its own recording', () async {
      final first = camera.recordVideo('${out.path}/first.mp4',
          duration: const Duration(seconds: 3));
      final firstFails = expectLater(
          first,
          throwsA(isA<PicamException>()
              .having((e) => e.errorCode, 'errorCode', PicamErrorCode.state)));
      while (!camera.isRecording) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await Future<void>.delayed(const Duration(seconds: 1));
      final early = await camera.stopRecording();
      expect(early.path, '${out.path}/first.mp4');
      await camera.startRecording('${out.path}/second.mp4');
      // the three seconds of the first recording end during the second
      await firstFails;
      expect(camera.isRecording, isTrue, reason: 'the second one goes on');
      await Future<void>.delayed(const Duration(seconds: 1));
      final second = await camera.stopRecording();
      expect(second.path, '${out.path}/second.mp4');
      expect(second.frames, greaterThan(40));
    });

    test('startRecording keeps the sensor mode and buffers of configure()',
        () async {
      // the mode with the most pixels: on most sensors too slow for 30 fps,
      // which shows in the video
      final mode = camera.info.modes!.reduce((a, b) =>
          a.size.width * a.size.height >= b.size.width * b.size.height ? a : b);
      final selection = SensorModeSelection(mode.size, bitDepth: mode.bitDepth);
      await camera.configure(CameraConfig(
          useCase: CameraUseCase.video,
          size: Resolution.hd,
          sensorMode: selection,
          bufferCount: 8));
      final stats = await camera.recordVideo('${out.path}/sensor_mode.mp4',
          duration: const Duration(seconds: 3));
      final active = camera.activeConfig!;
      expect(active.sensorMode!.size, mode.size);
      expect(active.bufferCount, 8);
      final maxFps = mode.maxFps;
      if (maxFps != null && maxFps < 25) {
        expect(stats.frames, lessThan(maxFps * 3 + 8),
            reason: 'the sensor mode limits the frame rate');
      }
    });

    test('frames(fps:) respects the frameRate override', () async {
      await camera.start();
      camera.frameRate = 15;
      // Both a new rate and the configured rate conflict with the override.
      for (final fps in [10.0, 30.0]) {
        await expectLater(
            camera.frames(fps: fps).first,
            throwsA(isA<PicamException>()
                .having((e) => e.errorCode, 'errorCode', PicamErrorCode.busy)));
      }
      expect(camera.isRunning, isTrue);
      expect(camera.frameRate, 15);
      (await camera.frames(fps: 15).first).release();
      expect(camera.activeConfig!.fps, 30);
      camera.frameRate = null;
      (await camera.frames(fps: 10).first).release();
      expect(camera.activeConfig!.fps, 10);
    });

    test('frames(fps:) changes the frame rate of a running camera', () async {
      await camera.start();
      expect(camera.activeConfig!.fps, 30);
      var count = 0;
      final subscription = camera.frames(fps: 10).listen((frame) {
        count++;
        frame.release();
      });
      // the camera restarts with the new rate
      await Future<void>.delayed(const Duration(seconds: 1));
      count = 0;
      await Future<void>.delayed(const Duration(seconds: 3));
      expect(count, inInclusiveRange(25, 35));
      expect(camera.activeConfig!.fps, 10);
      expect(camera.activeConfig!.previewSize, Resolution.vga);
      await subscription.cancel();
      expect(camera.isRunning, isTrue, reason: 'start() was called');
      await camera.stop();
    });

    test('photo sequence', () async {
      final files = await camera.captureSequence('${out.path}/seq.jpg',
          count: 3,
          interval: const Duration(milliseconds: 500),
          size: Resolution.hd);
      expect(files, [
        '${out.path}/seq-0001.jpg',
        '${out.path}/seq-0002.jpg',
        '${out.path}/seq-0003.jpg',
      ]);
      for (final file in files) {
        expect(jpegSize(File(file).readAsBytesSync()), Resolution.hd);
      }
    });

    test('repeated start and stop', () async {
      for (var i = 0; i < 10; i++) {
        await camera.start();
        expect(camera.isRunning, isTrue);
        await camera.stop();
        expect(camera.isRunning, isFalse);
      }
    });
  });
}
