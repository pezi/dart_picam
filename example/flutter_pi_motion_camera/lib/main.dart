// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// A camera that records by itself: OpenCV watches the live picture, and
// when something moves a video is recorded until it is quiet again. The
// clips are listed on the screen with a still picture each.
//
// Settings (environment variables):
//   PICAM_DEMO_QUIET=4          seconds without motion that end a clip
//   PICAM_DEMO_MAX_LENGTH=60    longest clip in seconds
//   PICAM_DEMO_MAX_CLIPS=200    older clips are deleted beyond this number
//   PICAM_DEMO_ROTATE=180       camera mounted upside down
//   PICAM_DEMO_DIR=...          where the clips are saved (~/motion_clips)
//   PICAM_DEMO_SELFTEST=/path/to/screenshot.png   self test, see the README

import 'dart:async';
import 'dart:io';

import 'package:dart_picam/dart_picam.dart';
import 'package:dartcv4/dartcv.dart' as cv;
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

import 'clips.dart';
import 'motion_detector.dart';
import 'motion_trigger.dart';
import 'self_test.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    DemoApp(
      title: 'dart_picam motion camera',
      builder: (camera) => MotionCameraPage(camera: camera),
    ),
  );
}

/// How much of the picture has to change.
enum Sensitivity {
  low(0.05),
  medium(0.02),
  high(0.008);

  const Sensitivity(this.minArea);
  final double minArea;
}

class MotionCameraPage extends StatefulWidget {
  const MotionCameraPage({super.key, required this.camera});

  final PiCamera camera;

  @override
  State<MotionCameraPage> createState() => MotionCameraPageState();
}

class MotionCameraPageState extends State<MotionCameraPage> {
  final GlobalKey screenKey = GlobalKey();
  late final LivePicture picture = LivePicture(
    widget.camera,
    const Resolution(640, 480),
  );
  final MotionDetector detector = MotionDetector();
  final MotionTrigger trigger = MotionTrigger(
    minArea: Sensitivity.medium.minArea,
    quiet: Duration(seconds: demoInt('QUIET', 4, min: 1, max: 600)),
    maxLength: Duration(seconds: demoInt('MAX_LENGTH', 60, min: 2, max: 3600)),
  );
  final String directory = demoDirectory('motion_clips');
  final int maxClips = demoInt('MAX_CLIPS', 200, min: 1);

  /// Bytes that stay free on the disk.
  final int minFree = demoInt('MIN_FREE_MB', 200, min: 0) * 1000000;
  final Stopwatch _clock = Stopwatch()..start();

  bool armed = true;
  Sensitivity sensitivity = Sensitivity.medium;
  List<Clip> clips = [];
  Clip? selected;
  String? message;

  /// The share of the picture that changed in the last frame.
  final ValueNotifier<double> motion = ValueNotifier(0);

  /// For the self test: used instead of the motion in the picture.
  double? testMotion;

  /// The clip being recorded, and whether the camera is recording yet.
  Clip? current;
  bool recording = false;
  int _recordingSince = 0;
  Future<void>? _starting;
  bool _stopping = false;
  Timer? _ticker;

  // statistics for the self test
  int frames = 0;
  int detectMicros = 0;
  double largestMotion = 0;
  int startMillis = 0;

  @override
  void initState() {
    super.initState();
    clips = Clip.load(directory);
    _makeRoom();
    picture
      ..onFrame = _onFrame
      ..onError = ((e) => _say('Camera: $e'))
      ..start();
    widget.camera.errors.listen((e) => _say('Camera: $e'));
    SelfTest.start(screenKey, widget.camera, (t) => runSelfTest(t, this));
  }

  @override
  void dispose() {
    _ticker?.cancel();
    picture.dispose();
    detector.dispose();
    super.dispose();
  }

  void _say(String text) {
    stdout.writeln(text);
    if (mounted) {
      setState(() => message = text);
    }
  }

