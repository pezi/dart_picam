// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dart_picam/dart_picam.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'avi_writer.dart';
import 'env.dart';

/// Lets an app use itself: touch events at the places of its widgets,
/// checks with a log line each, screenshots, and an exit code at the end.
///
/// An app starts it when `PICAM_DEMO_SELFTEST` holds the path for the
/// screenshots, see [SelfTest.start].
///
/// With `PICAM_DEMO_SELFTEST_TOUCH=20` the test does not send the touch
/// events itself. It says where to tap and waits up to 20 seconds for the
/// touch screen, so that the events take the way of a finger: through the
/// kernel, flutter-pi and the Flutter engine. `tool/virtual_touch.py` is a
/// touch screen that reads the log and taps.
class SelfTest {
  SelfTest(this.screenshotPath, this.boundary) {
    SchedulerBinding.instance.addPersistentFrameCallback((_) => frames++);
  }

  /// Runs [body] after the first frame if `PICAM_DEMO_SELFTEST` is set,
  /// then disposes [camera] and exits: with 0 if no check failed.
  ///
  /// [boundary] is the key of a `RepaintBoundary` around the whole screen.
  static void start(
    GlobalKey boundary,
    PiCamera camera,
    Future<void> Function(SelfTest test) body,
  ) {
    final path = demoEnv('SELFTEST');
    if (path == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final test = SelfTest(path, boundary);
      try {
        await body(test);
      } catch (e, stack) {
        test.failed = true;
        test.log('ERROR: $e\n$stack');
      }
      try {
        await camera.dispose();
      } catch (e) {
        test.log('camera: $e');
      }
      test.log(test.failed ? 'FAILED' : 'PASSED');
      exit(test.failed ? 1 : 0);
    });
  }

  final String screenshotPath;
  final GlobalKey boundary;
  bool failed = false;

  /// Frames drawn by Flutter; set it to 0 to count from there.
  int frames = 0;
  int _pointer = 100;

  /// How long [tap] waits for a finger on the touch screen; 0 if the test
  /// sends the touch events itself.
  final int touchSeconds = demoInt('SELFTEST_TOUCH', 0, max: 600);

  void log(String message) => stdout.writeln('SELFTEST: $message');

  void check(bool ok, String what) {
    log('${ok ? 'ok' : 'FAILED'}: $what');
    failed = failed || !ok;
  }

  Future<void> pause(int milliseconds) =>
      Future<void>.delayed(Duration(milliseconds: milliseconds));

  /// The element of the widget with `ValueKey(key)`, if it is on screen.
  Element? find(String key) {
    Element? found;
    void visit(Element element) {
      if (found != null) {
        return;
      }
      if (element.widget.key == ValueKey(key)) {
        found = element;
        return;
      }
      element.visitChildren(visit);
    }

    WidgetsBinding.instance.rootElement!.visitChildren(visit);
    return found;
  }

  /// The place of the widget with [key] on the screen.
  Rect rectOf(String key) {
    final box = find(key)?.renderObject as RenderBox?;
    if (box == null) {
      throw StateError('nothing with the key "$key" is on the screen');
    }
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// A finger on the widget with [key], through the normal hit test: in
  /// its centre, or at the fractions [fx] and [fy] of its width and height.
  Future<void> tap(
    String key, {
    double fx = 0.5,
    double fy = 0.5,
    int hold = 50,
    int after = 150,
  }) async {
    // like a guest who scrolls to what is not on the screen
    final element = find(key);
    if (element != null && Scrollable.maybeOf(element) != null) {
      await Scrollable.ensureVisible(element, alignment: 0.5);
      await pause(100);
    }
    final rect = rectOf(key);
    final position = rect.topLeft + Offset(rect.width * fx, rect.height * fy);
    if (touchSeconds > 0) {
      await _waitForFinger(key, position);
      await pause(after);
      return;
    }
    final id = _pointer++;
    GestureBinding.instance.handlePointerEvent(
      PointerDownEvent(
        pointer: id,
        position: position,
        kind: PointerDeviceKind.touch,
      ),
    );
    await pause(hold);
    GestureBinding.instance.handlePointerEvent(
      PointerUpEvent(
        pointer: id,
        position: position,
        kind: PointerDeviceKind.touch,
      ),
    );
    await pause(after);
  }

  /// Says where to tap, in pixels of the screen as a touch screen reports
  /// them, and waits until a finger was down and is up again.
  Future<void> _waitForFinger(String key, Offset position) async {
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final ratio = view.devicePixelRatio;
    final up = Completer<Offset>();
    void route(PointerEvent event) {
      if (event is PointerUpEvent && !up.isCompleted) {
        up.complete(event.position);
      }
    }

    GestureBinding.instance.pointerRouter.addGlobalRoute(route);
    log(
      'touch: tap "$key" now, at ${(position.dx * ratio).round()},'
      '${(position.dy * ratio).round()} of '
      '${view.physicalSize.width.round()}x'
      '${view.physicalSize.height.round()}; waiting $touchSeconds seconds',
    );
    try {
      final where = await up.future.timeout(Duration(seconds: touchSeconds));
      log(
        'touch: a finger was at ${(where.dx * ratio).round()},'
        '${(where.dy * ratio).round()}',
      );
    } on TimeoutException {
      check(false, 'touch: a finger on "$key" within $touchSeconds seconds');
    } finally {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(route);
    }
  }

  /// Waits until [condition] holds; throws after [seconds].
  Future<void> until(
    bool Function() condition,
    String what, {
    int seconds = 30,
  }) async {
    final watch = Stopwatch()..start();
    while (!condition()) {
      if (watch.elapsed.inSeconds >= seconds) {
        throw TimeoutException('waited $seconds s for: $what');
      }
      await pause(50);
    }
  }

  /// `/tmp/shot.png` and `review` give `/tmp/shot_review.png`.
  String pathFor(String suffix) => screenshotPath.endsWith('.png')
      ? '${screenshotPath.substring(0, screenshotPath.length - 4)}_$suffix.png'
      : '${screenshotPath}_$suffix';

  /// Saves what is on the screen as a PNG file.
  Future<void> screenshot(String suffix) async {
    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await render.toImage();
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File(pathFor(suffix)).writeAsBytesSync(png!.buffer.asUint8List());
    log('screenshot ${pathFor(suffix)} ${image.width}x${image.height}');
    image.dispose();
  }

  /// Width and height of a JPEG file, from its header. (Decoding it with
  /// Flutter would give at most the largest texture of the GPU, 2048 pixels
  /// on a Raspberry Pi 3.)
  String imageSize(String path) {
    final size = jpegSize(File(path).readAsBytesSync());
    return '${size.width}x${size.height}';
  }
}
