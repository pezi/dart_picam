// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the live stream of a [PiCamera].
///
/// Prefer a native flutter-pi texture. If unavailable, decode RGBA frames
/// one at a time and skip frames while the engine is busy.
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

  /// Called about once per second with the submitted frames per second.
  final ValueChanged<double>? onFps;

  /// Called when the stream fails.
  final ValueChanged<Object>? onError;

  @override
  State<PicamPreview> createState() => _PicamPreviewState();
}

class _PicamPreviewState extends State<PicamPreview> {
  StreamSubscription<CameraFrame>? _subscription;
  ui.Image? _image;
  int? _texture;
  Timer? _timer;
  Timer? _restart;
  int _attempts = 0;
  CameraConfig? _attemptConfig;
  final _sinceAttempt = Stopwatch();
  int _width = 0, _height = 0;

  void _detach(PiCamera camera) {
    _timer?.cancel();
    if (_texture != null && !camera.isDisposed) camera.detachPreviewTexture();
    _texture = null;
  }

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
      _detach(oldWidget.camera);
      _subscription?.cancel();
      _listen();
    }
  }

  void _listen() {
    _restart?.cancel();
    _attempts = 0;
    _fpsWatch
      ..reset()
      ..start();
    _shown = 0;
    late final StreamSubscription<CameraFrame> subscription;
    subscription = widget.camera
        .frames(size: widget.size)
        .listen(
          _onFrame,
          onError: (Object error) => widget.onError?.call(error),
          onDone: () => _ended(subscription),
        );
    _subscription = subscription;
  }

  /// The camera could not start, or it was unplugged: tries again.
  void _ended(StreamSubscription<CameraFrame> subscription) {
    if (!mounted || !identical(subscription, _subscription)) return;
    setState(() => _detach(widget.camera));
    _restart = Timer(const Duration(seconds: 3), () {
      if (mounted && !widget.camera.isDisposed) _listen();
    });
  }

  void _onFrame(CameraFrame frame) {
    if (_decoding || !mounted) {
      frame.release();
      return;
    }
    final camera = widget.camera;
    if (!identical(_attemptConfig, camera.activeConfig)) {
      _attemptConfig = camera.activeConfig;
      _attempts = 0;
    }
    if (_texture == null &&
        _attempts < 4 &&
        (_attempts == 0 ||
            _sinceAttempt.elapsed >= Duration(seconds: 1 << _attempts))) {
      _attempts++;
      _sinceAttempt
        ..reset()
        ..start();
      final id = camera.tryCreatePreviewTexture();
      if (id != null) {
        setState(() {
          _texture = id;
          _width = frame.width;
          _height = frame.height;
        });
        var previous = 0;
        _shown = 0;
        _fpsWatch.reset();
        _timer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (camera.isDisposed) return;
          final count = camera.previewTextureFrames;
          if (count == null) return;
          final elapsed = _fpsWatch.elapsedMilliseconds;
          if (elapsed > 0) {
            widget.onFps?.call((count - previous) * 1000 / elapsed);
          }
          previous = count;
          _shown = 0;
          _fpsWatch.reset();
        });
      }
    }
    if (_texture != null) {
      if (camera.previewTextureId != null) {
        frame.release();
        return;
      }
      setState(() => _detach(camera));
      _sinceAttempt.reset();
      _fpsWatch.reset();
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
    _restart?.cancel();
    _detach(widget.camera);
    _subscription?.cancel();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = _texture;
    if (id != null) {
      return FittedBox(
        fit: widget.fit,
        child: SizedBox(
          width: _width.toDouble(),
          height: _height.toDouble(),
          child: Texture(textureId: id, filterQuality: FilterQuality.low),
        ),
      );
    }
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
