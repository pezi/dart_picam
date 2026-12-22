// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// A stop-motion animator: take a photo, move the figures a little, take
// the next one. The previous photo shines through the live picture, the
// photos play as a film and are saved as one.
//
// Settings (environment variables):
//   PICAM_DEMO_PHOTO_SIZE=1280x720   size of the photos and the film
//   PICAM_DEMO_ROTATE=180            camera mounted upside down
//   PICAM_DEMO_DIR=...               where the films are saved (~/stopmotion)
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
      title: 'dart_picam stop motion',
      builder: (camera) => StopMotionPage(camera: camera),
    ),
  );
}

class StopMotionPage extends StatefulWidget {
  const StopMotionPage({super.key, required this.camera});

  final PiCamera camera;

  @override
  State<StopMotionPage> createState() => StopMotionPageState();
}

class StopMotionPageState extends State<StopMotionPage> {
  final GlobalKey screenKey = GlobalKey();
  final GlobalKey<FramePlayerState> playerKey = GlobalKey();
  final ScrollController _strip = ScrollController();

  static Resolution _photoSize() {
    final m = RegExp(r'^(\d+)x(\d+)$').firstMatch(demoEnv('PHOTO_SIZE') ?? '');
    return m == null
        ? const Resolution(1280, 720)
        : Resolution(int.parse(m.group(1)!), int.parse(m.group(2)!));
  }

  final Resolution photoSize = _photoSize();
  late final LivePicture picture = LivePicture(
    widget.camera,
    // the live picture has the shape of the photos, so that the previous
    // photo lies exactly on it
    Resolution(640, (640 * photoSize.height / photoSize.width / 2).round() * 2),
  );

  static const List<int> rates = [6, 8, 12, 24];

  /// The photos of the film, in order.
  List<String> frames = [];
  int fps = 8;
  bool onion = true;
  bool playing = false;
  bool busy = false;
  String? filmPath;
  String? message;

  /// How long the camera needed for the last photo, in milliseconds.
  int captureMillis = 0;

  String? _directory;
  // never used twice, also after Undo: Flutter caches images by their path
  int _number = 0;
  int _flash = 0;
  bool _confirmNew = false;
  Timer? _confirmTimer;

  @override
  void initState() {
    super.initState();
    picture.onError = (e) => setState(() => message = 'Camera: $e');
    picture.start();
    SelfTest.start(screenKey, widget.camera, (t) => runSelfTest(t, this));
  }

  @override
  void dispose() {
    _confirmTimer?.cancel();
    _strip.dispose();
    picture.dispose();
    super.dispose();
  }

