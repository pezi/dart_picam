// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'package:dart_picam/dart_picam.dart';
import 'package:dart_picam/src/library.dart';
import 'package:test/test.dart';

List<String> _candidates({
  String? customPath,
  Map<String, String> environment = const {},
  String resolvedExecutable = '/opt/dart-sdk/bin/dart',
  List<String> commandLine = const ['dart', 'run', 'example/camera_info.dart'],
  String workingDirectory = '/home/pi/project',
  String? scriptPath,
  String? packageLibDirectory,
}) =>
    libraryCandidates(
      customPath: customPath,
      environment: environment,
      resolvedExecutable: resolvedExecutable,
      commandLine: commandLine,
      workingDirectory: workingDirectory,
      scriptPath: scriptPath,
      packageLibDirectory: packageLibDirectory,
    );

void main() {
  group('libraryCandidates', () {
    test('a custom path is the only candidate', () {
      expect(
          _candidates(
              customPath: '/x/libpicam.so',
              environment: {'PICAM_LIBRARY': '/y/libpicam.so'}),
          ['/x/libpicam.so']);
    });

    test('PICAM_LIBRARY is the only candidate', () {
      expect(_candidates(environment: {'PICAM_LIBRARY': '/y/libpicam.so'}),
          ['/y/libpicam.so']);
    });

    test('an empty PICAM_LIBRARY is ignored', () {
      expect(
          _candidates(environment: {'PICAM_LIBRARY': ''}), isNot(contains('')));
    });

    test('flutter-pi bundle built with flutterpi_tool: next to the executable',
        () {
      final candidates = _candidates(
        resolvedExecutable: '/home/pi/app/flutter-pi',
        commandLine: ['./flutter-pi', '--release', '.'],
        workingDirectory: '/home/pi/app',
      );
      expect(candidates.first, '/home/pi/app/libpicam.so');
    });

    test('flutter-pi with the bundle directory as argument, options skipped',
        () {
      final candidates = _candidates(
        resolvedExecutable: '/usr/local/bin/flutter-pi',
        commandLine: [
          'flutter-pi',
          '--release',
          '--dummy-display',
          '--dummy-display-size',
          '1280,720',
          '/home/pi/app'
        ],
        workingDirectory: '/home/pi',
      );
      expect(candidates, contains('/home/pi/app/libpicam.so'));
      expect(candidates.where((c) => c.contains('--')), isEmpty);
    });

    test('relative bundle directory is resolved against the working directory',
        () {
      final candidates = _candidates(
        resolvedExecutable: '/usr/local/bin/flutter-pi',
        commandLine: ['flutter-pi', '--release', 'app'],
        workingDirectory: '/home/pi',
      );
      expect(candidates, contains('/home/pi/app/libpicam.so'));
    });

    test('command line arguments are ignored for other executables', () {
      final candidates = _candidates(
        commandLine: ['dart', 'run', 'example/camera_info.dart'],
        workingDirectory: '/home/pi/project',
      );
      expect(candidates.where((c) => c.contains('camera_info.dart')), isEmpty);
    });

    test('package directory after build_native', () {
      final candidates = _candidates(
          packageLibDirectory:
              '/home/pi/.pub-cache/hosted/pub.dev/dart_picam-0.1.0/lib');
      expect(
          candidates,
          contains(
              '/home/pi/.pub-cache/hosted/pub.dev/dart_picam-0.1.0/native/build/libpicam.so'));
    });

    test('script inside a checkout finds native/build', () {
      final candidates = _candidates(
          scriptPath: '/home/pi/dart_picam/example/camera_info.dart');
      expect(
          candidates, contains('/home/pi/dart_picam/native/build/libpicam.so'));
    });

    test('working directory comes last and there are no duplicates', () {
      final candidates = _candidates(
        workingDirectory: '/home/pi/dart_picam',
        scriptPath: '/home/pi/dart_picam/example/camera_info.dart',
      );
      expect(candidates.toSet().length, candidates.length);
      expect(candidates, contains('/home/pi/dart_picam/libpicam.so'));
    });
  });

  group('PicamErrorCode', () {
    test('maps native codes', () {
      expect(PicamErrorCode.fromValue(-3), PicamErrorCode.busy);
      expect(PicamErrorCode.fromValue(-7), PicamErrorCode.timeout);
      expect(PicamErrorCode.fromValue(-12), PicamErrorCode.again);
      expect(PicamErrorCode.fromValue(-55), PicamErrorCode.unknown);
    });

    test('exception text', () {
      expect(PicamException(PicamErrorCode.busy, 'in use').toString(),
          'PicamException(busy): in use');
    });
  });

  group('helpers', () {
    test('numberedPath', () {
      expect(PiCamera.numberedPath('shot.jpg', 7), 'shot-0007.jpg');
      expect(PiCamera.numberedPath('/tmp/a.b/shot.jpeg', 12),
          '/tmp/a.b/shot-0012.jpeg');
      expect(PiCamera.numberedPath('shot', 1), 'shot-0001');
    });

    test('Resolution', () {
      expect(const Resolution(640, 480), Resolution.vga);
      expect(Resolution.hd.toString(), '1280x720');
      expect(Resolution.fullHd.aspectRatio, closeTo(16 / 9, 1e-9));
      expect(Resolution.vga.hashCode, const Resolution(640, 480).hashCode);
      expect(Resolution.vga == Resolution.hd, isFalse);
    });

    test('RecordingStats fps', () {
      const stats = RecordingStats(
          path: 'v.mp4',
          frames: 91,
          bytes: 1000,
          dropped: 0,
          duration: Duration(seconds: 3));
      expect(stats.fps, closeTo(30, 1e-9));
    });

    test('RecordingStats.toString names the encoder and the sound', () {
      const plain = RecordingStats(
          path: 'v.mp4',
          frames: 30,
          bytes: 1000,
          dropped: 0,
          duration: Duration(seconds: 1));
      expect(plain.toString(),
          'RecordingStats(v.mp4, 30 frames, 1000 bytes, 0 dropped, 1.00 s, hardware encoder)');
      const sound = RecordingStats(
          path: 'v.mp4',
          frames: 30,
          bytes: 1000,
          dropped: 0,
          duration: Duration(seconds: 1),
          audioDuration: Duration(milliseconds: 1020),
          encoder: VideoEncoder.software);
      expect(sound.toString(), endsWith('software encoder, sound 1.02 s)'));
    });

    test('PicamErrorCode.audio matches PICAM_ERR_AUDIO', () {
      expect(PicamErrorCode.audio.value, -13);
      expect(PicamErrorCode.fromValue(-13), PicamErrorCode.audio);
    });

    test('RecordingStats without sound', () {
      const stats = RecordingStats(
          path: 'v.mp4',
          frames: 1,
          bytes: 1,
          dropped: 0,
          duration: Duration.zero);
      expect(stats.audioDuration, Duration.zero);
      expect(stats.audioGaps, 0);
    });

    test('Microphone.fromJson', () {
      final usb = Microphone.fromJson(const {
        'device': 'plughw:CARD=HD3000,DEV=0',
        'card': 'HD3000',
        'name': 'Microsoft LifeCam HD-3000',
        'usbId': '045e:0779',
        'usbPort': '1.1',
      });
      expect(usb.device, 'plughw:CARD=HD3000,DEV=0');
      expect(usb.usbId, '045e:0779');
      expect(usb.usbPort, '1.1');
      expect(usb.toString(),
          'Microsoft LifeCam HD-3000 (plughw:CARD=HD3000,DEV=0)');
      final other = Microphone.fromJson(const {
        'device': 'plughw:CARD=Device,DEV=0',
        'card': 'Device',
        'name': 'Sound card',
        'usbId': null,
        'usbPort': null,
      });
      expect(other.usbId, isNull);
    });

    test('VideoEncoder matches PICAM_ENCODER_*', () {
      expect(VideoEncoder.auto.index, 0);
      expect(VideoEncoder.hardware.index, 1);
      expect(VideoEncoder.software.index, 2);
      expect(const VideoOptions().encoder, VideoEncoder.auto);
    });

    test('VideoOptions records no sound by default', () {
      expect(const VideoOptions().audio, isNull);
      const options = VideoOptions(audio: AudioOptions());
      expect(options.audio!.device, isNull);
      expect(options.audio!.stereo, isFalse);
    });

    test('CameraConfig constructors', () {
      const video = CameraConfig.video(previewSize: Resolution.vga);
      expect(video.useCase, CameraUseCase.video);
      expect(video.size, Resolution.hd);
      expect(video.previewSize, Resolution.vga);
      expect(const CameraConfig.still().size, isNull);
      expect(video.copyWith(hflip: true).hflip, isTrue);
      expect(video.copyWith(hflip: true).previewSize, Resolution.vga);
    });
  });
}
