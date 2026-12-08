// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';

import 'package:dart_picam/dart_picam.dart';

import 'mail_sender.dart';

/// The settings of the photobooth, from environment variables:
///
///   PICAM_DEMO_PHOTO_SIZE=1920x1080   size of the photos
///   PICAM_DEMO_PREVIEW_WIDTH=640      width of the live picture
///   PICAM_DEMO_ROTATE=180             camera mounted upside down
///   PICAM_DEMO_MIRROR=0               live picture not mirrored
///   PICAM_DEMO_COUNTDOWN=3            seconds before a photo
///   PICAM_DEMO_IDLE=60                seconds until the booth resets itself
///   PICAM_DEMO_DIR=~/photobooth       where the photos are saved
///   PICAM_DEMO_MAIL=~/.config/photobooth/mail.json   the mail account
///   PICAM_DEMO_ENDINGS=@gmail.com,@gmx.at,.com,.at   one-tap endings
///   PICAM_DEMO_LAYOUT=qwertz          keyboard with z and y exchanged
///   PICAM_DEMO_SELFTEST=/path/to/screenshot.png      self test, see README
class BoothSettings {
  const BoothSettings({
    this.photoSize = const Resolution(1920, 1080),
    this.previewWidth = 640,
    this.rotate = false,
    this.mirror = true,
    this.countdown = 3,
    this.idle = const Duration(seconds: 60),
    this.directory = 'photobooth',
    this.mailPath = 'mail.json',
    this.endings = defaultEndings,
    this.qwertz = false,
    this.selfTest,
  });

  factory BoothSettings.fromEnvironment([Map<String, String>? environment]) {
    final env = environment ?? Platform.environment;
    final home = env['HOME'] ?? '.';
    String? text(String name) {
      final value = env['PICAM_DEMO_$name'];
      return value == null || value.isEmpty ? null : value;
    }

    var photoSize = const Resolution(1920, 1080);
    final size = RegExp(r'^(\d+)x(\d+)$').firstMatch(text('PHOTO_SIZE') ?? '');
    if (size != null) {
      photoSize = Resolution(
        int.parse(size.group(1)!),
        int.parse(size.group(2)!),
      );
    }
    final endings = text('ENDINGS')
        ?.split(',')
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.startsWith('@') || e.startsWith('.'))
        .toList();
    return BoothSettings(
      photoSize: photoSize,
      previewWidth: (int.tryParse(text('PREVIEW_WIDTH') ?? '') ?? 640).clamp(
        160,
        1920,
      ),
      rotate: text('ROTATE') == '180',
      mirror: text('MIRROR') != '0',
      countdown: (int.tryParse(text('COUNTDOWN') ?? '') ?? 3).clamp(0, 10),
      idle: Duration(
        seconds: (int.tryParse(text('IDLE') ?? '') ?? 60).clamp(5, 3600),
      ),
      directory: text('DIR') ?? '$home/photobooth',
      mailPath: text('MAIL') ?? MailConfig.defaultPath,
      endings: endings == null || endings.isEmpty ? defaultEndings : endings,
      qwertz: text('LAYOUT')?.toLowerCase() == 'qwertz',
      selfTest: text('SELFTEST'),
    );
  }

  static const List<String> defaultEndings = [
    '@gmail.com',
    '@outlook.com',
    '@icloud.com',
    '@gmx.at',
    '.com',
    '.at',
    '.de',
    '.net',
    '.org',
  ];

  final Resolution photoSize;
  final int previewWidth;
  final bool rotate;
  final bool mirror;
  final int countdown;
  final Duration idle;
  final String directory;
  final String mailPath;
  final List<String> endings;
  final bool qwertz;
  final String? selfTest;

  /// The live picture has the shape of the photo.
  Resolution get previewSize {
    final height = (previewWidth * photoSize.height / photoSize.width).round();
    return Resolution(previewWidth, height + height % 2);
  }
}
