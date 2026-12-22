// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// Face detection for flutter-pi: the live stream of the Raspberry Pi camera
// (dart_picam) with faces found by OpenCV (dartcv4) marked on top.
//
// Self test for a Raspberry Pi without display: start the app with the
// environment variable PICAM_DEMO_SELFTEST=/path/to/screenshot.png. It then
// runs for a few seconds, prints the measured rates, saves a screenshot of
// its own window and exits. With PICAM_DEMO_TEST_IMAGE=/path/to/face.jpg the
// detector is also checked against that image.
//
// PICAM_DEMO_DETECT_WIDTH sets the width of the image the detector works
// on; the default is 320.

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dart_picam/dart_picam.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'camera_view.dart';
import 'face_detector.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FaceDetectionApp());
}

class FaceDetectionApp extends StatelessWidget {
  const FaceDetectionApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'dart_picam face detection',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2E7D32),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const FaceDetectionPage(),
    );
  }
}

class FaceDetectionPage extends StatefulWidget {
  const FaceDetectionPage({super.key});

  @override
  State<FaceDetectionPage> createState() => _FaceDetectionPageState();
}

class _FaceDetectionPageState extends State<FaceDetectionPage> {
  final GlobalKey _screenKey = GlobalKey();
  PiCamera? _camera;
  FaceDetector? _detector;
  String? _error;
  String _openCvVersion = '';

  List<Face> _faces = const [];
  bool _detect = true;
  bool _landmarks = true;
  double _threshold = 0.7;

