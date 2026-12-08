// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';

import 'booth_camera.dart';
import 'email_address.dart';
import 'filters.dart';
import 'mail_sender.dart';
import 'photo_processor.dart';
import 'screens/countdown_overlay.dart';
import 'screens/email_screen.dart';
import 'screens/review_screen.dart';
import 'screens/start_screen.dart';
import 'settings.dart';

/// The steps of the photobooth.
enum Stage { start, shooting, review, email }

/// The photobooth: live picture, countdown, photo, review and e-mail.
class BoothPage extends StatefulWidget {
  const BoothPage({super.key, required this.camera, required this.settings});

  final PiCamera camera;
  final BoothSettings settings;

  @override
  State<BoothPage> createState() => BoothPageState();
}

class BoothPageState extends State<BoothPage> {
  /// Around everything on the screen, for screenshots.
  final GlobalKey screenKey = GlobalKey();

  late final LivePicture picture = LivePicture(
    widget.camera,
    widget.settings.previewSize,
  );

  Stage stage = Stage.start;
  PhotoFilter filter = photoFilters.first;
  bool strip = false;
  Shooting shooting = const Shooting();
  BoothPhoto? photo;
  String address = '';
  MailState mailState = MailState.typing;
  String? mailError;
  String? message;

  /// The mail account, `null` when none is set up.
  MailConfig? mail;

  /// How long the camera needed for each photo of the last run, and the
  /// time to put them together, in milliseconds.
  List<int> captureMillis = const [];
  int developMillis = 0;

  Timer? _idle;
  Timer? _doneTimer;

  BoothSettings get _settings => widget.settings;

  @override
  void initState() {
    super.initState();
    try {
      mail = MailConfig.load(_settings.mailPath);
      stdout.writeln(
        mail == null
            ? 'no mail settings in ${_settings.mailPath}: '
                  'photos cannot be sent'
            : 'mail server ${mail!.host}:${mail!.port}',
      );
    } on FormatException catch (e) {
      stdout.writeln('mail settings ignored: ${e.message}');
    }
    picture.onError = (error) {
      stdout.writeln('camera stream failed: $error');
      if (mounted) {
        setState(() => message = 'The camera stopped. Please call for help.');
      }
    };
    picture.start();
    _touched();
  }

  @override
  void dispose() {
    _idle?.cancel();
    _doneTimer?.cancel();
    picture.dispose();
    super.dispose();
  }

  // ---- idle ----------------------------------------------------------------

  /// Somebody is using the booth: start the idle time again.
  void _touched() {
    _idle?.cancel();
    _idle = Timer(_settings.idle, _onIdle);
  }

  void _onIdle() {
    if (!mounted) {
      return;
    }
    if (stage == Stage.shooting || mailState == MailState.sending) {
      _touched();
    } else if (stage == Stage.start) {
      setState(() {
        filter = photoFilters.first;
        strip = false;
        message = null;
      });
    } else {
      // the guest left: nobody else should see the photo or the address
      toStart();
    }
  }

  // ---- steps ---------------------------------------------------------------

  /// Back to the live picture, forgetting photo and address.
  void toStart() {
    _doneTimer?.cancel();
    picture.start();
    setState(() {
      stage = Stage.start;
      photo = null;
      address = '';
      mailState = MailState.typing;
      mailError = null;
      shooting = const Shooting();
    });
    _touched();
  }

  String _photoPath() {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${_settings.directory}/photo_${now.year}${two(now.month)}'
        '${two(now.day)}_${two(now.hour)}${two(now.minute)}'
        '${two(now.second)}.jpg';
  }

