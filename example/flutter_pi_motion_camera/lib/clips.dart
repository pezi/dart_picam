// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:convert';
import 'dart:io';

/// A recorded video with its still picture and what is known about it.
///
/// Three files with the same name: `.mp4`, `.jpg` (the frame that started
/// the recording) and `.json` (start, length, frames).
class Clip {
  Clip(this.base, this.started, {this.seconds = 0, this.frames = 0});

  /// Path without extension.
  final String base;
  final DateTime started;
  final double seconds;
  final int frames;

  String get video => '$base.mp4';
  String get picture => '$base.jpg';
  String get info => '$base.json';

  int get bytes {
    final file = File(video);
    return file.existsSync() ? file.lengthSync() : 0;
  }

  void save() => File(info).writeAsStringSync(
    jsonEncode({
      'started': started.toIso8601String(),
      'seconds': seconds,
      'frames': frames,
    }),
  );

  void delete() {
    for (final path in [video, picture, info]) {
      final file = File(path);
      if (file.existsSync()) {
        file.deleteSync();
      }
    }
  }

  /// The names this app gives its videos: `clip_20261208_142752.mp4`.
  static final RegExp _videoName = RegExp(r'^clip_\d{8}_\d{6}\.mp4$');

  /// The clips in [directory], newest first. Videos without a `.json` file
  /// (a recording that was cut off) are listed with what the file says.
  ///
  /// Only videos with the names of this app are clips. The oldest clips are
  /// deleted, so a video of another origin in the directory must never
  /// become one.
  static List<Clip> load(String directory) {
    final dir = Directory(directory);
    if (!dir.existsSync()) {
      return [];
    }
    final clips = <Clip>[];
    for (final file in dir.listSync().whereType<File>()) {
      if (!_videoName.hasMatch(file.uri.pathSegments.last)) {
        continue;
      }
      final base = file.path.substring(0, file.path.length - 4);
      var started = file.lastModifiedSync();
      var seconds = 0.0;
      var frames = 0;
      try {
        final json = jsonDecode(
          File('$base.json').readAsStringSync(),
        ) as Map<String, dynamic>;
        started = DateTime.parse(json['started'] as String);
        seconds = (json['seconds'] as num).toDouble();
        frames = json['frames'] as int;
      } catch (_) {
        // no or damaged information: keep the defaults
      }
      clips.add(Clip(base, started, seconds: seconds, frames: frames));
    }
    clips.sort((a, b) => b.started.compareTo(a.started));
    return clips;
  }
}

/// Deletes the oldest of [clips] (newest first) until there are no more than
/// [maxClips] and at least [minFree] bytes are free. Returns those that are
/// left. [freeBytes] returns `null` when the free space is not known.
///
/// When something else fills the disk, so that not even all clips together
/// would make enough room, none is deleted for it.
List<Clip> pruneClips(
  List<Clip> clips, {
  required int maxClips,
  required int minFree,
  required int? Function() freeBytes,
}) {
  final left = [...clips];
  while (left.length > maxClips) {
    left.last.delete();
    left.removeLast();
  }
  final free = freeBytes();
  if (free == null || free >= minFree) {
    return left;
  }
  final total = left.fold(0, (sum, clip) => sum + clip.bytes);
  if (free + total < minFree) {
    return left;
  }
  var room = free;
  while (left.isNotEmpty && room < minFree) {
    room += left.last.bytes;
    left.last.delete();
    left.removeLast();
  }
  return left;
}

/// The bytes a program can still write to the disk with [directory], or
/// `null` when that cannot be found out.
int? freeBytes(String directory) {
  try {
    final result = Process.runSync(
      'df',
      ['-Pk', directory],
      environment: {'LC_ALL': 'C'},
    );
    // Filesystem 1024-blocks Used Available Capacity Mounted on
    final fields = '${result.stdout}'
        .trim()
        .split('\n')
        .last
        .split(RegExp(r'\s+'));
    final kilobytes = fields.length > 3 ? int.tryParse(fields[3]) : null;
    return result.exitCode == 0 && kilobytes != null ? kilobytes * 1024 : null;
  } on ProcessException {
    return null;
  }
}
