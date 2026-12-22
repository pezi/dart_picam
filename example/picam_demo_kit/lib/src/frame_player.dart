// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Plays JPEG files as a film, at [fps] frames per second.
///
/// The images are decoded one after the other at [decodeWidth]. When the
/// device is too slow for [fps], frames are left out and the film keeps its
/// speed. An image that cannot be read is left out as well.
class FramePlayer extends StatefulWidget {
  const FramePlayer({
    super.key,
    required this.frames,
    required this.fps,
    this.decodeWidth = 640,
    this.loop = true,
    this.onFrame,
    this.onDone,
  });

  /// The paths of the images, in order.
  final List<String> frames;
  final double fps;
  final int decodeWidth;
  final bool loop;

  /// Called with the index of every frame that is shown.
  final ValueChanged<int>? onFrame;

  /// Called at the end of a film that does not [loop].
  final VoidCallback? onDone;

  @override
  State<FramePlayer> createState() => FramePlayerState();
}

class FramePlayerState extends State<FramePlayer> {
  ui.Image? _image;
  int _generation = 0;

  /// Frames shown and frames left out since the film started.
  int shown = 0;
  int skipped = 0;

  @override
  void initState() {
    super.initState();
    _play();
  }

  @override
  void didUpdateWidget(FramePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.frames != widget.frames || oldWidget.fps != widget.fps) {
      _play();
    }
  }

  Future<ui.Image> _decode(String path) async {
    final bytes = await File(path).readAsBytes();
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: widget.decodeWidth,
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  Future<void> _play() async {
    final generation = ++_generation;
    final frames = widget.frames;
    final micros = 1000000 / widget.fps;
    shown = 0;
    skipped = 0;
    if (frames.isEmpty) {
      return;
    }
    final watch = Stopwatch()..start();
    var index = 0;
    for (;;) {
      ui.Image? image;
      try {
        image = await _decode(frames[index]);
      } catch (e) {
        // damaged by a power cut, or deleted
        debugPrint('cannot show ${frames[index]}: $e');
      }
      if (!mounted || generation != _generation) {
        image?.dispose();
        return;
      }
      final due = (index * micros).round() - watch.elapsedMicroseconds;
      if (due > 0) {
        await Future<void>.delayed(Duration(microseconds: due));
        if (!mounted || generation != _generation) {
          image?.dispose();
          return;
        }
      }
      if (image == null) {
        skipped++;
      } else {
        final previous = _image;
        setState(() => _image = image);
        previous?.dispose();
        shown++;
        widget.onFrame?.call(index);
      }
      // the next frame, or a later one when decoding took too long
      var next = (watch.elapsedMicroseconds / micros).floor() + 1;
      if (next <= index) {
        next = index + 1;
      }
      if (next > frames.length) {
        next = frames.length;
      }
      skipped += next - index - 1;
      if (next >= frames.length) {
        final rest =
            (frames.length * micros).round() - watch.elapsedMicroseconds;
        if (rest > 0) {
          await Future<void>.delayed(Duration(microseconds: rest));
        }
        if (!mounted || generation != _generation) {
          return;
        }
        if (!widget.loop) {
          widget.onDone?.call();
          return;
        }
        watch
          ..reset()
          ..start();
        next = 0;
      }
      index = next;
    }
  }

  @override
  void dispose() {
    _generation++;
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _image == null
      ? const ColoredBox(color: Colors.black)
      : RawImage(image: _image, fit: BoxFit.contain);
}
