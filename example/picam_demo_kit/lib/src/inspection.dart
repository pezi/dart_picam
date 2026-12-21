// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';

import 'env.dart';
import 'live_picture.dart';
import 'self_test.dart';
import 'ui.dart';

/// Touchscreen work area for tools that inspect one camera image at a time.
abstract class InspectionPage extends StatefulWidget {
  const InspectionPage(this.camera, {super.key});
  final PiCamera camera;
}

abstract class InspectionState<T extends InspectionPage> extends State<T> {
  final _screen = GlobalKey();
  Resolution get previewSize => Resolution.vga;
  double get previewFps => 15;
  late final picture = LivePicture(widget.camera, previewSize, fps: previewFps);
  ui.Image? _held;
  bool get frozen => _held != null;
  bool busy = false;
  String? message;
  int zoom = 1;
  Offset _centre = const Offset(.5, .5);

  String get title;
  String get hint;
  List<Widget> controls();
  Future<void> selfTest(SelfTest test);
  ColorFilter? get filter => null;
  CustomPainter? get markings => null;
  Widget? get guide => null;
  void tapImage(Offset position) {}
  void Function(CameraFrame)? get frameHandler => null;

  @override
  void initState() {
    super.initState();
    final handler = frameHandler;
    if (handler != null) {
      picture.onFrame = (frame) {
        if (!frozen) handler(frame);
      };
    }
    picture
      ..onError = (e) {
        if (mounted) setState(() => message = '$e');
      }
      ..start();
    SelfTest.start(_screen, widget.camera, (test) async {
      await test.until(() => picture.total > 10, 'live picture');
      final gpu = picture.texture.value;
      test.log(
        '${widget.camera.info.model} • ${gpu?.width ?? picture.image.value!.width} × ${gpu?.height ?? picture.image.value!.height} ${gpu == null ? "CPU" : "GPU"}',
      );
      await test.screenshot('live');
      await selfTest(test);
      test.check(!busy, 'controls available');
    });
  }

  @override
  void dispose() {
    _held?.dispose();
    picture.dispose();
    super.dispose();
  }

  ui.Image? get current => _held ?? picture.image.value;

  /// Takes ownership of a decoded still, for tools that capture a photo.
  void holdPhoto(ui.Image image) {
    if (mounted) {
      _held?.dispose();
      setState(() => _held = image);
    } else {
      image.dispose();
    }
  }

  Future<void> freeze() async {
    holdPhoto(await picture.snapshot());
  }

  Future<void> toggleFreeze() async {
    if (!frozen) {
      await perform(freeze);
      return;
    }
    setState(() {
      _held!.dispose();
      _held = null;
      message = null;
    });
  }

  Widget get freezeButton => DemoButton(
    key: const ValueKey('freeze'),
    expand: true,
    height: 82,
    icon: frozen ? Icons.play_arrow_rounded : Icons.pause_rounded,
    label: frozen ? 'Resume' : 'Freeze',
    primary: true,
    onPressed: busy ? null : toggleFreeze,
  );

  /// Restore the full picture when leaving a zoomed inspection step.
  void resetZoom() {
    zoom = 1;
    _centre = const Offset(.5, .5);
  }

  Widget get zoomButtons => DemoChoice<int>(
    keyPrefix: 'zoom',
    values: const [1, 2, 4, 8],
    selected: zoom,
    label: (n) => '$n×',
    height: 72,
    onSelected: (n) => setState(() {
      zoom = n;
      _centre = clampCentre(_centre, zoom);
    }),
  );

  /// Keep the viewport entirely inside the image, including at the edges.
  static Offset clampCentre(Offset centre, int zoom) {
    final edge = .5 / zoom;
    return Offset(
      centre.dx.clamp(edge, 1 - edge),
      centre.dy.clamp(edge, 1 - edge),
    );
  }

