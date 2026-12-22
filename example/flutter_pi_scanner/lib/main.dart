// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// A document scanner: OpenCV finds the page in the live picture, a photo
// at full resolution is taken, the page is cut out, made a rectangle and
// saved in colour, grey or black and white.
//
// Settings (environment variables):
//   PICAM_DEMO_PHOTO_SIZE=1920x1440   size of the photo (default: the sensor)
//   PICAM_DEMO_ROTATE=180             camera mounted upside down
//   PICAM_DEMO_DIR=...                where the scans are saved (~/scans)
//   PICAM_DEMO_SELFTEST=/path/to/screenshot.png   self test, see the README

import 'dart:io';
import 'dart:typed_data';

import 'package:dart_picam/dart_picam.dart';
import 'package:dartcv4/dartcv.dart' as cv;
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

import 'document_finder.dart';
import 'self_test.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    DemoApp(
      title: 'dart_picam scanner',
      builder: (camera) => ScannerPage(camera: camera),
    ),
  );
}

class ScannerPage extends StatefulWidget {
  const ScannerPage({super.key, required this.camera});

  final PiCamera camera;

  @override
  State<ScannerPage> createState() => ScannerPageState();
}

class ScannerPageState extends State<ScannerPage> {
  final GlobalKey screenKey = GlobalKey();
  late final LivePicture picture = LivePicture(
    widget.camera,
    const Resolution(640, 480),
  );

  static Resolution? _photoSize() {
    final m = RegExp(r'^(\d+)x(\d+)$').firstMatch(demoEnv('PHOTO_SIZE') ?? '');
    return m == null
        ? null
        : Resolution(int.parse(m.group(1)!), int.parse(m.group(2)!));
  }

  /// Size of the photos, `null` for the full resolution of the sensor.
  final Resolution? photoSize = _photoSize();

  /// The page in the live picture, if one is seen.
  final ValueNotifier<Quad?> liveQuad = ValueNotifier(null);

  ScanMode mode = ScanMode.colour;
  bool busy = false;
  String? message;

  /// The photo and the scan made of it, while it is reviewed.
  Uint8List? photo;
  Scan? scan;

  /// How many scans were saved since the app started.
  int saved = 0;

  // statistics for the self test
  int looked = 0;
  int lookMicros = 0;
  int captureMillis = 0;
  int scanMillis = 0;
  int _frame = 0;

  @override
  void initState() {
    super.initState();
    picture
      ..onFrame = _onFrame
      ..onError = ((e) => setState(() => message = 'Camera: $e'))
      ..start();
    SelfTest.start(screenKey, widget.camera, (t) => runSelfTest(t, this));
  }

  @override
  void dispose() {
    picture.dispose();
    super.dispose();
  }

  void _onFrame(CameraFrame frame) {
    // every third frame is enough for the outline
    if (_frame++ % 3 != 0) {
      return;
    }
    final watch = Stopwatch()..start();
    // a view of the frame, no copy
    final rgba = cv.Mat.fromBuffer(
      frame.height,
      frame.width,
      cv.MatType.CV_8UC4,
      frame.pointer.cast(),
    );
    try {
      liveQuad.value = findDocument(rgba);
    } finally {
      rgba.dispose();
    }
    looked++;
    lookMicros += watch.elapsedMicroseconds;
  }

  /// Takes a photo and scans it.
  Future<void> capture() async {
    if (busy || scan != null) {
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final watch = Stopwatch()..start();
      final jpeg = await widget.camera.capturePhoto(size: photoSize);
      captureMillis = watch.elapsedMilliseconds;
      await scanBytes(jpeg);
    } catch (e) {
      stdout.writeln('scan failed: $e');
      if (mounted) {
        setState(() => message = 'The scan did not work: $e');
      }
    }
    if (mounted) {
      setState(() => busy = false);
    }
  }

  /// Scans the photo [jpeg] and shows the result for review.
  Future<void> scanBytes(Uint8List jpeg) async {
    final path =
        scan?.path ?? '${demoDirectory('scans')}/scan_${timeStamp()}.jpg';
    final watch = Stopwatch()..start();
    final result = await scanPhoto(jpeg, mode, path);
    scanMillis = watch.elapsedMilliseconds;
    // the old picture of this file must not come from Flutter's cache
    imageCache.clear();
    if (mounted) {
      setState(() {
        photo = jpeg;
        scan = result;
      });
    }
  }

