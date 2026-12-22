// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';

/// A live preview with an optional CPU frame consumer. Flutter displays a
/// texture while the camera pixels are unchanged, including under overlays.
class LivePicture {
  LivePicture(this.camera, this.size, {this.fps});

  final PiCamera camera;
  final Resolution size;
  final double? fps;

  /// The pause before a preview that failed is started again.
  static const retryDelay = Duration(seconds: 3);
  final image = ValueNotifier<ui.Image?>(null);
  final texture = ValueNotifier<({int id, int width, int height})?>(null);
  final shownFps = ValueNotifier<double>(0);

  /// Borrowed for this call only. Changing the listener also updates the
  /// native delivery mode, even when the GPU is the only consumer.
  void Function(CameraFrame)? _onFrame;
  set onFrame(void Function(CameraFrame)? value) {
    final needed = _needsPixels;
    _onFrame = value;
    if (needed != _needsPixels) _syncDelivery();
  }

  /// Return frame.pixels unchanged for live preview, or a separate buffer
  /// for a processed image. Only the latter needs decoding in Flutter.
  Uint8List Function(CameraFrame)? _render;
  set render(Uint8List Function(CameraFrame)? value) {
    final needed = _needsPixels;
    _render = value;
    if (needed != _needsPixels) _syncDelivery();
  }

  void Function(Object error)? onError;
  StreamSubscription<CameraFrame>? _subscription;
  bool _decoding = false;
  bool _disposed = false;
  int _generation = 0;
  int _total = 0;
  int _shown = 0;
  final _watch = Stopwatch();
  final _retry = Stopwatch();
  int _attempts = 0;
  CameraConfig? _config;
  Timer? _timer;
  Timer? _restart;
  Completer<ui.Image>? _snapshot;

  bool get isRunning => _subscription != null;
  int get total => _total + _submitted;
  int get _submitted => texture.value == null || camera.isDisposed
      ? 0
      : camera.previewTextureFrames ?? _shown;

  void start() {
    if (isRunning || _disposed) return;
    _restart?.cancel();
    _resetRate();
    _attempts = 0;
    late final StreamSubscription<CameraFrame> subscription;
    subscription = camera
        .frames(size: size, fps: fps)
        .listen(
          _receive,
          onError: (Object e) => onError?.call(e),
          onDone: () => _ended(subscription),
        );
    _subscription = subscription;
  }

  /// The camera ended the stream: it could not start, or it was unplugged.
  /// Tries again after [retryDelay] until [stop] is called.
  void _ended(StreamSubscription<CameraFrame> subscription) {
    if (!identical(subscription, _subscription)) return;
    _subscription = null;
    _generation++;
    _detach();
    _snapshot?.completeError(StateError('Preview stopped'));
    _snapshot = null;
    if (_disposed || camera.isDisposed) return;
    _restart = Timer(retryDelay, () {
      if (!camera.isDisposed) start();
    });
  }

  Future<void> stop() async {
    _restart?.cancel();
    final subscription = _subscription;
    _subscription = null;
    _generation++;
    _detach();
    _snapshot?.completeError(StateError('Preview stopped'));
    _snapshot = null;
    await subscription?.cancel();
  }

  void _resetRate() {
    _shown = 0;
    _watch
      ..reset()
      ..start();
  }

  bool get _needsPixels =>
      _onFrame != null || _render != null || _snapshot != null;

  void _syncDelivery() {
    if (texture.value != null &&
        !camera.isDisposed &&
        !camera.setTextureMode(deliverFrames: _needsPixels)) {
      _detach();
    }
  }