  /// Takes the next photo of the film.
  Future<void> capture() async {
    if (busy || playing) {
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final directory = _directory ??=
          '${demoDirectory('stopmotion')}/${timeStamp()}';
      Directory(directory).createSync(recursive: true);
      final path = PiCamera.numberedPath('$directory/frame.jpg', ++_number);
      final watch = Stopwatch()..start();
      await widget.camera.takePhoto(path, size: photoSize);
      captureMillis = watch.elapsedMilliseconds;
      frames = [...frames, path];
      filmPath = null;
      _flash++;
      // show the new photo at the end of the strip
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_strip.hasClients) {
          _strip.animateTo(
            _strip.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          );
        }
      });
    } catch (e) {
      message = 'The photo failed: $e';
      stdout.writeln(message);
    }
    if (mounted) {
      setState(() => busy = false);
    }
  }

  /// Removes the last photo and deletes its file.
  void undo() {
    if (frames.isEmpty || busy || playing) {
      return;
    }
    final last = frames.last;
    try {
      File(last).deleteSync();
    } on FileSystemException catch (e) {
      stdout.writeln('could not delete $last: ${e.message}');
    }
    setState(() {
      frames = frames.sublist(0, frames.length - 1);
      filmPath = null;
    });
  }

  void play() {
    if (frames.length < 2 || busy) {
      return;
    }
    setState(() => playing = !playing);
  }

  /// Saves the photos as a film.
  Future<void> export() async {
    if (frames.isEmpty || busy || playing) {
      return;
    }
    setState(() => busy = true);
    try {
      final path = '$_directory/film.avi';
      final count = await exportAvi(frames, path, fps.toDouble());
      filmPath = path;
      message =
          'Saved $path  ·  '
          '${count < frames.length ? 'only $count of ${frames.length} photos fit into 2 GB' : '$count photos'}  ·  '
          '${(count / fps).toStringAsFixed(1)} s  ·  '
          '${fileSize(File(path).lengthSync())}';
    } catch (e) {
      message = 'The film could not be written: $e';
      stdout.writeln(message);
    }
    if (mounted) {
      setState(() => busy = false);
    }
  }

  /// Starts a new film; the photos of the old one stay on the disk. Asks
  /// for a second tap when there are photos.
  void startNew() {
    if (busy || playing) {
      return;
    }
    if (frames.isNotEmpty && !_confirmNew) {
      setState(() => _confirmNew = true);
      _confirmTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) {
          setState(() => _confirmNew = false);
        }
      });
      return;
    }
    _confirmTimer?.cancel();
    setState(() {
      _confirmNew = false;
      frames = [];
      filmPath = null;
      message = null;
      _directory = null;
    });
  }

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
            if (playing)
              FramePlayer(
                key: playerKey,
                frames: frames,
                fps: fps.toDouble(),
                loop: false,
                onDone: () => setState(() => playing = false),
              )
            else ...[
              LiveView(picture: picture),
              if (onion && frames.isNotEmpty)
                // the previous photo, to see how far things were moved
                Opacity(
                  opacity: 0.45,
                  child: Image.file(
                    File(frames.last),
                    key: const ValueKey('onion-image'),
                    fit: BoxFit.cover,
                    cacheWidth: 640,
                    gaplessPlayback: true,
                  ),
                ),
              if (_flash > 0)
                IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(_flash),
                    tween: Tween(begin: 0.8, end: 0),
                    duration: const Duration(milliseconds: 300),
                    builder: (context, v, _) => v == 0
                        ? const SizedBox.shrink()
                        : ColoredBox(color: Colors.white.withValues(alpha: v)),
                  ),
                ),
            ],
            if (message != null)
              Positioned(
                top: 20 * u,
                left: 20 * u,
                right: 20 * u,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: DemoPanel(
                    child: DemoText(message!, size: 20, maxLines: 2),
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
                    if (frames.isNotEmpty) _filmStrip(u),
                    _controls(u),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filmStrip(double u) => Padding(
    padding: EdgeInsets.only(bottom: 12 * u),
    child: SizedBox(
      height: 81 * u,
      child: ListView.builder(
        controller: _strip,
        scrollDirection: Axis.horizontal,
        itemCount: frames.length,
        itemBuilder: (context, i) => Padding(
          padding: EdgeInsets.only(right: 8 * u),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8 * u),
            child: Stack(
              children: [
                Image.file(
                  File(frames[i]),
                  width: 144 * u,
                  height: 81 * u,
                  fit: BoxFit.cover,
                  cacheWidth: 192,
                ),
                Positioned(
                  left: 6 * u,
                  bottom: 2 * u,
                  child: DemoText('${i + 1}', size: 16, bold: true),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _controls(double u) {
    final idle = !busy && !playing;
    return Row(
      children: [
        DemoButton(
          key: const ValueKey('onion'),
          icon: Icons.layers_rounded,
          selected: onion,
          onPressed: idle ? () => setState(() => onion = !onion) : null,
        ),
        SizedBox(width: 12 * u),
        DemoButton(
          key: const ValueKey('undo'),
          icon: Icons.undo_rounded,
          onPressed: idle && frames.isNotEmpty ? undo : null,
        ),
        SizedBox(width: 12 * u),
        DemoButton(
          key: const ValueKey('capture'),
          label: frames.isEmpty ? 'First photo' : 'Photo ${frames.length + 1}',
          icon: Icons.photo_camera_rounded,
          primary: true,
          onPressed: idle ? capture : null,
        ),
        SizedBox(width: 12 * u),
        DemoButton(
          key: const ValueKey('play'),
          icon: playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
          onPressed: !busy && frames.length > 1 ? play : null,
        ),
        SizedBox(width: 20 * u),
        const DemoText('fps', size: 20, color: DemoColors.dim),
        SizedBox(width: 10 * u),
        Expanded(
          child: DemoChoice<int>(
            keyPrefix: 'fps',
            values: rates,
            selected: fps,
            height: 56,
            enabled: idle,
            onSelected: (v) => setState(() {
              fps = v;
              filmPath = null;
            }),
          ),
        ),
        DemoButton(
          key: const ValueKey('export'),
          label: 'Save film',
          icon: Icons.movie_rounded,
          onPressed: idle && frames.isNotEmpty ? export : null,
        ),
        SizedBox(width: 12 * u),
        DemoButton(
          key: const ValueKey('new'),
          label: _confirmNew ? 'Really?' : 'New',
          icon: Icons.add_rounded,
          onPressed: idle ? startNew : null,
        ),
      ],
    );
  }
}