  /// Another look for the scan under review.
  Future<void> setMode(ScanMode value) async {
    if (busy || value == mode) {
      return;
    }
    final previous = mode;
    setState(() {
      mode = value;
      message = null;
    });
    final jpeg = photo;
    if (jpeg != null) {
      setState(() => busy = true);
      try {
        await scanBytes(jpeg);
      } catch (e) {
        // the scan on the disk and on the screen is still the previous one
        mode = previous;
        message = 'The scan did not work: $e';
        stdout.writeln(message);
      }
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  /// Ends the review: the scan stays on the disk, or is deleted.
  void finish({required bool keep}) {
    final current = scan;
    if (current == null || busy) {
      return;
    }
    if (keep) {
      saved++;
    } else {
      try {
        File(current.path).deleteSync();
      } on FileSystemException catch (e) {
        stdout.writeln('could not delete the scan: ${e.message}');
      }
    }
    setState(() {
      scan = null;
      photo = null;
      message = keep ? 'Saved ${current.path}' : null;
    });
  }

  // ---- user interface ------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: RepaintBoundary(
        key: screenKey,
        child: ColoredBox(
          color: DemoColors.background,
          child: scan == null ? _live(context) : _review(context, scan!),
        ),
      ),
    );
  }

  Widget _modeChoice() => DemoChoice<ScanMode>(
    keyPrefix: 'mode',
    values: ScanMode.values,
    selected: mode,
    height: 60,
    enabled: !busy,
    label: (m) => switch (m) {
      ScanMode.colour => 'Colour',
      ScanMode.grey => 'Grey',
      ScanMode.blackWhite => 'Black & white',
    },
    onSelected: setMode,
  );

  Widget _live(BuildContext context) {
    final u = unitOf(context);
    return Row(
      children: [
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: picture.size.aspectRatio,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  LiveView(picture: picture, fit: BoxFit.fill),
                  ValueListenableBuilder<Quad?>(
                    valueListenable: liveQuad,
                    builder: (context, quad, _) =>
                        CustomPaint(painter: _QuadPainter(quad)),
                  ),
                ],
              ),
            ),
          ),
        ),
        SizedBox(
          width: 400 * u,
          child: Padding(
            padding: EdgeInsets.all(20 * u),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const DemoText('Scanner', size: 40, bold: true),
                SizedBox(height: 8 * u),
                ValueListenableBuilder<Quad?>(
                  valueListenable: liveQuad,
                  builder: (context, quad, _) => DemoText(
                    quad == null
                        ? 'Put a page under the camera. Without a page '
                              'the whole picture is saved.'
                        : 'Page found.',
                    size: 22,
                    color: quad == null ? DemoColors.dim : DemoColors.good,
                  ),
                ),
                SizedBox(height: 24 * u),
                _modeChoice(),
                const Spacer(),
                if (message != null)
                  Padding(
                    padding: EdgeInsets.only(bottom: 14 * u),
                    child: DemoText(message!, size: 19, color: DemoColors.dim),
                  ),
                DemoButton(
                  key: const ValueKey('scan'),
                  label: busy ? 'Scanning…' : 'Scan',
                  icon: Icons.document_scanner_rounded,
                  primary: true,
                  expand: true,
                  height: 100,
                  onPressed: busy ? null : capture,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _review(BuildContext context, Scan scan) {
    final u = unitOf(context);
    final screen = MediaQuery.sizeOf(context);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return Row(
      children: [
        Expanded(
          child: Padding(
            padding: EdgeInsets.all(24 * u),
            child: Center(
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  boxShadow: [BoxShadow(color: Colors.black, blurRadius: 30)],
                ),
                child: Image.memory(
                  scan.jpeg,
                  fit: BoxFit.contain,
                  // wide or tall, never more pixels than the screen has
                  cacheHeight: (screen.height * ratio).round(),
                  gaplessPlayback: true,
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          width: 400 * u,
          child: Padding(
            padding: EdgeInsets.all(20 * u),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DemoText(
                  scan.quad == null ? 'No page found' : 'Page straightened',
                  size: 34,
                  bold: true,
                ),
                SizedBox(height: 8 * u),
                DemoText(
                  '${scan.quad == null ? 'This is the whole photo.  ' : ''}'
                  '${scan.width} x ${scan.height} pixels, '
                  '${fileSize(scan.jpeg.length)}',
                  size: 22,
                  color: DemoColors.dim,
                ),
                SizedBox(height: 24 * u),
                _modeChoice(),
                const Spacer(),
                if (message != null)
                  Padding(
                    padding: EdgeInsets.only(bottom: 14 * u),
                    child: DemoText(message!, size: 19, color: DemoColors.dim),
                  ),
                DemoButton(
                  key: const ValueKey('save'),
                  label: 'Save',
                  icon: Icons.check_rounded,
                  primary: true,
                  expand: true,
                  onPressed: busy ? null : () => finish(keep: true),
                ),
                SizedBox(height: 14 * u),
                DemoButton(
                  key: const ValueKey('discard'),
                  label: 'Discard',
                  icon: Icons.delete_outline_rounded,
                  expand: true,
                  onPressed: busy ? null : () => finish(keep: false),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The outline of the page over the live picture.
class _QuadPainter extends CustomPainter {
  _QuadPainter(this.quad);

  final Quad? quad;

  @override
  void paint(Canvas canvas, Size size) {
    final q = quad;
    if (q == null) {
      return;
    }
    final path = Path()
      ..addPolygon([
        for (final c in q) Offset(c.x * size.width, c.y * size.height),
      ], true);
    canvas
      ..drawPath(path, Paint()..color = const Color(0x333DDC97))
      ..drawPath(
        path,
        Paint()
          ..color = DemoColors.good
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.shortestSide / 120
          ..strokeJoin = StrokeJoin.round,
      );
  }

  @override
  bool shouldRepaint(_QuadPainter old) => old.quad != quad;
}
