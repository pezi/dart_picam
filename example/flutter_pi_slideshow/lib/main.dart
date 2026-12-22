// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// A slideshow for flutter-pi that is controlled by hand movements: the small
// camera picture in the lower left corner (dart_picam) is searched for
// motion with OpenCV (dartcv4). Swipe left for the next photo, right for
// the previous one, up to pause or resume the automatic advance. The arrow
// keys and the space bar do the same.
//
// Environment variables:
//   PICAM_DEMO_MIRROR=0       do not mirror the camera picture
//   PICAM_DEMO_ROTATE=180     the camera is mounted upside down
//   PICAM_DEMO_INTERVAL=8     seconds between photos, 0 = no automatic advance
//   PICAM_DEMO_DISTANCE=0.3   how far a swipe has to go, share of the picture
//   PICAM_DEMO_MIN_AREA=0.015 share of the picture that has to move
//   PICAM_DEMO_SHADER=0       simple transition without fragment shader
//   PICAM_DEMO_SHADER_SCALE=0.5  transition at half the resolution, faster
//   PICAM_DEMO_SELFTEST=/path/to/screenshot.png   self test, see the README

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dart_picam/dart_picam.dart';
import 'package:dartcv4/dartcv.dart' as cv;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'camera_corner.dart';
import 'motion_detector.dart';
import 'photos.dart';
import 'slideshow.dart';
import 'swipe_tracker.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SlideshowApp());
}

double _env(String name, double fallback) =>
    double.tryParse(Platform.environment[name] ?? '') ?? fallback;

class SlideshowApp extends StatelessWidget {
  const SlideshowApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'dart_picam slideshow',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
      home: const SlideshowPage(),
    );
  }
}

class SlideshowPage extends StatefulWidget {
  const SlideshowPage({super.key});

  @override
  State<SlideshowPage> createState() => _SlideshowPageState();
}

class _SlideshowPageState extends State<SlideshowPage> {
  final GlobalKey _screenKey = GlobalKey();
  final GlobalKey<SlideshowState> _slideshowKey = GlobalKey();
  final FocusNode _focus = FocusNode();
  final MotionDetector _detector = MotionDetector();
  final SwipeTracker _tracker = SwipeTracker(
    minDistance: _env('PICAM_DEMO_DISTANCE', 0.3),
    minArea: _env('PICAM_DEMO_MIN_AREA', 0.015),
  );
  final Stopwatch _clock = Stopwatch()..start();
  final double _interval = _env('PICAM_DEMO_INTERVAL', 8);

  PiCamera? _camera;
  String? _error;
  Timer? _autoplay;
  Timer? _arrowTimer;
  bool _paused = false;
  int _index = 0;
  Swipe? _arrow;
  List<Offset> _trail = const [];

  // statistics
  double _fps = 0;
  int _liveSwipes = 0;
  String _lastLiveSwipe = '';
  int _detections = 0;
  int _detectMicros = 0;
  bool _liveControl = true;

  @override
  void initState() {
    super.initState();
    _open();
    _restartAutoplay();
  }