  /// Countdown, photo (or four), development; then the review.
  Future<void> shoot() async {
    if (stage != Stage.start) {
      return;
    }
    final count = strip ? 4 : 1;
    final shots = <Uint8List>[];
    final millis = <int>[];
    void show(Shooting next) {
      if (mounted) {
        setState(() => shooting = next);
      }
    }

    setState(() {
      stage = Stage.shooting;
      message = null;
      shooting = Shooting(shots: count);
    });
    try {
      for (var i = 0; i < count; i++) {
        // the first countdown is the full one, the following are shorter
        final from = i == 0 || _settings.countdown < 2
            ? _settings.countdown
            : 2;
        for (var c = from; c >= 1; c--) {
          show(
            Shooting(
              count: c,
              shot: i + 1,
              shots: count,
              flash: i,
              taken: List.of(shots),
            ),
          );
          await Future<void>.delayed(const Duration(seconds: 1));
          if (!mounted) {
            return;
          }
        }
        show(
          Shooting(
            smile: true,
            shot: i + 1,
            shots: count,
            flash: i,
            taken: List.of(shots),
          ),
        );
        final watch = Stopwatch()..start();
        shots.add(await widget.camera.capturePhoto(size: _settings.photoSize));
        millis.add(watch.elapsedMilliseconds);
        show(
          Shooting(
            shot: i + 1,
            shots: count,
            flash: i + 1,
            taken: List.of(shots),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 600));
        if (!mounted) {
          return;
        }
      }
      show(
        Shooting(
          developing: true,
          shot: count,
          shots: count,
          flash: count,
          taken: List.of(shots),
        ),
      );
      final watch = Stopwatch()..start();
      final result = await developPhoto(
        shots: shots,
        filter: filter,
        path: _photoPath(),
      );
      captureMillis = millis;
      developMillis = watch.elapsedMilliseconds;
      if (!mounted) {
        return;
      }
      // nobody looks at the live picture now
      unawaited(picture.stop());
      setState(() {
        photo = result;
        stage = Stage.review;
      });
    } catch (e) {
      stdout.writeln('photo failed: $e');
      if (mounted) {
        setState(() {
          stage = Stage.start;
          shooting = const Shooting();
          message = 'The photo did not work. Please try again.';
        });
      }
    }
    _touched();
  }

  /// Deletes the photo and starts again.
  void retake() {
    final path = photo?.path;
    if (path != null) {
      try {
        File(path).deleteSync();
      } on FileSystemException catch (e) {
        stdout.writeln('could not delete the photo: ${e.message}');
      }
    }
    toStart();
  }

  void openEmail() {
    if (mail == null || photo == null) {
      return;
    }
    setState(() {
      stage = Stage.email;
      mailState = MailState.typing;
      mailError = null;
    });
  }

  Future<void> sendMail() async {
    final config = mail;
    final current = photo;
    if (config == null ||
        current == null ||
        mailState == MailState.sending ||
        !isValidAddress(address)) {
      return;
    }
    setState(() => mailState = MailState.sending);
    try {
      await sendPhoto(
        config: config,
        recipient: address,
        file: File(current.path),
      );
      if (!mounted || photo != current) {
        return;
      }
      setState(() => mailState = MailState.sent);
      _doneTimer?.cancel();
      _doneTimer = Timer(const Duration(seconds: 8), toStart);
    } on MailFailure catch (e) {
      // the address of the guest stays out of the log
      stdout.writeln('mail failed: ${withoutAddresses(e.toString())}');
      if (mounted && photo == current) {
        setState(() {
          mailState = MailState.failed;
          mailError = e.message;
        });
      }
    }
    _touched();
  }

  // ---- user interface ------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final Widget top;
    switch (stage) {
      case Stage.start:
        top = StartControls(
          key: const ValueKey(Stage.start),
          picture: picture,
          mirror: _settings.mirror,
          filter: filter,
          strip: strip,
          message: message,
          onFilter: (f) => setState(() => filter = f),
          onStrip: (s) => setState(() => strip = s),
          onShutter: shoot,
        );
      case Stage.shooting:
        top = CountdownOverlay(
          key: const ValueKey(Stage.shooting),
          state: shooting,
          filter: filter,
        );
      case Stage.review:
        top = ReviewScreen(
          key: const ValueKey(Stage.review),
          photo: photo!,
          mailReady: mail != null,
          onSend: openEmail,
          onRetake: retake,
          onDone: toStart,
        );
      case Stage.email:
        top = EmailScreen(
          key: const ValueKey(Stage.email),
          photo: photo!,
          address: address,
          state: mailState,
          error: mailError,
          endings: _settings.endings,
          qwertz: _settings.qwertz,
          onChanged: (value) => setState(() => address = value),
          onSend: sendMail,
          onRetry: sendMail,
          onDone: toStart,
          onBack: () => setState(() {
            if (mailState == MailState.failed) {
              mailState = MailState.typing;
            } else {
              stage = Stage.review;
            }
          }),
        );
    }
    return Scaffold(
      backgroundColor: Colors.black,
      body: RepaintBoundary(
        key: screenKey,
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _touched(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              LiveView(
                picture: picture,
                filter: filter,
                mirror: _settings.mirror,
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                layoutBuilder: (current, previous) => Stack(
                  fit: StackFit.expand,
                  children: [...previous, ?current],
                ),
                child: top,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