  void _onFrame(CameraFrame frame) {
    final found = detector.addFrame(frame);
    frames++;
    detectMicros += detector.lastDuration.inMicroseconds;
    if (found.area > largestMotion) {
      largestMotion = found.area;
    }
    final area = testMotion ?? found.area;
    motion.value = area;
    if (!armed) {
      return;
    }
    if (_stopping) {
      return; // the camera still finishes the last clip
    }
    switch (trigger.add(_clock.elapsedMicroseconds, area)) {
      case TriggerEvent.start:
        _startClip(frame);
      case TriggerEvent.stop:
        _stopClip();
      case null:
    }
  }

  /// Saves [frame] as the still picture of a new clip and starts the
  /// recording.
  void _startClip(CameraFrame frame) {
    _makeRoom();
    final free = freeBytes(directory);
    if (free != null && free < minFree) {
      trigger.cancel(_clock.elapsedMicroseconds);
      _say('No recording: the disk is almost full');
      return;
    }
    final clip = Clip('$directory/clip_${timeStamp()}', DateTime.now());
    try {
      Directory(directory).createSync(recursive: true);
      // a view of the frame, no copy
      final rgba = cv.Mat.fromBuffer(
        frame.height,
        frame.width,
        cv.MatType.CV_8UC4,
        frame.pointer.cast(),
      );
      final bgr = cv.cvtColor(rgba, cv.COLOR_RGBA2BGR);
      rgba.dispose();
      cv.imwrite(clip.picture, bgr);
      bgr.dispose();
    } catch (e) {
      _say('The still picture failed: $e');
    }
    final watch = Stopwatch()..start();
    setState(() {
      current = clip;
      message = null;
    });
    _starting = () async {
      try {
        await widget.camera.startRecording(
          clip.video,
          size: const Resolution(1280, 720),
        );
        startMillis = watch.elapsedMilliseconds;
        _recordingSince = _clock.elapsedMilliseconds;
        // the camera changed its mode: the next frame is not comparable
        detector.reset();
        if (mounted) {
          setState(() => recording = true);
          _ticker = Timer.periodic(
            const Duration(seconds: 1),
            (_) => setState(() {}),
          );
        }
      } catch (e) {
        _say('The recording failed: $e');
        trigger.cancel(_clock.elapsedMicroseconds);
        clip.delete();
        if (mounted) {
          setState(() => current = null);
        }
      }
    }();
  }

  Future<void> _stopClip() async {
    final clip = current;
    if (clip == null || _stopping) {
      return;
    }
    _stopping = true;
    try {
      await _finishClip(clip);
    } finally {
      _stopping = false;
    }
  }

  Future<void> _finishClip(Clip clip) async {
    // a clip can end while the camera is still starting it
    await _starting;
    _ticker?.cancel();
    if (!recording) {
      return;
    }
    try {
      final stats = await widget.camera.stopRecording();
      final finished = Clip(
        clip.base,
        clip.started,
        seconds: stats.duration.inMilliseconds / 1000,
        frames: stats.frames,
      )..save();
      clips = [finished, ...clips];
    } catch (e) {
      _say('The recording could not be finished: $e');
      // most likely the disk is full: a broken video must not stay on it
      try {
        clip.delete();
      } on FileSystemException catch (e) {
        stdout.writeln('could not delete ${clip.base}: ${e.message}');
      }
    }
    _makeRoom();
    detector.reset();
    if (mounted) {
      setState(() {
        recording = false;
        current = null;
      });
    }
  }

  /// An unattended camera must not fill the disk: deletes the oldest clips,
  /// those over [maxClips] and as many as it takes to keep [minFree] free.
  void _makeRoom() {
    try {
      final before = clips.length;
      clips = pruneClips(
        clips,
        maxClips: maxClips,
        minFree: minFree,
        freeBytes: () => freeBytes(directory),
      );
      if (selected != null && !clips.contains(selected)) {
        selected = null;
      }
      if (clips.length < before) {
        stdout.writeln('deleted ${before - clips.length} old clip(s)');
      }
    } on FileSystemException catch (e) {
      stdout.writeln('could not delete old clips: ${e.message}');
    }
  }

