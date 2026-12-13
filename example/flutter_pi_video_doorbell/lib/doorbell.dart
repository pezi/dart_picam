// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:convert';
import 'dart:io';

/// An active-low button must be stable for 50 ms in either direction.
/// Holding it down generates only one event.
class DoorButton {
  bool _last = false;
  bool _pressed = false;
  int _changed = 0;
  bool update(bool down, int millis) {
    if (down != _last) {
      _last = down;
      _changed = millis;
    }
    if (_pressed == down || millis - _changed < 50) return false;
    _pressed = down;
    return down;
  }
}

List<File> visitors(Directory dir) {
  if (!dir.existsSync()) return [];
  final pattern = RegExp(r'^visitor_[0-9]{8}_[0-9]{6}_[0-9]+\.jpg$');
  final files = dir
      .listSync(followLinks: false)
      .whereType<File>()
      .where((f) => pattern.hasMatch(f.uri.pathSegments.last))
      .toList();
  files.sort((a, b) => b.path.compareTo(a.path));
  return files;
}

/// Send only the event metadata. Never follow a redirect with visitor data.
Future<void> notifyVisitor(Uri endpoint, DateTime at, String name) async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  try {
    final req = await http.postUrl(endpoint);
    req.followRedirects = false;
    req.headers.contentType = ContentType.json;
    req.write(
      jsonEncode({
        'event': 'doorbell',
        'time': at.toUtc().toIso8601String(),
        'photo': name,
      }),
    );
    final response = await req.close().timeout(const Duration(seconds: 6));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('HTTP ${response.statusCode}');
    }
    await response.drain<void>().timeout(const Duration(seconds: 4));
  } finally {
    http.close(force: true);
  }
}
