// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// A time-lapse studio: choose how often a photo is taken and how many,
// watch them come in, and get them as a film.
//
// Settings (environment variables):
//   PICAM_DEMO_PHOTO_SIZE=1920x1080   size of the photos and the film
//   PICAM_DEMO_FRAMES=6               an extra choice for the number of photos
//   PICAM_DEMO_ROTATE=180             camera mounted upside down
//   PICAM_DEMO_DIR=...                where the films are saved (~/timelapse)
//   PICAM_DEMO_SELFTEST=/path/to/screenshot.png   self test, see the README

import 'dart:async';
import 'dart:io';

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

import 'self_test.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    DemoApp(
      title: 'dart_picam time-lapse',
      builder: (camera) => TimelapsePage(camera: camera),
    ),
  );
}

enum Stage { setup, running, done }

class TimelapsePage extends StatefulWidget {
  const TimelapsePage({super.key, required this.camera});

  final PiCamera camera;

  @override
  State<TimelapsePage> createState() => TimelapsePageState();
}

class TimelapsePageState extends State<TimelapsePage> {
  final GlobalKey screenKey = GlobalKey();
  final GlobalKey<FramePlayerState> playerKey = GlobalKey();

  static Resolution _photoSize() {
    final m = RegExp(r'^(\d+)x(\d+)$').firstMatch(demoEnv('PHOTO_SIZE') ?? '');
    return m == null
        ? const Resolution(1920, 1080)
        : Resolution(int.parse(m.group(1)!), int.parse(m.group(2)!));
  }

  final Resolution photoSize = _photoSize();
  late final LivePicture picture = LivePicture(
    widget.camera,
    // the live picture has the shape of the photos
    Resolution(640, (640 * photoSize.height / photoSize.width / 2).round() * 2),
  );

  static const List<int> intervals = [1, 2, 5, 10, 30, 60];
  late final List<int> counts = [
    if (demoEnv('FRAMES') != null) demoInt('FRAMES', 6, min: 2, max: 100000),
    30,
    60,
    120,
    300,
    600,
  ];
  static const List<int> rates = [12, 24, 30];

  Stage stage = Stage.setup;
  int interval = 2;
  late int count = counts.first;
  int fps = 24;

  /// The photos of the current film, in order.
  List<String> frames = [];

  /// When each photo was finished, in milliseconds since the start.
  List<int> shotMillis = [];

  /// How long the camera needed for each photo.
  List<int> captureMillis = [];
  String? filmPath;
  String? message;
  bool _stop = false;

