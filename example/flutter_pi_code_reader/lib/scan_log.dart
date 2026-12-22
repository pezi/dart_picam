// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// What becomes of the scans of one picture after the other: which code is
// a new scan for the card and the list. This file does not use Flutter.

import 'code_content.dart';
import 'code_reader.dart';

/// A code that was read: where, what it holds and when.
class Scan {
  Scan(this.code, this.content, this.time);

  final ScannedCode code;
  final CodeContent content;
  final DateTime time;

  /// `14:27:52`
  String get clockTime {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }
}

/// The list of the last scans.
///
/// A camera delivers several pictures per second, and the code in front
/// of it is read in many of them. [add] takes what each picture gave and
/// decides whether it is a new scan:
///
/// * A code that stays in front of the camera is one scan. It counts again
///   when it was away for [holdTime]. That holds for each of several codes
///   in the picture, of which the reader may find now one, now another.
/// * A code of a format without a proper check ([CodeFormat.isWeak]) is
///   believed when the next picture gives the same.
class ScanLog {
  ScanLog({
    this.holdTime = const Duration(seconds: 3),
    this.length = 50,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration holdTime;

  /// How many scans are kept.
  final int length;

  final DateTime Function() _clock;

  /// The last scans, the newest first.
  final List<Scan> scans = [];

  /// The code that is in front of the camera, for its outline; `null`
  /// when the last pictures gave none.
  ScannedCode? inView;

  /// What the newest picture gave, whether or not it is believed yet.
  ScannedCode? seen;

  ScannedCode? _unconfirmed;

  /// When each code in front of the camera was last read.
  final Map<(CodeFormat, String), DateTime> _held = {};
  int _misses = 0;

  /// Takes what a picture gave: [code], or `null` when no code was read.
  /// Returns the scan if this is a new one.
  Scan? add(ScannedCode? code) {
    seen = code;
    if (code == null) {
      _unconfirmed = null;
      // a code is not read in every picture: keep its outline for a moment
      if (++_misses >= 3) {
        inView = null;
      }
      return null;
    }
    _misses = 0;
    final now = _clock();
    _held.removeWhere((_, seen) => now.difference(seen) >= holdTime);
    final key = (code.format, code.text);
    final held = _held.containsKey(key);
    if (code.format.isWeak && !held && !code.sameAs(_unconfirmed)) {
      _unconfirmed = code;
      return null;
    }
    _unconfirmed = null;
    inView = code;
    _held[key] = now;
    if (held) {
      return null;
    }
    final scan = Scan(code, contentOf(code.text, code.format), now);
    scans.insert(0, scan);
    if (scans.length > length) {
      scans.removeLast();
    }
    return scan;
  }

  /// Empties the list. The code in front of the camera stays the one that
  /// is held there: it does not come back as a new scan at once.
  void clear() => scans.clear();
}
