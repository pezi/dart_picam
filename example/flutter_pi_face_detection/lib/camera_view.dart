// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';

import 'face_detector.dart';

/// The live stream of a [PiCamera] with the detected faces drawn on top.
///
/// Every frame is offered to [onFrame] before it is shown, which is where
/// the face detector takes its copy.
class CameraView extends StatefulWidget {
  const CameraView({
    super.key,
    required this.camera,
    this.size = Resolution.vga,
    this.faces = const [],
    this.showLandmarks = true,
    this.onFrame,
    this.onFps,
    this.onError,
  });

  /// The camera to show.
  final PiCamera camera;

  /// Size of the frames requested from the camera.
  final Resolution size;

  /// The faces to mark.
  final List<Face> faces;

  /// Whether eyes, nose and mouth are marked too.
  final bool showLandmarks;

  /// Called with every frame while it is still valid. The frame is released
  /// by this widget; do not keep it.
  final ValueChanged<CameraFrame>? onFrame;

  /// Called about once per second with the displayed frames per second.
  final ValueChanged<double>? onFps;

  /// Called when the stream fails.
  final ValueChanged<Object>? onError;

  @override
  State<CameraView> createState() => _CameraViewState();
}

class _CameraViewState extends State<CameraView> {
  StreamSubscription<CameraFrame>? _subscription;
  ui.Image? _image;
  bool _decoding = false;
  int _shown = 0;
  final Stopwatch _fpsWatch = Stopwatch();

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(CameraView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.camera != widget.camera || oldWidget.size != widget.size) {
      _subscription?.cancel();
      _listen();
    }
  }

  void _listen() {
    _fpsWatch
      ..reset()
      ..start();
    _shown = 0;
    _subscription = widget.camera
        .frames(size: widget.size)
        .listen(
          _onFrame,
          onError: (Object error) => widget.onError?.call(error),
        );
  }

  void _onFrame(CameraFrame frame) {
    if (!mounted) {
      frame.release();
      return;
    }
    try {
      widget.onFrame?.call(frame);
    } catch (error) {
      widget.onError?.call(error);
    }
    if (_decoding) {
      // still busy with the previous frame: skip this one
      frame.release();
      return;
    }
    _decoding = true;
    ui.decodeImageFromPixels(
      frame.pixels,
      frame.width,
      frame.height,
      ui.PixelFormat.rgba8888,
      (ui.Image image) {
        // the engine has its own copy of the pixels now
        frame.release();
        _decoding = false;
        if (!mounted) {
          image.dispose();
          return;
        }
        final previous = _image;
        setState(() => _image = image);
        previous?.dispose();
        _countFrame();
      },
    );
  }

  void _countFrame() {
    _shown++;
    final elapsed = _fpsWatch.elapsedMilliseconds;
    if (elapsed >= 1000) {
      widget.onFps?.call(_shown * 1000 / elapsed);
      _shown = 0;
      _fpsWatch
        ..reset()
        ..start();
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) {
      return const Center(child: CircularProgressIndicator());
    }
    // image and overlay share one box, so relative face coordinates fit
    return Center(
      child: AspectRatio(
        aspectRatio: image.width / image.height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            RawImage(
              image: image,
              fit: BoxFit.fill,
              filterQuality: FilterQuality.low,
            ),
            CustomPaint(
              painter: _FacePainter(widget.faces, widget.showLandmarks),
            ),
          ],
        ),
      ),
    );
  }
}

class _FacePainter extends CustomPainter {
  _FacePainter(this.faces, this.showLandmarks);

  final List<Face> faces;
  final bool showLandmarks;

  static const Color _colour = Color(0xFF39FF14);

  @override
  void paint(Canvas canvas, Size size) {
    final boxPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = _colour;
    final dotPaint = Paint()..color = const Color(0xFFFFEB3B);
    for (final face in faces) {
      final box = Rect.fromLTWH(
        face.box.left * size.width,
        face.box.top * size.height,
        face.box.width * size.width,
        face.box.height * size.height,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(6)),
        boxPaint,
      );
      if (showLandmarks) {
        for (final point in face.landmarks) {
          canvas.drawCircle(
            Offset(point.dx * size.width, point.dy * size.height),
            3,
            dotPaint,
          );
        }
      }
      final label = TextPainter(
        text: TextSpan(
          text: ' ${(face.score * 100).round()} % ',
          style: const TextStyle(
            color: Colors.black,
            backgroundColor: _colour,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, Offset(box.left, box.top - label.height - 2));
      label.dispose();
    }
  }

  @override
  bool shouldRepaint(_FacePainter oldDelegate) =>
      oldDelegate.faces != faces || oldDelegate.showLandmarks != showLandmarks;
}
