// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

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
  late LivePicture picture;

  void _reportFps() => widget.onFps?.call(picture.shownFps.value);

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    picture = LivePicture(widget.camera, widget.size)
      ..onFrame = widget.onFrame
      ..onError = widget.onError;
    picture.shownFps.addListener(_reportFps);
    picture.start();
  }

  @override
  void didUpdateWidget(CameraCorner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.camera != widget.camera || oldWidget.size != widget.size) {
      _stop();
      _start();
    } else {
      picture.onFrame = widget.onFrame;
      picture.onError = widget.onError;
    }
  }

  void _stop() {
    picture.shownFps.removeListener(_reportFps);
    picture.dispose();
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
                LiveView(picture: picture, fit: BoxFit.fill),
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