  // statistics, refreshed once per second
  double _fps = 0;
  double _detectionsPerSecond = 0;
  double _detectMillis = 0;
  int _windowDetections = 0;
  int _windowMicros = 0;
  bool _reportedStartup = false;
  final Stopwatch _window = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      // After a hot restart the native library may still hold the camera.
      Picam.reset();
      // PICAM_DEMO_DETECT_WIDTH=640 finds smaller faces, at a quarter of
      // the detection rate
      final width =
          int.tryParse(Platform.environment['PICAM_DEMO_DETECT_WIDTH'] ?? '') ??
          320;
      final detector = await FaceDetector.load(
        width: width,
        scoreThreshold: _threshold,
      );
      final String version;
      final PiCamera camera;
      try {
        version = FaceDetector.openCvVersion;
        camera = await PiCamera.openAsync(
          // 0 is the first camera; a USB webcam comes after the Pi camera
          int.tryParse(Platform.environment['PICAM_DEMO_CAMERA'] ?? '') ?? 0,
        );
      } catch (_) {
        await detector.dispose();
        rethrow;
      }
      if (!mounted) {
        await camera.dispose();
        await detector.dispose();
        return;
      }
      setState(() {
        _camera = camera;
        _detector = detector;
        _openCvVersion = version;
      });
      final selftest = Platform.environment['PICAM_DEMO_SELFTEST'];
      if (selftest != null && selftest.isNotEmpty) {
        unawaited(_selfTest(camera, detector, selftest));
      }
    } catch (e) {
      debugPrint('start failed: $e');
      if (mounted) {
        setState(() => _error = '$e');
      }
    }
  }

  @override
  void dispose() {
    _camera?.dispose();
    _detector?.dispose();
    super.dispose();
  }

  /// Called by [CameraView] for every frame, before the frame is released.
  void _onFrame(CameraFrame frame) {
    final detector = _detector;
    if (detector == null || !_detect) {
      return;
    }
    // null while the previous detection is still running
    final result = detector.detect(frame);
    if (result == null) {
      return;
    }
    result.then(
      (faces) {
        _windowDetections++;
        _windowMicros += detector.lastDuration.inMicroseconds;
        if (mounted && _detect) {
          setState(() => _faces = faces);
        }
      },
      onError: (Object error) {
        debugPrint('detection failed: $error');
      },
    );
  }

  void _onFps(double fps) {
    final seconds = _window.elapsedMicroseconds / 1e6;
    setState(() {
      _fps = fps;
      _detectionsPerSecond = seconds > 0 ? _windowDetections / seconds : 0;
      _detectMillis = _windowDetections > 0
          ? _windowMicros / _windowDetections / 1000
          : 0;
    });
    if (!_reportedStartup &&
        _windowDetections > 0 &&
        Platform.environment['PICAM_TEXTURE_LOG'] == '1') {
      _reportedStartup = true;
      debugPrint(
        'Preview ${_fps.toStringAsFixed(1)} fps, '
        'OpenCV $_openCvVersion, ${_detectionsPerSecond.toStringAsFixed(1)} detections/s',
      );
    }
    _windowDetections = 0;
    _windowMicros = 0;
    _window
      ..reset()
      ..start();
  }

  /// Exercises the app without a human, see the comment at the top.
  Future<void> _selfTest(
    PiCamera camera,
    FaceDetector detector,
    String screenshotPath,
  ) async {
    void log(String message) => stdout.writeln('SELFTEST: $message');
    var failed = false;
    try {
      log(
        'camera ${camera.info.model} ${camera.info.pixelArraySize}, '
        'OpenCV $_openCvVersion',
      );
      await Future<void>.delayed(const Duration(seconds: 6));
      final size = detector.lastInputSize;
      log(
        'preview at ${_fps.toStringAsFixed(1)} fps, '
        '${_detectionsPerSecond.toStringAsFixed(1)} detections per second '
        'on ${size?.$1}x${size?.$2}, ${_detectMillis.toStringAsFixed(1)} ms each, '
        '${_faces.length} face(s) in view',
      );
      if (_fps < 5) {
        failed = true;
        log('ERROR: the preview is not running');
      }
      if (_detectionsPerSecond < 1) {
        failed = true;
        log('ERROR: the detector is not running');
      }

      final testImage = Platform.environment['PICAM_DEMO_TEST_IMAGE'];
      if (testImage != null && testImage.isNotEmpty) {
        setState(() => _detect = false);
        final faces = await detector.detectFile(testImage);
        log('test image $testImage: ${faces.length} face(s) $faces');
        if (faces.isEmpty) {
          failed = true;
          log('ERROR: no face found in the test image');
        }
        // shows the result on top of the live image in the screenshot
        setState(() => _faces = faces);
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }

      final boundary =
          _screenKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File(screenshotPath).writeAsBytesSync(png!.buffer.asUint8List());
      log('screenshot $screenshotPath ${image.width}x${image.height}');
      image.dispose();

      setState(() => _detect = true);
      await Future<void>.delayed(const Duration(seconds: 3));
      log(
        'preview at ${_fps.toStringAsFixed(1)} fps, '
        '${_detectionsPerSecond.toStringAsFixed(1)} detections per second',
      );
    } catch (e, stack) {
      failed = true;
      log('ERROR: $e\n$stack');
    }
    await camera.dispose();
    await detector.dispose();
    log(failed ? 'FAILED' : 'PASSED');
    exit(failed ? 1 : 0);
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    final Widget body;
    if (_error != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center),
        ),
      );
    } else if (camera == null) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = Row(
        children: [
          Expanded(
            child: ColoredBox(
              color: Colors.black,
              child: CameraView(
                camera: camera,
                faces: _faces,
                showLandmarks: _landmarks,
                onFrame: _detect ? _onFrame : null,
                onFps: _onFps,
                onError: (error) => setState(() => _error = '$error'),
              ),
            ),
          ),
          SizedBox(width: 280, child: _buildPanel(camera)),
        ],
      );
    }
    return RepaintBoundary(
      key: _screenKey,
      child: Scaffold(body: SafeArea(child: body)),
    );
  }

  Widget _buildPanel(PiCamera camera) {
    final theme = Theme.of(context);
    final size = _detector?.lastInputSize;
    Widget stat(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: theme.textTheme.bodyMedium),
          Text(value, style: theme.textTheme.titleMedium),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Face detection', style: theme.textTheme.headlineSmall),
          Text(
            '${camera.info.model ?? 'camera'}  •  OpenCV $_openCvVersion  •  YuNet',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          stat('Faces', _detect ? '${_faces.length}' : '–'),
          stat('Preview', '${_fps.toStringAsFixed(1)} fps'),
          stat(
            'Detections',
            _detect ? '${_detectionsPerSecond.toStringAsFixed(1)} / s' : '–',
          ),
          stat(
            'Time per detection',
            _detect ? '${_detectMillis.toStringAsFixed(1)} ms' : '–',
          ),
          stat('Detector input', size == null ? '–' : '${size.$1}x${size.$2}'),
          const SizedBox(height: 16),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Detect faces'),
            value: _detect,
            onChanged: (value) => setState(() {
              _detect = value;
              _faces = const [];
            }),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Eyes, nose, mouth'),
            value: _landmarks,
            onChanged: (value) => setState(() => _landmarks = value),
          ),
          const SizedBox(height: 8),
          Text(
            'Minimum score ${(_threshold * 100).round()} %',
            style: theme.textTheme.labelMedium,
          ),
          Slider(
            value: _threshold,
            min: 0.3,
            max: 0.95,
            onChanged: (value) {
              _detector?.scoreThreshold = value;
              setState(() => _threshold = value);
            },
          ),
          const Spacer(),
          Text(
            _detect && _faces.isNotEmpty
                ? 'Best score ${(_faces.map((f) => f.score).reduce((a, b) => a > b ? a : b) * 100).round()} %'
                : 'Look into the camera',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
