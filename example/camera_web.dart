// Copyright (c) 2026, the dart_picam authors. BSD-style license, see LICENSE.
// Run with dart run example/camera_web.dart on a trusted LAN.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'camera_web/studio.dart';

final _capture = RegExp(r'^picam-(\d{16})-[0-9a-f]{6}\.(jpg|mp4)$');

Future<void> main() async {
  final env = Platform.environment;
  final storage =
      Directory(env['PICAM_WEB_DIR'] ?? '${env['HOME'] ?? '.'}/picam_web');
  await storage.create(recursive: true);
  final studio = Studio.open(storage, env['PICAM_WEB_SENSOR']);
  if (studio == null) {
    stderr.writeln('Install libturbojpeg0 for the browser preview.');
    exitCode = 1;
    return;
  }
  final server = await HttpServer.bind(InternetAddress.anyIPv4, 8080);
  final addresses = {
    '127.0.0.1',
    'localhost',
    for (final interface
        in await NetworkInterface.list(type: InternetAddressType.IPv4))
      for (final ip in interface.addresses) ip.address
  };
  stdout.writeln('Camera Web • no login • trusted LAN only • ${storage.path}');
  for (final host in addresses) {
    stdout.writeln('http://$host:8080/');
  }
  try {
    await studio.refresh();
  } catch (e) {
    studio.warning = e.toString();
  }
  var closing = false;
  Future<void> stop(ProcessSignal _) async {
    if (closing) return;
    closing = true;
    await server.close(force: true);
    while (studio.busy) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    try {
      await studio.close();
    } catch (e) {
      stderr.writeln(e);
      exitCode = 1;
    }
    exit(exitCode);
  }

  ProcessSignal.sigint.watch().listen(stop);
  ProcessSignal.sigterm.watch().listen(stop);
  await for (final request in server) {
    unawaited(_handle(request, studio, addresses));
  }
}

Future<void> _handle(
    HttpRequest request, Studio studio, Set<String> hosts) async {
  final response = request.response;
  response.headers
    ..set('Cache-Control', 'no-store')
    ..set('X-Content-Type-Options', 'nosniff')
    ..set('Cross-Origin-Resource-Policy', 'same-origin')
    ..set('Content-Security-Policy',
        "default-src 'self'; img-src 'self' blob: data:; frame-ancestors 'none'; base-uri 'none'");
  void json(Object data, [int status = 200]) {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(data));
  }

  try {
    final host = request.headers.host;
    final origin = request.headers.value('origin');
    if (!hosts.contains(host) ||
        (origin != null && origin != 'http://$host:8080')) {
      return json({'error': 'Use the camera server IP address.'}, 403);
    }
    final path = request.uri.path;
    if (request.method == 'POST' && path == '/api/action') {
      if (request.headers.value('x-picam') != '1' ||
          request.headers.contentType?.mimeType != 'application/json' ||
          request.contentLength < 1 ||
          request.contentLength > 1024) {
        return json({'error': 'Expected a small JSON command.'}, 400);
      }
      final data = jsonDecode(await utf8.decoder.bind(request).join());
      if (data is! Json) throw const FormatException('Expected an object');
      await studio.act(data);
      return json(studio.state);
    }
    if (!['GET', 'HEAD'].contains(request.method)) {
      return json({'error': 'Method not allowed'}, 405);
    }
    switch (path) {
      case '/':
      case '/style.css':
      case '/app.js':
        final name = path == '/' ? 'index.html' : path.substring(1);
        response.headers.contentType = ContentType.parse({
          'index.html': 'text/html; charset=utf-8',
          'style.css': 'text/css',
          'app.js': 'text/javascript'
        }[name]!);
        await response.addStream(
            File.fromUri(Platform.script.resolve('camera_web/$name'))
                .openRead());
      case '/api/state':
        json(studio.state);
      case '/preview.jpg':
        final bytes = await studio.preview();
        if (bytes == null) {
          response.statusCode = HttpStatus.noContent;
          return;
        }
        response.headers.contentType = ContentType('image', 'jpeg');
        response.add(bytes);
      case '/api/files':
        final files = <Json>[];
        await for (final file in studio.directory.list(followLinks: false)) {
          final name = file.uri.pathSegments.last;
          final match = _capture.firstMatch(name);
          if (file is! File || match == null) continue;
          files.add({
            'name': name,
            'bytes': await file.length(),
            'time': int.parse(match[1]!) ~/ 1000
          });
        }
        files.sort(
            (a, b) => (b['name'] as String).compareTo(a['name'] as String));
        json(files);
      default:
        final parts = request.uri.pathSegments;
        if (parts.length != 2 ||
            parts.first != 'media' ||
            !_capture.hasMatch(parts.last)) {
          return json({'error': 'Not found'}, 404);
        }
        final file = File('${studio.directory.path}/${parts.last}');
        if (await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file) {
          return json({'error': 'Missing capture'}, 404);
        }
        await _media(request, file, parts.last);
    }
  } catch (e) {
    try {
      json({'error': e.toString()}, e is FormatException ? 400 : 409);
    } on StateError {/* Response already streaming. */}
  } finally {
    try {
      await response.close();
    } on IOException {/* Browser disconnected. */}
  }
}

// Byte ranges allow browsers to seek in a recording without loading it into RAM.
Future<void> _media(HttpRequest request, File file, String name) async {
  final res = request.response;
  final total = await file.length();
  res.headers
    ..set('Accept-Ranges', 'bytes')
    ..contentType = name.endsWith('.jpg')
        ? ContentType('image', 'jpeg')
        : ContentType('video', 'mp4');
  if (request.uri.queryParameters.containsKey('download')) {
    res.headers.set('Content-Disposition', 'attachment; filename="$name"');
  }
  var start = 0, end = total - 1;
  final range = request.headers.value('range');
  if (range != null) {
    final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(range);
    final first = int.tryParse(match?[1] ?? '');
    final last = int.tryParse(match?[2] ?? '');
    if (first == null) {
      start = (total - (last ?? 0)).clamp(0, total);
    } else {
      start = first;
      if (last != null && last < end) end = last;
    }
    if (start > end) {
      res.statusCode = 416;
      res.headers.set('Content-Range', 'bytes */$total');
      return;
    }
    res.statusCode = 206;
    res.headers.set('Content-Range', 'bytes $start-$end/$total');
  }
  res.contentLength = end - start + 1;
  if (request.method == 'GET') {
    await res.addStream(file.openRead(start, end + 1));
  }
}
