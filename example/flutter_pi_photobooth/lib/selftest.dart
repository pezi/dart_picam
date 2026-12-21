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

import 'booth_page.dart';
import 'email_address.dart';
import 'fake_smtp.dart';
import 'mail_sender.dart';
import 'photo_processor.dart';
import 'screens/email_screen.dart';

/// Uses the photobooth as a guest would, with touch events at the places
/// of the buttons, and checks what happens: a photo with a look, the
/// address typed on the keyboard, the mail (to a mail server inside this
/// program that delivers nothing), and a sheet of four photos.
///
/// Screenshots are saved as [screenshotPath] with a suffix per screen. The
/// process exits with 0 when everything worked.
///
/// With `PICAM_DEMO_SELFTEST_TOUCH=20` the test does not send the touch
/// events itself: it says where to tap and waits up to 20 seconds for the
/// touch screen, as the self tests of picam_demo_kit do (see
/// `tool/virtual_touch.py` there).
Future<void> runSelfTest(
  BoothPageState page,
  PiCamera camera,
  String screenshotPath,
) async {
  void log(String message) => stdout.writeln('SELFTEST: $message');
  var failed = false;
  void check(bool ok, String what) {
    log('${ok ? 'ok' : 'FAILED'}: $what');
    failed = failed || !ok;
  }

  var pointer = 100;
  final touchSeconds =
      (int.tryParse(Platform.environment['PICAM_DEMO_SELFTEST_TOUCH'] ?? '') ??
              0)
          .clamp(0, 600);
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

  Future<void> pause(int milliseconds) =>
      Future<void>.delayed(Duration(milliseconds: milliseconds));

  /// A finger on the widget with [key], through the normal hit test.
  Future<void> tap(String key, {int hold = 50, int after = 120}) async {
    final box = find(key)?.renderObject as RenderBox?;
    if (box == null) {
      throw StateError('nothing with the key "$key" is on the screen');
    }
    final position = box.localToGlobal(box.size.center(Offset.zero));
    if (touchSeconds > 0) {
      // in pixels of the screen, as a touch screen reports a finger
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
      await pause(after);
      return;
    }
    final id = pointer++;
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

  String path(String suffix) => screenshotPath.endsWith('.png')
      ? '${screenshotPath.substring(0, screenshotPath.length - 4)}_$suffix.png'
      : '${screenshotPath}_$suffix';

  Future<void> screenshot(String suffix) async {
    final boundary =
        page.screenKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path(suffix)).writeAsBytesSync(png!.buffer.asUint8List());
    log('screenshot ${path(suffix)} ${image.width}x${image.height}');
    image.dispose();
  }

  Future<String> sizeOf(BoothPhoto photo) async {
    final codec = await ui.instantiateImageCodec(photo.jpeg);
    final frame = await codec.getNextFrame();
    final size = '${frame.image.width}x${frame.image.height}';
    frame.image.dispose();
    codec.dispose();
    return size;
  }

  // frames drawn by Flutter, to see whether the screen stays fluid
  var frames = 0;
  SchedulerBinding.instance.addPersistentFrameCallback((_) => frames++);

  final server = await FakeSmtpServer.start();
  try {
    final model = camera.info.model;
    log(
      'camera $model, OpenCV $openCvVersion, live picture '
      '${page.picture.size}, photos ${page.widget.settings.photoSize}',
    );
    page.mail = MailConfig(
      host: '127.0.0.1',
      port: server.port,
      allowInsecure: true,
      from: 'photobooth@example.com',
    );

    // 1. the live picture
    await until(() => page.picture.total > 0, 'the first picture');
    await pause(3000);
    final liveFps = page.picture.shownFps.value;
    check(liveFps > 10, 'live picture at ${liveFps.toStringAsFixed(1)} fps');
    await screenshot('start');

    // 2. one photo with a look
    await tap('filter-sepia');
    check(page.filter.id == 'sepia', 'tap on a look selects it');
    await pause(400);
    await screenshot('filter');
    var watch = Stopwatch()..start();
    await tap('shutter');
    check(
      page.stage == Stage.shooting,
      'tap on the shutter starts the countdown',
    );
    await pause(1300);
    await screenshot('countdown');
    await until(() => page.stage == Stage.review, 'the photo');
    final single = page.photo!;
    log(
      'photo after ${watch.elapsedMilliseconds} ms '
      '(${page.widget.settings.countdown} s countdown, camera '
      '${page.captureMillis.join(', ')} ms, look and JPEG '
      '${page.developMillis} ms)',
    );
    check(
      File(single.path).existsSync() &&
          File(single.path).lengthSync() == single.jpeg.length,
      'photo saved: ${single.path}, ${single.jpeg.length} bytes, '
      '${await sizeOf(single)}',
    );
    await pause(600);
    await screenshot('review');

    // 3. the address on the keyboard
    await tap('send');
    check(
      page.stage == Stage.email,
      'tap on "Send by e-mail" opens the keyboard',
    );
    await pause(400);
    check(find('send-mail') != null, 'the keyboard is on the screen');
    // an ending as one tap, a wrong key and backspace on the way
    const address = 'selftest.1@example.net';
    for (final k in 'selftest.1'.split('')) {
      await tap('key-$k');
    }
    await tap('key-x');
    await tap('key-backspace');
    await tap('key-@');
    await tap('key-@'); // a second @ is ignored
    for (final k in 'example'.split('')) {
      await tap('key-$k');
    }
    final hasEnding = find('ending-.net') != null;
    if (hasEnding) {
      await tap('ending-.net');
    } else {
      for (final k in '.net'.split('')) {
        await tap('key-$k');
      }
    }
    check(
      page.address == address,
      'typed "${page.address}" with the keyboard'
      '${hasEnding ? ', the ending with one tap' : ''}',
    );
    check(isValidAddress(page.address), 'the address is accepted');
    await screenshot('email');

    // 4. the mail
    watch = Stopwatch()..start();
    await tap('send-mail');
    await until(
      () =>
          page.mailState == MailState.sent ||
          page.mailState == MailState.failed,
      'the mail',
      seconds: 60,
    );
    check(
      page.mailState == MailState.sent,
      'mail sent in ${watch.elapsedMilliseconds} ms'
      '${page.mailError == null ? '' : ': ${page.mailError}'}',
    );
    check(server.received.length == 1, 'the mail server received one mail');
    if (server.received.isNotEmpty) {
      final mail = server.received.first;
      check(
        mail.recipients.length == 1 && mail.recipients.single == address,
        'it goes to the typed address',
      );
      final attachment = mail.attachment;
      final file = File(single.path).readAsBytesSync();
      var same = attachment != null && attachment.length == file.length;
      if (attachment != null) {
        for (var i = 0; same && i < file.length; i++) {
          same = attachment[i] == file[i];
        }
      }
      check(same, 'its attachment is the saved photo, byte for byte');
    }
    await pause(400);
    await screenshot('sent');
    await tap('mail-done');
    check(
      page.stage == Stage.start && page.address.isEmpty && page.photo == null,
      'back at the start, photo and address forgotten',
    );

    // 5. four photos on one sheet
    await until(() => page.picture.isRunning, 'the live picture');
    await pause(1500);
    await tap('mode-strip');
    await tap('filter-mono');
    check(page.strip && page.filter.id == 'mono', '4 photos, black and white');
    watch = Stopwatch()..start();
    frames = 0;
    await tap('shutter');
    await until(
      () => page.shooting.taken.length == 2,
      'two photos',
      seconds: 60,
    );
    await pause(900);
    await screenshot('strip_countdown');
    await until(() => page.stage == Stage.review, 'the sheet', seconds: 90);
    final seconds = watch.elapsedMilliseconds / 1000;
    final sheet = page.photo!;
    log(
      'sheet after ${seconds.toStringAsFixed(1)} s (camera '
      '${page.captureMillis.join(', ')} ms, looks, sheet and JPEG '
      '${page.developMillis} ms), screen drawn at '
      '${(frames / seconds).toStringAsFixed(1)} fps meanwhile',
    );
    check(
      File(sheet.path).existsSync(),
      'sheet saved: ${sheet.path}, ${sheet.jpeg.length} bytes, '
      '${await sizeOf(sheet)}',
    );
    await pause(600);
    await screenshot('strip');

    // 6. "Take it again" deletes the photo
    await tap('retake');
    check(
      page.stage == Stage.start && !File(sheet.path).existsSync(),
      '"Take it again" deletes the sheet and returns to the start',
    );
    await pause(1500);
    check(page.picture.isRunning, 'the live picture runs again');

    // 7. a guest who walks away: the booth resets itself
    final idle = page.widget.settings.idle;
    if (idle.inSeconds <= 15) {
      await tap('mode-single');
      await tap('shutter');
      await until(() => page.stage == Stage.review, 'the photo');
      final left = page.photo!.path;
      await tap('send');
      await tap('key-a');
      check(
        page.stage == Stage.email && page.address == 'a',
        'an address begun',
      );
      await until(
        () => page.stage == Stage.start,
        'the reset',
        seconds: idle.inSeconds + 5,
      );
      check(
        page.address.isEmpty && page.photo == null && File(left).existsSync(),
        'after ${idle.inSeconds} s without a touch the booth is back at the '
        'start, the address forgotten, the photo kept',
      );
    } else {
      log('idle reset not tested (set PICAM_DEMO_IDLE to 15 or less)');
    }
    log('photos of this test are in ${page.widget.settings.directory}');
  } catch (e, stack) {
    failed = true;
    log('ERROR: $e\n$stack');
  }
  await server.close();
  await page.picture.stop();
  await camera.dispose();
  log(failed ? 'FAILED' : 'PASSED');
  exit(failed ? 1 : 0);
}
