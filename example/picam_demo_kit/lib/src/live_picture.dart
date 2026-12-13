// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';

/// The live picture of the camera as images for [LiveView].
///
/// The camera stream runs between [start] and [stop]. The newest picture is
/// in [image]; it is replaced, and the old one disposed, with every frame.
class LivePicture {
  LivePicture(this.camera, this.size, {this.fps});

  final PiCamera camera;

  /// Size of the frames requested from the camera.
  final Resolution size;

  /// Frames per second requested, `null` for the camera's choice.
  final double? fps;

  /// The newest picture, `null` before the first frame.
  final ValueNotifier<ui.Image?> image = ValueNotifier(null);

  /// Displayed frames per second, updated about once per second.
  final ValueNotifier<double> shownFps = ValueNotifier(0);

  /// Called with every frame while it is valid, before it is shown. The
  /// frame is released by this class; do not keep it.
  void Function(CameraFrame frame)? onFrame;

  /// Optional RGBA replacement for frames about to be displayed. Its size
  /// must match the camera frame. The callback never owns the input frame.
  Uint8List Function(CameraFrame frame)? render;

  /// Called when the stream fails.
  void Function(Object error)? onError;

  StreamSubscription<CameraFrame>? _subscription;
  bool _decoding = false;
  bool _disposed = false;
  int _shown = 0;
  final Stopwatch _watch = Stopwatch();

  /// Number of pictures shown since the first [start].
  int total = 0;

  bool get isRunning => _subscription != null;

  void start() {
    if (_subscription != null || _disposed) {
      return;
    }
    _shown = 0;
    _watch
      ..reset()
      ..start();
    _subscription = camera
        .frames(size: size, fps: fps)
        .listen(_onFrame, onError: (Object e) => onError?.call(e));
  }

  Future<void> stop() async {
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
  }

  void _onFrame(CameraFrame frame) {
    if (_subscription == null) {
      frame.release();
      return;
    }
    try {
      onFrame?.call(frame);
    } catch (e) {
      onError?.call(e);
    }
    if (_decoding) {
      // still busy with the previous frame: do not show this one
      frame.release();
      return;
    }
    final Uint8List pixels;
    try {
      pixels = render?.call(frame) ?? frame.pixels;
      if (pixels.length != frame.width * frame.height * 4) {
        throw StateError('Wrong RGBA image size');
      }
    } catch (e) {
      frame.release();
      onError?.call(e);
      return;
    }
    _decoding = true;
    ui.decodeImageFromPixels(
      pixels,
      frame.width,
      frame.height,
      ui.PixelFormat.rgba8888,
      (ui.Image next) {
        // the engine has its own copy of the pixels now
        frame.release();
        _decoding = false;
        if (_disposed) {
          next.dispose();
          return;
        }
        final previous = image.value;
        image.value = next;
        previous?.dispose();
        total++;
        _shown++;
        final elapsed = _watch.elapsedMilliseconds;
        if (elapsed >= 1000) {
          shownFps.value = _shown * 1000 / elapsed;
          _shown = 0;
          _watch
            ..reset()
            ..start();
        }
      },
    );
  }

  Future<void> dispose() async {
    _disposed = true;
    await stop();
    image.value?.dispose();
    image.value = null;
  }
}

/// Shows a [LivePicture].
class LiveView extends StatelessWidget {
  const LiveView({
    super.key,
    required this.picture,
    this.fit = BoxFit.cover,
    this.mirror = false,
    this.colorFilter,
  });

  final LivePicture picture;
  final BoxFit fit;
  final bool mirror;
  final ColorFilter? colorFilter;

  @override
  Widget build(BuildContext context) {
    Widget view = ValueListenableBuilder<ui.Image?>(
      valueListenable: picture.image,
      builder: (context, image, _) => image == null
          ? const ColoredBox(color: Colors.black)
          : RawImage(image: image, fit: fit, filterQuality: FilterQuality.low),
    );
    if (mirror) {
      view = Transform.flip(flipX: true, child: view);
    }
    if (colorFilter != null) {
      view = ColorFiltered(colorFilter: colorFilter!, child: view);
    }
    return RepaintBoundary(child: SizedBox.expand(child: view));
  }
}