  /// Switches between watching and standby. Standby ends a recording.
  void setArmed(bool value) {
    setState(() => armed = value);
    if (!value && trigger.cancel(_clock.elapsedMicroseconds) != null) {
      _stopClip();
    }
  }

  void setSensitivity(Sensitivity value) => setState(() {
    sensitivity = value;
    trigger.minArea = value.minArea;
  });

  void deleteSelected() {
    final clip = selected;
    if (clip == null) {
      return;
    }
    try {
      clip.delete();
    } on FileSystemException catch (e) {
      _say('Could not delete: ${e.message}');
    }
    setState(() {
      clips = [
        for (final c in clips)
          if (c != clip) c,
      ];
      selected = null;
    });
  }

  // ---- user interface ------------------------------------------------------

  static String _time(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.day)}.${two(t.month)}. ${two(t.hour)}:${two(t.minute)}:'
        '${two(t.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    final Color dot;
    final String status;
    if (current != null) {
      dot = DemoColors.accent;
      status = recording
          ? 'Recording  ${clock(Duration(milliseconds: _clock.elapsedMilliseconds - _recordingSince))}'
          : 'Recording…';
    } else if (armed) {
      dot = DemoColors.good;
      status = 'Watching';
    } else {
      dot = DemoColors.dim;
      status = 'Standby';
    }
    return Scaffold(
      body: RepaintBoundary(
        key: screenKey,
        child: ColoredBox(
          color: DemoColors.background,
          child: Row(
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    LiveView(picture: picture, fit: BoxFit.contain),
                    Positioned(
                      left: 20 * u,
                      top: 20 * u,
                      child: DemoPanel(
                        radius: 40,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 22 * u,
                              height: 22 * u,
                              decoration: BoxDecoration(
                                color: dot,
                                shape: BoxShape.circle,
                              ),
                            ),
                            SizedBox(width: 12 * u),
                            DemoText(status, size: 26, bold: true),
                            SizedBox(width: 8 * u),
                          ],
                        ),
                      ),
                    ),
                    if (message != null)
                      Positioned(
                        left: 20 * u,
                        top: 96 * u,
                        right: 20 * u,
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: DemoPanel(
                            child: DemoText(
                              message!,
                              size: 20,
                              color: DemoColors.accent2,
                              maxLines: 2,
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      left: 20 * u,
                      right: 20 * u,
                      bottom: 20 * u,
                      child: DemoPanel(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _MotionMeter(
                              motion: motion,
                              minArea: trigger.minArea,
                            ),
                            SizedBox(height: 12 * u),
                            Row(
                              children: [
                                DemoButton(
                                  key: const ValueKey('armed'),
                                  label: armed ? 'Watching' : 'Standby',
                                  icon: armed
                                      ? Icons.visibility_rounded
                                      : Icons.visibility_off_rounded,
                                  selected: armed,
                                  height: 64,
                                  onPressed: () => setArmed(!armed),
                                ),
                                SizedBox(width: 20 * u),
                                const DemoText(
                                  'Sensitivity',
                                  size: 20,
                                  color: DemoColors.dim,
                                ),
                                SizedBox(width: 12 * u),
                                Expanded(
                                  child: DemoChoice<Sensitivity>(
                                    keyPrefix: 'sensitivity',
                                    values: Sensitivity.values,
                                    selected: sensitivity,
                                    height: 56,
                                    label: (s) =>
                                        s.name[0].toUpperCase() +
                                        s.name.substring(1),
                                    onSelected: setSensitivity,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (selected != null) _detail(u, selected!),
                  ],
                ),
              ),
              SizedBox(width: 400 * u, child: _clipList(u)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _clipList(double u) => Padding(
    padding: EdgeInsets.all(14 * u),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(left: 6 * u, bottom: 10 * u),
          child: DemoText(
            clips.isEmpty ? 'No clips yet' : '${clips.length} clips',
            size: 26,
            bold: true,
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: clips.length,
            itemBuilder: (context, i) {
              final clip = clips[i];
              return GestureDetector(
                key: ValueKey('clip-$i'),
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => selected = clip),
                child: Padding(
                  padding: EdgeInsets.only(bottom: 10 * u),
                  child: DemoPanel(
                    padding: 8,
                    radius: 16,
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10 * u),
                          child: Image.file(
                            File(clip.picture),
                            width: 128 * u,
                            height: 96 * u,
                            fit: BoxFit.cover,
                            cacheWidth: 192,
                            errorBuilder: (_, _, _) => SizedBox(
                              width: 128 * u,
                              height: 96 * u,
                              child: const Icon(Icons.videocam_rounded),
                            ),
                          ),
                        ),
                        SizedBox(width: 12 * u),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              DemoText(
                                _time(clip.started),
                                size: 21,
                                bold: true,
                              ),
                              DemoText(
                                '${clip.seconds.toStringAsFixed(1)} s  ·  '
                                '${fileSize(clip.bytes)}',
                                size: 19,
                                color: DemoColors.dim,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    ),
  );

  /// The still picture of a clip, large, with what is known about it.
  Widget _detail(double u, Clip clip) => ColoredBox(
    color: const Color(0xE60D0E13),
    child: Padding(
      padding: EdgeInsets.all(24 * u),
      child: Column(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16 * u),
              child: Image.file(
                File(clip.picture),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) =>
                    const Icon(Icons.videocam_rounded, size: 80),
              ),
            ),
          ),
          SizedBox(height: 14 * u),
          DemoText(
            '${_time(clip.started)}  ·  ${clip.seconds.toStringAsFixed(1)} s'
            '  ·  ${clip.frames} frames  ·  ${fileSize(clip.bytes)}',
            size: 24,
            bold: true,
          ),
          DemoText(clip.video, size: 19, color: DemoColors.dim, maxLines: 1),
          SizedBox(height: 14 * u),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              DemoButton(
                key: const ValueKey('delete'),
                label: 'Delete',
                icon: Icons.delete_outline_rounded,
                onPressed: deleteSelected,
              ),
              SizedBox(width: 16 * u),
              DemoButton(
                key: const ValueKey('close'),
                label: 'Close',
                icon: Icons.close_rounded,
                primary: true,
                onPressed: () => setState(() => selected = null),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// How much of the picture moves, with a mark where a recording starts.
class _MotionMeter extends StatelessWidget {
  const _MotionMeter({required this.motion, required this.minArea});

  final ValueNotifier<double> motion;
  final double minArea;

  // the bar shows up to 20 % of the picture
  static const double _full = 0.2;

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    return Row(
      children: [
        const DemoText('Motion', size: 20, color: DemoColors.dim),
        SizedBox(width: 14 * u),
        Expanded(
          child: SizedBox(
            height: 18 * u,
            child: ValueListenableBuilder<double>(
              valueListenable: motion,
              builder: (context, value, _) => CustomPaint(
                painter: _MeterPainter(
                  (value / _full).clamp(0, 1),
                  (minArea / _full).clamp(0, 1),
                  value >= minArea,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MeterPainter extends CustomPainter {
  _MeterPainter(this.value, this.mark, this.over);

  final double value;
  final double mark;
  final bool over;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, radius),
      Paint()..color = DemoColors.key,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, size.width * value, size.height),
        radius,
      ),
      Paint()..color = over ? DemoColors.accent : DemoColors.good,
    );
    canvas.drawRect(
      Rect.fromLTWH(size.width * mark - 1.5, -3, 3, size.height + 6),
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_MeterPainter old) =>
      old.value != value || old.mark != mark || old.over != over;
}