  Future<void> _open() async {
    try {
      // After a hot restart the native library may still hold the camera.
      Picam.reset();
      final camera = await PiCamera.openAsync(
        // 0 is the first camera; a USB webcam comes after the Pi camera
        int.tryParse(Platform.environment['PICAM_DEMO_CAMERA'] ?? '') ?? 0,
      );
      final mirror = Platform.environment['PICAM_DEMO_MIRROR'] != '0';
      final rotate = Platform.environment['PICAM_DEMO_ROTATE'] == '180';
      // a mirrored picture moves the way the person in front of it does
      try {
        await camera.flip(horizontal: mirror != rotate, vertical: rotate);
      } catch (_) {
        await camera.dispose();
        rethrow;
      }
      if (!mounted) {
        await camera.dispose();
        return;
      }
      setState(() => _camera = camera);
      final selftest = Platform.environment['PICAM_DEMO_SELFTEST'];
      if (selftest != null && selftest.isNotEmpty) {
        unawaited(_selfTest(camera, selftest));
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
    _autoplay?.cancel();
    _arrowTimer?.cancel();
    _focus.dispose();
    _camera?.dispose();
    _detector.dispose();
    super.dispose();
  }

  void _restartAutoplay() {
    _autoplay?.cancel();
    _autoplay = null;
    if (_paused || _interval <= 0) {
      return;
    }
    _autoplay = Timer.periodic(
      Duration(milliseconds: (_interval * 1000).round()),
      (_) => _slideshowKey.currentState?.next(),
    );
  }

  /// Called by [CameraCorner] for every frame, before the frame is released.
  void _onFrame(CameraFrame frame) {
    final motion = _detector.addFrame(frame);
    _detections++;
    _detectMicros += _detector.lastDuration.inMicroseconds;
    final swipe = _tracker.add(
      _clock.elapsedMicroseconds,
      motion.x,
      motion.y,
      motion.area,
    );
    final trail = [for (final s in _tracker.track) Offset(s.x, s.y)];
    if (trail.isNotEmpty || _trail.isNotEmpty) {
      setState(() => _trail = trail);
    }
    if (swipe != null) {
      _liveSwipes++;
      _lastLiveSwipe =
          '$swipe, ${(motion.area * 100).toStringAsFixed(1)} % of the picture '
          'moving, centre at ${motion.x.toStringAsFixed(2)}, ${motion.y.toStringAsFixed(2)}';
      if (_liveControl) {
        _onSwipe(swipe);
      }
    }
  }

  void _onSwipe(Swipe swipe) {
    final slideshow = _slideshowKey.currentState;
    switch (swipe) {
      case Swipe.left:
        slideshow?.next();
        _restartAutoplay();
      case Swipe.right:
        slideshow?.previous();
        _restartAutoplay();
      case Swipe.up:
        _paused = !_paused;
        _restartAutoplay();
    }
    _arrowTimer?.cancel();
    _arrowTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) {
        setState(() => _arrow = null);
      }
    });
    setState(() => _arrow = swipe);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight) {
      _onSwipe(Swipe.left);
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      _onSwipe(Swipe.right);
    } else if (key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.arrowUp) {
      _onSwipe(Swipe.up);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // ---- self test -----------------------------------------------------------

  Future<void> _screenshot(String path, void Function(String) log) async {
    final boundary =
        _screenKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(png!.buffer.asUint8List());
    log('screenshot $path ${image.width}x${image.height}');
    image.dispose();
  }

  /// Feeds a bright disc that moves from ([x0], [y0]) to ([x1], [y1]) through
  /// the OpenCV motion detector and a swipe tracker, as twelve camera frames
  /// would, and returns the swipe they recognise.
  Swipe? _syntheticSwipe(double x0, double y0, double x1, double y1) {
    final detector = MotionDetector();
    final tracker = SwipeTracker();
    Swipe? result;
    const frames = 12;
    for (var i = 0; i <= frames && result == null; i++) {
      final t = i / frames;
      final grey = cv.Mat.zeros(
        detector.height,
        detector.width,
        cv.MatType.CV_8UC1,
      );
      cv.circle(
        grey,
        cv.Point(
          ((x0 + (x1 - x0) * t) * detector.width).round(),
          ((y0 + (y1 - y0) * t) * detector.height).round(),
        ),
        16,
        cv.Scalar.all(255),
        thickness: cv.FILLED,
      );
      final motion = detector.addGrey(grey);
      result = tracker.add(i * 33333, motion.x, motion.y, motion.area);
    }
    detector.dispose();
    return result;
  }

  /// Exercises the app without a human, see the README.
  Future<void> _selfTest(PiCamera camera, String screenshotPath) async {
    void log(String message) => stdout.writeln('SELFTEST: $message');
    var failed = false;
    void expect(bool condition, String what) {
      if (!condition) {
        failed = true;
        log('ERROR: $what');
      }
    }

    Future<void> wait(int milliseconds) =>
        Future<void>.delayed(Duration(milliseconds: milliseconds));
    String path(String suffix) => screenshotPath.endsWith('.png')
        ? '${screenshotPath.substring(0, screenshotPath.length - 4)}$suffix.png'
        : '$screenshotPath$suffix';

    // frame times of the user interface
    final rasterMicros = <int>[];
    final buildMicros = <int>[];
    void onTimings(List<ui.FrameTiming> timings) {
      for (final timing in timings) {
        rasterMicros.add(timing.rasterDuration.inMicroseconds);
        buildMicros.add(timing.buildDuration.inMicroseconds);
      }
    }

    var frameCount = 0;
    SchedulerBinding.instance.addPersistentFrameCallback((_) => frameCount++);

    String frameTimes() {
      if (rasterMicros.isEmpty) {
        return 'no frames';
      }
      double mean(List<int> v) => v.reduce((a, b) => a + b) / v.length / 1000;
      final worst = rasterMicros.reduce((a, b) => a > b ? a : b) / 1000;
      return '${rasterMicros.length} frames, build ${mean(buildMicros).toStringAsFixed(1)} ms, '
          'raster ${mean(rasterMicros).toStringAsFixed(1)} ms (worst ${worst.toStringAsFixed(1)} ms)';
    }

    try {
      _autoplay?.cancel();
      _liveControl = false;
      final slideshow = _slideshowKey.currentState!;
      log(
        'camera ${camera.info.model} ${camera.info.pixelArraySize}, '
        'OpenCV ${MotionDetector.openCvVersion}, '
        'transition ${slideshow.usesShader ? 'shader' : 'simple'}',
      );

      // 1. the live camera
      await wait(2000);
      SchedulerBinding.instance.addTimingsCallback(onTimings);
      frameCount = 0;
      await wait(3000);
      log(
        'showing one photo: ${(frameCount / 3).toStringAsFixed(1)} fps, '
        '${frameTimes()}',
      );
      rasterMicros.clear();
      buildMicros.clear();
      final each = _detections > 0 ? _detectMicros / _detections / 1000 : 0;
      log(
        'camera picture at ${_fps.toStringAsFixed(1)} fps, motion detection '
        '${each.toStringAsFixed(2)} ms per frame',
      );
      expect(_fps >= 5, 'the camera picture is not running');
      expect(_detections > 0, 'the motion detector is not running');
      await _screenshot(path(''), log);

      // 2. swipes made of synthetic frames, through OpenCV
      final left = _syntheticSwipe(0.85, 0.5, 0.15, 0.5);
      final right = _syntheticSwipe(0.15, 0.5, 0.85, 0.5);
      final up = _syntheticSwipe(0.5, 0.85, 0.5, 0.15);
      final down = _syntheticSwipe(0.5, 0.15, 0.5, 0.85);
      log('synthetic swipes: $left, $right, $up, down: $down');
      expect(left == Swipe.left, 'swipe left not recognised');
      expect(right == Swipe.right, 'swipe right not recognised');
      expect(up == Swipe.up, 'swipe up not recognised');
      expect(down == null, 'a downward movement was taken for a swipe');

      // 3. next photo, with a screenshot in the middle of the transition
      rasterMicros.clear();
      buildMicros.clear();
      final watch = Stopwatch()..start();
      _onSwipe(left!);
      expect(_index == 1, 'swipe left did not show the next photo');
      await wait(450);
      await _screenshot(path('_transition'), log);
      while (slideshow.isChanging) {
        await wait(20);
      }
      final seconds = watch.elapsedMilliseconds / 1000;
      await wait(300);
      log(
        'transition to photo ${_index + 1} in ${seconds.toStringAsFixed(2)} s: '
        '${frameTimes()}',
      );
      rasterMicros.clear();
      buildMicros.clear();
      await _screenshot(path('_next'), log);

      // 4. a transition without screenshot, for the frame times
      watch
        ..reset()
        ..start();
      frameCount = 0;
      _onSwipe(right!);
      expect(_index == 0, 'swipe right did not show the previous photo');
      while (slideshow.isChanging) {
        await wait(20);
      }
      final frames = frameCount;
      final took = watch.elapsedMilliseconds / 1000;
      await wait(300);
      log(
        'transition back in ${took.toStringAsFixed(2)} s, '
        '${(frames / took).toStringAsFixed(1)} fps: ${frameTimes()}',
      );
      SchedulerBinding.instance.removeTimingsCallback(onTimings);

      // 5. pause and resume
      _onSwipe(up!);
      expect(_paused, 'swipe up did not pause');
      await wait(300);
      _onSwipe(up);
      expect(!_paused, 'swipe up did not resume');
      _autoplay?.cancel();

      // 6. nothing may happen in front of a quiet camera
      await wait(1200);
      _liveSwipes = 0;
      await wait(10000);
      log(
        '$_liveSwipes swipe(s) from the live camera in 10 s '
        '(0 expected if nothing moves in front of it), '
        'camera picture at ${_fps.toStringAsFixed(1)} fps',
      );
      if (_liveSwipes > 0) {
        log('last one: $_lastLiveSwipe');
      }
    } catch (e, stack) {
      failed = true;
      log('ERROR: $e\n$stack');
    }
    await camera.dispose();
    log(failed ? 'FAILED' : 'PASSED');
    exit(failed ? 1 : 0);
  }

  // ---- user interface ------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    final photo = photos[_index];
    final shortSide = MediaQuery.sizeOf(context).shortestSide;
    // sizes are chosen for a screen 720 pixels high
    final scale = (shortSide / 720).clamp(0.6, 3.0);
    return RepaintBoundary(
      key: _screenKey,
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              Slideshow(
                key: _slideshowKey,
                useShader: Platform.environment['PICAM_DEMO_SHADER'] != '0',
                shaderScale: _env('PICAM_DEMO_SHADER_SCALE', 1),
                onChanged: (index) => setState(() => _index = index),
              ),
              // the live picture of the camera
              Positioned(
                left: 24 * scale,
                bottom: 24 * scale,
                width: shortSide * 0.26,
                child: _error != null
                    ? Text(_error!, style: const TextStyle(color: Colors.red))
                    : camera == null
                    ? const SizedBox.shrink()
                    : CameraCorner(
                        camera: camera,
                        trail: _trail,
                        swipe: _arrow,
                        onFrame: _onFrame,
                        onFps: (fps) => _fps = fps,
                        onError: (error) => setState(() => _error = '$error'),
                      ),
              ),
              // position in the slideshow
              Positioned(
                left: 0,
                right: 0,
                bottom: 28 * scale,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < photos.length; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        margin: EdgeInsets.symmetric(horizontal: 5 * scale),
                        width: (i == _index ? 26 : 10) * scale,
                        height: 10 * scale,
                        decoration: BoxDecoration(
                          color: i == _index ? Colors.white : Colors.white54,
                          borderRadius: BorderRadius.circular(5 * scale),
                          boxShadow: const [
                            BoxShadow(color: Colors.black45, blurRadius: 6),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              Positioned(
                right: 24 * scale,
                bottom: 24 * scale,
                child: Text(
                  'Photo by ${photo.photographer} on Unsplash',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15 * scale,
                    shadows: const [Shadow(color: Colors.black, blurRadius: 8)],
                  ),
                ),
              ),
              if (_paused)
                Positioned(
                  right: 24 * scale,
                  top: 24 * scale,
                  child: Icon(
                    Icons.pause_circle_outline_rounded,
                    size: 56 * scale,
                    color: Colors.white,
                    shadows: const [
                      Shadow(color: Colors.black, blurRadius: 12),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
