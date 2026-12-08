// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';

import 'filters.dart';

/// The live picture of the camera as images for [LiveView].
///
/// The camera runs between [start] and [stop]. The newest picture is in
/// [image]; it is replaced, and the old one disposed, with every frame.
class LivePicture {
  LivePicture(this.camera, this.size);

  final PiCamera camera;

  /// Size of the frames requested from the camera.
  final Resolution size;

  /// The newest picture, `null` before the first frame.
  final ValueNotifier<ui.Image?> image = ValueNotifier(null);

  /// Displayed frames per second, updated about once per second.
  final ValueNotifier<double> fps = ValueNotifier(0);

  /// Called when the stream fails.
  ValueChanged<Object>? onError;

  StreamSubscription<CameraFrame>? _subscription;
  bool _decoding = false;
  bool _disposed = false;
  int _shown = 0;
  final Stopwatch _fpsWatch = Stopwatch();

  /// Number of pictures shown since [start].
  int total = 0;

  bool get isRunning => _subscription != null;

  void start() {
    if (_subscription != null || _disposed) {
      return;
    }
    _shown = 0;
    _fpsWatch
      ..reset()
      ..start();
    _subscription = camera
        .frames(size: size)
        .listen(_onFrame, onError: (Object error) => onError?.call(error));
  }

  Future<void> stop() async {
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
  }

  void _onFrame(CameraFrame frame) {
    if (_decoding || _subscription == null) {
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
        final elapsed = _fpsWatch.elapsedMilliseconds;
        if (elapsed >= 1000) {
          fps.value = _shown * 1000 / elapsed;
          _shown = 0;
          _fpsWatch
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

/// Shows a [LivePicture], cropped to fill its box, optionally mirrored and
/// with a [filter].
class LiveView extends StatelessWidget {
  const LiveView({
    super.key,
    required this.picture,
    this.filter,
    this.mirror = true,
  });

  final LivePicture picture;
  final PhotoFilter? filter;
  final bool mirror;

  @override
  Widget build(BuildContext context) {
    Widget view = ValueListenableBuilder<ui.Image?>(
      valueListenable: picture.image,
      builder: (context, image, _) => image == null
          ? const ColoredBox(color: Colors.black)
          : RawImage(
              image: image,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.low,
            ),
    );
    if (mirror) {
      view = Transform.flip(flipX: true, child: view);
    }
    final filter = this.filter;
    if (filter != null && !filter.isIdentity) {
      view = ColorFiltered(
        colorFilter: ColorFilter.matrix(filter.flutterMatrix),
        child: view,
      );
    }
    return RepaintBoundary(child: SizedBox.expand(child: view));
  }
}
