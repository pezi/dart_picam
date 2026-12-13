// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'web_panel.dart';

/// One authenticated HTTP endpoint for a camera. Each viewer waits for its
/// socket to flush before requesting another picture, skipping missed frames.
class CameraServer {
  CameraServer({
    required this.nextFrame,
    required this.status,
    this.change,
    String? password,
    this.shortPassword = false,
    this.progress,
  }) : password = password ?? generatePassword(shortPassword: shortPassword);
  final Future<Uint8List> Function() nextFrame;
  final Map<String, Object> Function() status;
  final void Function(String name, double value)? change;
  final Uint8List? Function()? progress;
  final String password;
  final bool shortPassword;
  HttpServer? _server;
  final _sockets = <Socket>{};
  int viewers = 0;
  int get port => _server!.port;
  bool get running => _server != null;
  String get authorization =>
      'Basic ${base64.encode(utf8.encode("camera:$password"))}';

  static String generatePassword({bool shortPassword = false}) {
    final random = Random.secure();
    if (shortPassword) {
      // Avoid lookalikes when copying the login from a small display.
      const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
      return List.generate(
        6,
        (_) => alphabet[random.nextInt(alphabet.length)],
      ).join();
    }
    return base64Url.encode(List.generate(12, (_) => random.nextInt(256)));
  }

  Future<void> start(InternetAddress address, int port) async {
    final minimum = shortPassword ? 6 : 10;
    if (password.length < minimum) {
      throw ArgumentError('Use at least $minimum password characters');
    }
    final server = await HttpServer.bind(address, port);
    _server = server;
    server.idleTimeout = const Duration(seconds: 15);
    server.listen(
      _handle,
      onError: (Object error) => stderr.writeln('Camera HTTP error: $error'),
    );
  }

  Future<void> close() async {
    final server = _server;
    _server = null;
    for (final socket in _sockets.toList()) {
      socket.destroy();
    }
    await server?.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    final res = request.response;
    res.headers
      ..set('Cache-Control', 'no-store')
      ..set('X-Content-Type-Options', 'nosniff')
      ..set(
        'Content-Security-Policy',
        "default-src 'self'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; frame-ancestors 'none'",
      );
    var streaming = false;
    try {
      if (request.headers.value('authorization') != authorization) {
        res.statusCode = HttpStatus.unauthorized;
        res.headers.set(
          'WWW-Authenticate',
          'Basic realm="Pi camera", charset="UTF-8"',
        );
        return;
      }
      final uri = request.uri;
      if (request.method == 'POST' &&
          uri.path == '/control' &&
          change != null) {
        // A cross-origin HTML form cannot supply this header.
        if (request.headers.value('X-Picam-Control') != '1') {
          res.statusCode = HttpStatus.forbidden;
          return;
        }
        final name = uri.queryParameters['name'] ?? '';
        final value = double.tryParse(uri.queryParameters['value'] ?? '');
        if (value == null || !value.isFinite) {
          res.statusCode = 400;
          return;
        }
        try {
          change!(name, value);
        } on ArgumentError {
          res.statusCode = 400;
          return;
        } catch (_) {
          res.statusCode = 422;
          return;
        }
        res.statusCode = 204;
        return;
      }
      if (request.method != 'GET') {
        res.statusCode = 405;
        return;
      }
      switch (uri.path) {
        case '/':
          res.headers.contentType = ContentType.html;
          res.write(panel(change != null));
        case '/status.json':
          res.headers.contentType = ContentType.json;
          res.write(jsonEncode({...status(), 'viewers': viewers}));
        case '/snapshot.jpg':
        case '/progress.jpg':
          final image = uri.path == '/snapshot.jpg'
              ? await nextFrame()
              : progress?.call();
          if (image == null) {
            res.statusCode = 404;
            return;
          }
          res.headers.contentType = ContentType('image', 'jpeg');
          res.contentLength = image.length;
          res.add(image);
        case '/stream.mjpg':
          if (viewers >= 4) {
            res.statusCode = 503;
            return;
          }
          res.headers.set(
            'Content-Type',
            'multipart/x-mixed-replace; boundary=picamframe',
          );
          res.persistentConnection = false;
          res.headers.chunkedTransferEncoding = false;
          viewers++;
          streaming = true;
          await _stream(await res.detachSocket());
        default:
          res.statusCode = 404;
      }
    } catch (_) {
      if (!streaming) {
        try {
          res.statusCode = 503;
        } catch (_) {}
      }
    } finally {
      if (streaming) {
        viewers--;
      } else {
        try {
          await res.close().timeout(const Duration(seconds: 4));
        } catch (_) {}
      }
    }
  }

  // HttpResponse.done can stay pending for an endless multipart response.
  // Listen to the peer's side of the socket so a closed tab stops encoding.
  Future<void> _stream(Socket socket) async {
    _sockets.add(socket);
    void disconnect() {
      if (_sockets.remove(socket)) socket.destroy();
    }

    socket.listen(
      null,
      onDone: disconnect,
      onError: (Object _) => disconnect(),
    );
    unawaited(socket.done.catchError((Object _) => disconnect()));
    try {
      while (running && _sockets.contains(socket)) {
        final jpeg = await nextFrame();
        if (!running || !_sockets.contains(socket)) break;
        socket.add(
          ascii.encode(
            '--picamframe\r\nContent-Type: image/jpeg\r\nContent-Length: ${jpeg.length}\r\n\r\n',
          ),
        );
        socket.add(jpeg);
        socket.add(const [13, 10]);
        await socket.flush().timeout(const Duration(seconds: 4));
      }
    } finally {
      disconnect();
    }
  }
}