  /// Serialise taps while reading back an image or writing a file.
  Future<void> perform(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await task();
    } catch (e) {
      message = '$e';
      debugPrint(message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Offset viewportPoint(Offset point) =>
      (point - _centre) * zoom.toDouble() + const Offset(.5, .5);

  Widget preview() {
    final still = _held;
    final effect = filter;
    Widget image = still == null
        ? LiveView(picture: picture, fit: BoxFit.fill)
        : RawImage(image: still, fit: BoxFit.fill);
    if (effect != null) {
      image = ColorFiltered(colorFilter: effect, child: image);
    }
    final overlay = guide;
    return AspectRatio(
      aspectRatio: still == null
          ? picture.size.aspectRatio
          : still.width / still.height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final scale = zoom.toDouble();
          return GestureDetector(
            key: const ValueKey('view'),
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              final p = details.localPosition - size.center(Offset.zero);
              tapImage(
                _centre + Offset(p.dx / size.width, p.dy / size.height) / scale,
              );
            },
            onPanUpdate: zoom == 1
                ? null
                : (details) {
                    final d = details.delta;
                    setState(
                      () => _centre = clampCentre(
                        _centre -
                            Offset(d.dx / size.width, d.dy / size.height) /
                                scale,
                        zoom,
                      ),
                    );
                  },
            child: Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned(
                  left: (.5 - _centre.dx * scale) * size.width,
                  top: (.5 - _centre.dy * scale) * size.height,
                  width: size.width * scale,
                  height: size.height * scale,
                  child: CustomPaint(foregroundPainter: markings, child: image),
                ),
                ?overlay,
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    return Scaffold(
      body: RepaintBoundary(
        key: _screen,
        child: ColoredBox(
          color: DemoColors.background,
          child: AbsorbPointer(
            absorbing: busy,
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.all(18 * u),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.circle,
                              size: 14 * u,
                              color: frozen
                                  ? DemoColors.accent2
                                  : DemoColors.good,
                            ),
                            SizedBox(width: 10 * u),
                            DemoText(
                              frozen ? 'FROZEN' : 'LIVE',
                              size: 20,
                              bold: true,
                            ),
                            Expanded(
                              child: DemoText(
                                widget.camera.info.model ?? 'Camera',
                                maxLines: 1,
                                align: TextAlign.end,
                                size: 20,
                                color: DemoColors.dim,
                              ),
                            ),
                          ],
                        ),
                        Expanded(child: Center(child: preview())),
                        DemoText(
                          message ?? hint,
                          size: 23,
                          maxLines: 3,
                          color: message == null
                              ? DemoColors.text
                              : DemoColors.accent2,
                          align: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
                Container(
                  width: 408 * u,
                  color: DemoColors.panel,
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(22 * u),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        DemoText(title, size: 36, bold: true),
                        for (final item in controls()) ...[
                          SizedBox(height: 18 * u),
                          item,
                        ],
                        if (busy) const LinearProgressIndicator(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

typedef Rgb = ({int r, int g, int b});

/// Average a small patch of RGBA pixels at a fractional position. At the
/// edge use only the pixels that are still inside the picture.

Rgb sampleRgb(
  Uint8List bytes,
  int width,
  int height,
  Offset point, {
  int radius = 2,
}) {
  assert(radius >= 0);
  final x = (point.dx * width).floor().clamp(0, width - 1);
  final y = (point.dy * height).floor().clamp(0, height - 1);
  var r = 0, g = 0, b = 0, n = 0;
  for (
    var j = (y - radius).clamp(0, height - 1);
    j <= y + radius && j < height;
    j++
  ) {
    for (
      var i = (x - radius).clamp(0, width - 1);
      i <= x + radius && i < width;
      i++
    ) {
      final index = (j * width + i) * 4;
      r += bytes[index];
      g += bytes[index + 1];
      b += bytes[index + 2];
      n++;
    }
  }
  return (r: (r / n).round(), g: (g / n).round(), b: (b / n).round());
}

Future<Uint8List> imagePixels(ui.Image image) async {
  final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (bytes == null) throw StateError('Could not read the image');
  return Uint8List.sublistView(bytes);
}

Future<File> saveImage(String folder, String extension, Uint8List bytes) async {
  final dir = await Directory(demoDirectory(folder)).create(recursive: true);
  final name =
      '${timeStamp()}_${DateTime.now().microsecondsSinceEpoch}.$extension';
  return File('${dir.path}/$name').writeAsBytes(bytes, flush: true);
}
