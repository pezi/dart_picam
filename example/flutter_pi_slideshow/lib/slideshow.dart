// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'photos.dart';

/// Shows one of the [photos] full size and changes to another one with a
/// transition, see `shaders/transition.frag`.
///
/// Only the current photo and its two neighbours are kept decoded.
class Slideshow extends StatefulWidget {
  const Slideshow({
    super.key,
    this.useShader = true,
    this.shaderScale = 1.0,
    this.duration = const Duration(milliseconds: 900),
    this.onChanged,
  });

  /// `false` uses a plain slide and cross-fade instead of the shader.
  final bool useShader;

  /// Resolution of the shader transition relative to the screen. 0.5 runs
  /// the shader for a quarter of the pixels and magnifies the result, which
  /// is faster on a slow graphics processor and a little softer.
  final double shaderScale;

  /// Length of a transition.
  final Duration duration;

  /// Called with the index of the new photo when a transition starts.
  final ValueChanged<int>? onChanged;

  @override
  State<Slideshow> createState() => SlideshowState();
}

class SlideshowState extends State<Slideshow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late final Animation<double> _progress = CurvedAnimation(
    parent: _animation,
    curve: Curves.easeInOutCubic,
  );
  final Map<int, ui.Image> _images = {};
  final Set<int> _loading = {};
  ui.FragmentProgram? _program;
  ui.FragmentShader? _shader;
  int _index = 0;
  int _from = 0;
  int _direction = 1;
  int _decodeWidth = 1920;
  bool _disposed = false;

  /// Index of the photo on show, or of the one coming in.
  int get index => _index;

  /// Whether a transition is running.
  bool get isChanging => _animation.isAnimating;

  /// Whether the shader is in use; `false` after it failed to load too.
  bool get usesShader => _shader != null;

  @override
  void initState() {
    super.initState();
    _animation.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _animation.value = 0;
        setState(() => _from = _index);
        _preload();
      }
    });
    if (widget.useShader) {
      _loadShader();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final view = View.of(context);
    final width = view.physicalSize.width.round();
    _decodeWidth = width <= 0 ? 1920 : width.clamp(640, 1920);
    _preload();
  }

  Future<void> _loadShader() async {
    try {
      final program = await ui.FragmentProgram.fromAsset(
        'shaders/transition.frag',
      );
      if (_disposed) {
        return;
      }
      setState(() {
        _program = program;
        _shader = program.fragmentShader();
      });
    } catch (e) {
      debugPrint('no transition shader, using the simple transition: $e');
    }
  }

  /// Decodes the current photo and its neighbours, frees the others.
  void _preload() {
    final wanted = {
      _index,
      _from,
      (_index + 1) % photos.length,
      (_index - 1) % photos.length,
    };
    for (final i in _images.keys.toList()) {
      if (!wanted.contains(i)) {
        _images.remove(i)!.dispose();
      }
    }
    for (final i in wanted) {
      if (!_images.containsKey(i) && _loading.add(i)) {
        _load(i);
      }
    }
  }

  Future<void> _load(int i) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromAsset(photos[i].asset);
      final codec = await ui.instantiateImageCodecFromBuffer(
        buffer,
        targetWidth: _decodeWidth,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (_disposed) {
        frame.image.dispose();
        return;
      }
      setState(() => _images[i] = frame.image);
    } catch (e) {
      debugPrint('cannot load ${photos[i].asset}: $e');
    } finally {
      _loading.remove(i);
    }
  }

  /// Changes to the next photo. Returns `false` while a transition is
  /// running or the photo is not loaded yet.
  bool next() => _change(1);

  /// Changes to the previous photo.
  bool previous() => _change(-1);

  bool _change(int direction) {
    final target = (_index + direction) % photos.length;
    if (_animation.isAnimating || !_images.containsKey(target)) {
      return false;
    }
    setState(() {
      _from = _index;
      _index = target;
      _direction = direction;
    });
    _animation.forward(from: 0);
    widget.onChanged?.call(target);
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    _animation.dispose();
    _shader?.dispose();
    for (final image in _images.values) {
      image.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // keeps the program alive as long as its shader
    assert(_shader == null || _program != null);
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _SlidePainter(
          from: _images[_from],
          to: _images[_index],
          direction: _direction,
          shader: _shader,
          shaderScale: widget.shaderScale.clamp(0.25, 1.0),
          progress: _progress,
        ),
      ),
    );
  }
}

class _SlidePainter extends CustomPainter {
  _SlidePainter({
    required this.from,
    required this.to,
    required this.direction,
    required this.shader,
    required this.shaderScale,
    required this.progress,
  }) : super(repaint: progress);

  final ui.Image? from;
  final ui.Image? to;
  final int direction;
  final ui.FragmentShader? shader;
  final double shaderScale;
  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final from = this.from;
    final to = this.to;
    final p = progress.value;
    if (to == null) {
      canvas.drawRect(rect, Paint()..color = Colors.black);
      return;
    }
    if (from == null || identical(from, to) || p <= 0) {
      _cover(canvas, rect, from ?? to, 1);
      return;
    }
    final shader = this.shader;
    if (shader != null) {
      // the size the shader runs at
      final width = (size.width * shaderScale).ceilToDouble();
      final height = (size.height * shaderScale).ceilToDouble();
      shader
        ..setFloat(0, width)
        ..setFloat(1, height)
        ..setFloat(2, p)
        ..setFloat(3, direction.toDouble())
        ..setFloat(4, from.width.toDouble())
        ..setFloat(5, from.height.toDouble())
        ..setFloat(6, to.width.toDouble())
        ..setFloat(7, to.height.toDouble())
        ..setImageSampler(0, from)
        ..setImageSampler(1, to);
      if (shaderScale >= 1) {
        canvas.drawRect(rect, Paint()..shader = shader);
        return;
      }
      // at a lower resolution: into an image first, which is then magnified
      final recorder = ui.PictureRecorder();
      Canvas(
        recorder,
      ).drawRect(Rect.fromLTWH(0, 0, width, height), Paint()..shader = shader);
      final picture = recorder.endRecording();
      final small = picture.toImageSync(width.toInt(), height.toInt());
      picture.dispose();
      canvas.drawImageRect(
        small,
        Rect.fromLTWH(0, 0, width, height),
        rect,
        Paint()..filterQuality = FilterQuality.low,
      );
      small.dispose();
      return;
    }
    // without shader: the old photo slides out and fades
    _cover(canvas, rect, to, 1);
    canvas.save();
    canvas.clipRect(rect);
    canvas.translate(-direction * p * size.width * 0.3, 0);
    _cover(canvas, rect, from, 1 - p);
    canvas.restore();
  }

  void _cover(Canvas canvas, Rect rect, ui.Image image, double opacity) {
    paintImage(
      canvas: canvas,
      rect: rect,
      image: image,
      fit: BoxFit.cover,
      opacity: opacity,
      filterQuality: FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(_SlidePainter old) =>
      old.from != from ||
      old.to != to ||
      old.direction != direction ||
      old.shader != shader;
}