  void _attach(CameraFrame frame) {
    if (!identical(_config, camera.activeConfig)) {
      _config = camera.activeConfig;
      _attempts = 0;
    }
    if (_attempts >= 4 ||
        (_attempts > 0 && _retry.elapsed < Duration(seconds: 1 << _attempts))) {
      return;
    }
    _attempts++;
    _retry
      ..reset()
      ..start();
    final id = camera.tryCreatePreviewTexture();
    if (id == null) return;
    if (!camera.setTextureMode(deliverFrames: _needsPixels)) {
      camera.detachPreviewTexture();
      return;
    }
    _resetRate();
    texture.value = (id: id, width: frame.width, height: frame.height);
    image.value?.dispose();
    image.value = null;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (camera.isDisposed) return;
      final count = _submitted;
      final elapsed = _watch.elapsedMilliseconds;
      final delta = count - _shown;
      _shown = count;
      _watch.reset();
      if (elapsed > 0) shownFps.value = delta * 1000 / elapsed;
    });
  }

  void _detach() {
    if (texture.value == null) return;
    _timer?.cancel();
    _total += _submitted;
    if (!camera.isDisposed) camera.detachPreviewTexture();
    texture.value = null;
    _retry.reset();
    _resetRate();
  }

  /// Caller owns the result. A texture-only stream needs CPU pixels for
  /// just one frame to freeze, sample, annotate or save a live picture.
  Future<ui.Image> snapshot() async {
    final visible = image.value;
    if (visible != null) return visible.clone();
    if (!isRunning || _snapshot != null) {
      throw StateError('Preview unavailable');
    }
    final pending = _snapshot = Completer<ui.Image>();
    _syncDelivery();
    try {
      return await pending.future.timeout(const Duration(seconds: 5));
    } finally {
      if (identical(_snapshot, pending)) {
        _snapshot = null;
        _syncDelivery();
      }
    }
  }

  void _receive(CameraFrame frame) {
    var decoding = false;
    try {
      if (!isRunning || camera.isDisposed) return;
      try {
        _onFrame?.call(frame);
      } catch (e) {
        onError?.call(e);
      }
      if (!isRunning || _decoding) return;
      final pixels = _render?.call(frame) ?? frame.pixels;
      if (pixels.length != frame.width * frame.height * 4) {
        throw StateError('Wrong RGBA image size');
      }
      if (!identical(pixels, frame.pixels)) {
        // A live texture would hide the effect, delay or reference image.
        _detach();
        _attempts = 0;
      } else if (texture.value == null) {
        _attach(frame);
      } else if (camera.previewTextureId == null) {
        _detach();
      }
      final pending = _snapshot;
      if (texture.value != null && pending == null) return;
      final generation = _generation;
      ui.decodeImageFromPixels(
        pixels,
        frame.width,
        frame.height,
        ui.PixelFormat.rgba8888,
        (next) {
          frame.release();
          _decoding = false;
          if (_disposed || generation != _generation) {
            next.dispose();
            return;
          }
          if (pending != null && identical(pending, _snapshot)) {
            _snapshot = null;
            pending.complete(next.clone());
            _syncDelivery();
          }
          if (texture.value != null) {
            next.dispose();
            return;
          }
          final previous = image.value;
          image.value = next;
          previous?.dispose();
          _total++;
          _shown++;
          final elapsed = _watch.elapsedMilliseconds;
          if (elapsed >= 1000) {
            shownFps.value = _shown * 1000 / elapsed;
            _resetRate();
          }
        },
      );
      decoding = _decoding = true;
    } catch (e) {
      onError?.call(e);
    } finally {
      if (!decoding) frame.release();
    }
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
    Widget view = ValueListenableBuilder(
      valueListenable: picture.texture,
      builder: (context, texture, _) {
        if (texture != null) {
          return FittedBox(
            fit: fit,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: texture.width.toDouble(),
              height: texture.height.toDouble(),
              child: Texture(
                textureId: texture.id,
                filterQuality: FilterQuality.low,
              ),
            ),
          );
        }
        return ValueListenableBuilder(
          valueListenable: picture.image,
          builder: (context, image, _) => image == null
              ? const ColoredBox(color: Colors.black)
              : RawImage(
                  image: image,
                  fit: fit,
                  filterQuality: FilterQuality.low,
                ),
        );
      },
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