  /// Ends the wait for the next photo.
  Completer<void>? _wake;
  bool exporting = false;
  final Stopwatch _clock = Stopwatch();
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    picture.onError = (e) => setState(() => message = 'Camera: $e');
    picture.start();
    SelfTest.start(screenKey, widget.camera, (t) => runSelfTest(t, this));
  }

  @override
  void dispose() {
    stop();
    _ticker?.cancel();
    picture.dispose();
    super.dispose();
  }

  Duration get filmLength => Duration(milliseconds: count * 1000 ~/ fps);
  Duration get recordingLength => Duration(seconds: (count - 1) * interval);

  /// So many failed photos in a row end the recording.
  static const maxFailures = 3;

  /// Takes the photos, one every [interval] seconds, then makes the film.
  Future<void> start() async {
    if (stage != Stage.setup) {
      return;
    }
    final directory = '${demoDirectory('timelapse')}/${timeStamp()}';
    final taken = <String>[];
    final shots = <int>[];
    final captures = <int>[];
    _stop = false;
    setState(() {
      stage = Stage.running;
      frames = taken;
      shotMillis = shots;
      captureMillis = captures;
      message = null;
      filmPath = null;
    });
    // once a second for the time that is left
    _ticker = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() {}),
    );
    _clock
      ..reset()
      ..start();
    var failures = 0; // in a row
    try {
      Directory(directory).createSync(recursive: true);
      for (var i = 0; i < count && !_stop; i++) {
        // by the clock, not by pauses: a slow photo does not shift the rest
        final wait = i * interval * 1000 - _clock.elapsedMilliseconds;
        if (wait > 0) {
          // until the next photo is due, or stop() ends the wait
          final wake = _wake = Completer<void>();
          final timer = Timer(Duration(milliseconds: wait), () {
            if (!wake.isCompleted) {
              wake.complete();
            }
          });
          await wake.future;
          timer.cancel();
          _wake = null;
          if (_stop || !mounted) {
            break;
          }
        }
        final began = _clock.elapsedMilliseconds;
        final path = PiCamera.numberedPath('$directory/frame.jpg', i + 1);
        try {
          await widget.camera.takePhoto(path, size: photoSize);
        } catch (e) {
          // one lost photo does not end a recording of hours
          if (++failures >= maxFailures) {
            rethrow;
          }
          message = 'Photo ${i + 1} failed: $e';
          stdout.writeln(message);
          continue;
        }
        failures = 0;
        captures.add(_clock.elapsedMilliseconds - began);
        shots.add(_clock.elapsedMilliseconds);
        taken.add(path);
        if (mounted) {
          setState(() {});
        }
      }
    } catch (e) {
      message = 'A photo failed: $e';
      stdout.writeln(message);
    }
    _ticker?.cancel();
    _clock.stop();
    if (!mounted) {
      return;
    }
    if (taken.isEmpty) {
      setState(() => stage = Stage.setup);
      return;
    }
    await _export('$directory/timelapse.avi');
    if (mounted) {
      setState(() => stage = Stage.done);
    }
  }

  /// Ends the recording: after the photo that is being taken, or at once
  /// when the next one is only waited for.
  void stop() {
    _stop = true;
    final wake = _wake;
    if (wake != null && !wake.isCompleted) {
      wake.complete();
    }
  }

  Future<void> _export(String path) async {
    setState(() => exporting = true);
    try {
      final count = await exportAvi(frames, path, fps.toDouble());
      filmPath = path;
      if (count < frames.length) {
        message =
            'The film ends after $count of ${frames.length} photos: '
            'a file can be 2 GB at most.';
        stdout.writeln(message);
      }
    } catch (e) {
      message = 'The film could not be written: $e';
      stdout.writeln(message);
    }
    if (mounted) {
      setState(() => exporting = false);
    }
  }

  /// Another speed for the finished film.
  Future<void> setFps(int value) async {
    setState(() => fps = value);
    final path = filmPath;
    if (stage == Stage.done && path != null && !exporting) {
      await _export(path);
    }
  }

  void restart() => setState(() {
    stage = Stage.setup;
    frames = [];
    message = null;
  });

  // ---- user interface ------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    return Scaffold(
      body: RepaintBoundary(
        key: screenKey,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (stage == Stage.done)
              FramePlayer(key: playerKey, frames: frames, fps: fps.toDouble())
            else
              LiveView(picture: picture),
            Positioned(
              left: 20 * u,
              right: 20 * u,
              bottom: 20 * u,
              child: switch (stage) {
                Stage.setup => _setup(u),
                Stage.running => _running(u),
                Stage.done => _done(u),
              },
            ),
            if (message != null)
              Positioned(
                top: 20 * u,
                left: 20 * u,
                child: DemoPanel(
                  child: DemoText(message!, color: DemoColors.accent2),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _row(double u, String name, Widget choice) => Padding(
    padding: EdgeInsets.only(bottom: 10 * u),
    child: Row(
      children: [
        SizedBox(
          width: 175 * u,
          child: DemoText(name, size: 22, color: DemoColors.dim),
        ),
        Expanded(child: choice),
      ],
    ),
  );

  Widget _rateChoice() => DemoChoice<int>(
    keyPrefix: 'fps',
    values: rates,
    selected: fps,
    height: 56,
    enabled: !exporting,
    label: (v) => '$v fps',
    onSelected: setFps,
  );

  Widget _setup(double u) => DemoPanel(
    padding: 18,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _row(
                u,
                'A photo every',
                DemoChoice<int>(
                  keyPrefix: 'interval',
                  values: intervals,
                  selected: interval,
                  height: 56,
                  label: (v) => v < 60 ? '$v s' : '${v ~/ 60} min',
                  onSelected: (v) => setState(() => interval = v),
                ),
              ),
              _row(
                u,
                'Photos',
                DemoChoice<int>(
                  keyPrefix: 'frames',
                  values: counts,
                  selected: count,
                  height: 56,
                  onSelected: (v) => setState(() => count = v),
                ),
              ),
              _row(u, 'Film speed', _rateChoice()),
            ],
          ),
        ),
        SizedBox(width: 20 * u),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            DemoText('takes ${clock(recordingLength)}', size: 26, bold: true),
            DemoText(
              'for ${(filmLength.inMilliseconds / 1000).toStringAsFixed(1)} s '
              'of film',
              size: 22,
              color: DemoColors.dim,
            ),
            SizedBox(height: 14 * u),
            DemoButton(
              key: const ValueKey('start'),
              label: 'Start',
              icon: Icons.fiber_manual_record_rounded,
              primary: true,
              height: 96,
              onPressed: start,
            ),
          ],
        ),
      ],
    ),
  );

  Widget _running(double u) {
    final left = recordingLength - _clock.elapsed;
    return DemoPanel(
      padding: 18,
      child: Row(
        children: [
          if (frames.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(right: 20 * u),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10 * u),
                child: SizedBox(
                  width: 192 * u,
                  height: 108 * u,
                  child: Image.file(
                    File(frames.last),
                    fit: BoxFit.cover,
                    cacheWidth: 320,
                    gaplessPlayback: true,
                  ),
                ),
              ),
            ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DemoText(
                  exporting
                      ? 'Making the film…'
                      : 'Photo ${frames.length} of $count',
                  size: 30,
                  bold: true,
                ),
                SizedBox(height: 10 * u),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6 * u),
                  child: LinearProgressIndicator(
                    value: frames.length / count,
                    minHeight: 12 * u,
                    color: DemoColors.accent,
                    backgroundColor: DemoColors.key,
                  ),
                ),
                SizedBox(height: 10 * u),
                DemoText(
                  '${clock(left.isNegative ? Duration.zero : left)} left  ·  '
                  'a photo every $interval s',
                  size: 22,
                  color: DemoColors.dim,
                ),
              ],
            ),
          ),
          SizedBox(width: 20 * u),
          DemoButton(
            key: const ValueKey('stop'),
            label: 'Finish now',
            icon: Icons.stop_rounded,
            onPressed: exporting ? null : stop,
          ),
        ],
      ),
    );
  }

  Widget _done(double u) {
    final path = filmPath;
    final size = path == null ? 0 : File(path).lengthSync();
    return DemoPanel(
      padding: 18,
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DemoText(
                  '${frames.length} photos  ·  '
                  '${(frames.length / fps).toStringAsFixed(1)} s of film  ·  '
                  '${fileSize(size)}',
                  size: 28,
                  bold: true,
                ),
                SizedBox(height: 4 * u),
                DemoText(
                  path ?? 'no film',
                  size: 20,
                  color: DemoColors.dim,
                  maxLines: 1,
                ),
                SizedBox(height: 12 * u),
                _rateChoice(),
              ],
            ),
          ),
          SizedBox(width: 20 * u),
          DemoButton(
            key: const ValueKey('new'),
            label: 'New film',
            icon: Icons.add_rounded,
            primary: true,
            onPressed: exporting ? null : restart,
          ),
        ],
      ),
    );
  }
}
