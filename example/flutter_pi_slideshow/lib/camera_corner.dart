// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';

import 'swipe_tracker.dart';

/// The small live picture of the camera, with the path of the hand and an
/// arrow for the last swipe drawn on top.
class CameraCorner extends StatefulWidget {
  const CameraCorner({
    super.key,
    required this.camera,
    this.size = const Resolution(320, 240),
    this.trail = const [],
    this.swipe,
    this.onFrame,
    this.onFps,
    this.onError,
  });

  /// The camera to show.
  final PiCamera camera;

  /// Size of the frames requested from the camera.
  final Resolution size;

  /// The movement being followed, in relative coordinates.
  final List<Offset> trail;

  /// The swipe to show an arrow for, if any.
  final Swipe? swipe;

  /// Called with every frame while it is still valid. The frame is released
  /// by this widget; do not keep it.
  final ValueChanged<CameraFrame>? onFrame;

  /// Called about once per second with the displayed frames per second.
  final ValueChanged<double>? onFps;

  /// Called when the stream fails.
  final ValueChanged<Object>? onError;

  @override
  State<CameraCorner> createState() => _CameraCornerState();
}

class _CameraCornerState extends State<CameraCorner> {
  StreamSubscription<CameraFrame>? _subscription;
  ui.Image? _image;
  bool _decoding = false;
  int _shown = 0;
  final Stopwatch _fpsWatch = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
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
        _shown++;
        final elapsed = _fpsWatch.elapsedMilliseconds;
        if (elapsed >= 1000) {
          widget.onFps?.call(_shown * 1000 / elapsed);
          _shown = 0;
          _fpsWatch
            ..reset()
            ..start();
        }
      },
    );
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
    return AspectRatio(
      aspectRatio: widget.size.aspectRatio,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white70, width: 2),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 16)],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: RepaintBoundary(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (image == null)
                  const ColoredBox(color: Colors.black)
                else
                  RawImage(
                    image: image,
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.low,
                  ),
                CustomPaint(painter: _TrailPainter(widget.trail)),
                if (widget.swipe != null)
                  Center(
                    child: Icon(
                      switch (widget.swipe!) {
                        Swipe.left => Icons.arrow_back_rounded,
                        Swipe.right => Icons.arrow_forward_rounded,
                        Swipe.up => Icons.arrow_upward_rounded,
                      },
                      size: 96,
                      color: const Color(0xFF39FF14),
                      shadows: const [
                        Shadow(color: Colors.black, blurRadius: 12),
                      ],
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

class _TrailPainter extends CustomPainter {
  _TrailPainter(this.trail);

  final List<Offset> trail;

  @override
  void paint(Canvas canvas, Size size) {
    if (trail.isEmpty) {
      return;
    }
    final paint = Paint()..color = const Color(0xFFFFEB3B);
    final line = Paint()
      ..color = const Color(0xB3FFEB3B)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    Offset? last;
    for (final point in trail) {
      final offset = Offset(point.dx * size.width, point.dy * size.height);
      if (last != null) {
        canvas.drawLine(last, offset, line);
      }
      last = offset;
    }
    canvas.drawCircle(last!, 6, paint);
  }

  @override
  bool shouldRepaint(_TrailPainter old) => true;
}
