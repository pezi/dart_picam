// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the live stream of a [PiCamera].
///
/// flutter-pi has no way to hand a camera buffer to Flutter as a texture
/// from Dart, so every frame is turned into a `ui.Image`: one copy of the
/// RGBA pixels into the engine plus the upload to the GPU. Frames arriving
/// while the previous one is still being prepared are skipped, so a slow
/// device shows a lower frame rate instead of a growing delay.
class PicamPreview extends StatefulWidget {
  const PicamPreview({
    super.key,
    required this.camera,
    this.size = Resolution.vga,
    this.fit = BoxFit.contain,
    this.onFps,
    this.onError,
  });

  /// The camera to show.
  final PiCamera camera;

  /// Size of the frames requested from the camera.
  final Resolution size;

  /// How the image is fitted into the widget.
  final BoxFit fit;

  /// Called about once per second with the displayed frames per second.
  final ValueChanged<double>? onFps;

  /// Called when the stream fails.
  final ValueChanged<Object>? onError;

  @override
  State<PicamPreview> createState() => _PicamPreviewState();
}

class _PicamPreviewState extends State<PicamPreview> {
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
  void didUpdateWidget(PicamPreview oldWidget) {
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
    if (_decoding || !mounted) {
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
    return RawImage(
      image: image,
      fit: widget.fit,
      filterQuality: FilterQuality.low,
    );
  }
}
