// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:picam_demo_kit/camera_web.dart';

void main() {
  late CameraServer server;
  late HttpClient client;
  var calls = 0;
  Uint8List? latest;

  Future<void> start({bool controls = true, String? password}) async {
    client = HttpClient();
    calls = 0;
    latest = null;
    server = CameraServer(
      password: password,
      shortPassword: true,
      status: () => {'model': 'test'},
      nextFrame: () async {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return Uint8List.fromList([1, 2, 3]);
      },
      progress: () => latest,
      change: controls
          ? (name, value) {
              if (name != 'brightness' || value.abs() > 1) {
                throw ArgumentError(name);
              }
              calls++;
            }
          : null,
    );
    addTearDown(() async {
      client.close(force: true);
      await server.close();
    });
    await server.start(InternetAddress.loopbackIPv4, 0);
  }

  Future<(int, List<int>)> request(
    String path, {
    bool login = true,
    bool post = false,
    bool header = true,
  }) async {
    final req = await client.open(
      post ? 'POST' : 'GET',
      '127.0.0.1',
      server.port,
      path,
    );
    if (login) req.headers.set('Authorization', server.authorization);
    if (header) req.headers.set('X-Picam-Control', '1');
    final response = await req.close();
    final body = await response.fold(
      <int>[],
      (List<int> prev, part) => prev..addAll(part),
    );
    return (response.statusCode, body);
  }

  const action = '/control?name=brightness&value=0.25';
  test('IP camera accepts a six-character custom password', () async {
    await start(password: 'DEMO42');
    expect(server.password, 'DEMO42');
    expect((await request('/')).$1, 200);
  });

  test('IP camera rejects passwords shorter than six characters', () async {
    await expectLater(start(password: 'ABCDE'), throwsArgumentError);
  });

  test('printer accepts a six-character custom password', () async {
    await start(controls: false, password: 'PRINT6');
    expect(server.password, 'PRINT6');
    expect((await request('/')).$1, 200);
  });

  test('printer rejects passwords shorter than six characters', () async {
    await expectLater(
      start(controls: false, password: '12345'),
      throwsArgumentError,
    );
  });

  test('every camera route requires authorization', () async {
    await start();
    expect(server.password, matches(RegExp(r'^[A-HJ-NP-Z2-9]{6}$')));
    for (final path in [
      '/',
      '/status.json',
      '/stream.mjpg',
      '/progress.jpg',
      '/snapshot.jpg',
      action,
    ]) {
      expect((await request(path, login: false, post: path == action)).$1, 401);
    }
    expect(calls, 0);
    final json = await request('/status.json');
    expect(jsonDecode(utf8.decode(json.$2)), {'model': 'test', 'viewers': 0});
    expect((await request('/snapshot.jpg')).$2, [1, 2, 3]);
  });

  test(
    'closing a stream frees the viewer slot without stopping the server',
    () async {
      await start();
      final req = await client.get('127.0.0.1', server.port, '/stream.mjpg');
      req.headers.set('Authorization', server.authorization);
      final stream = await req.close();
      expect(stream.statusCode, 200);
      expect(server.viewers, 1);
      await stream.first;
      client.close(force: true);
      for (var i = 0; i < 50 && server.viewers != 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(server.viewers, 0);
      expect(server.running, isTrue);
    },
  );

  test('only valid control posts reach the camera', () async {
    await start();
    expect((await request(action)).$1, 404);
    expect((await request(action, post: true, header: false)).$1, 403);
    for (final value in ['broken', 'NaN', 'Infinity', '2']) {
      expect(
        (await request('/control?name=brightness&value=$value', post: true)).$1,
        400,
      );
    }
    expect(calls, 0);
    expect((await request(action, post: true)).$1, 204);
    expect(calls, 1);
  });

  test(
    'printer serves the most recent progress photo and disallows changes',
    () async {
      await start(controls: false);
      expect(server.password, matches(RegExp(r'^[A-HJ-NP-Z2-9]{6}$')));
      expect((await request(action, post: true)).$1, 405);
      expect((await request('/progress.jpg')).$1, 404);
      latest = Uint8List.fromList([8, 9]);
      expect((await request('/progress.jpg')).$2, [8, 9]);
      expect(
        utf8.decode((await request('/')).$2),
        isNot(contains('id="controls"')),
      );
    },
  );

  test('wrong passwords in a row make an address wait', () async {
    await start();
    Future<int> guess(String? password) async {
      final req = await client.get('127.0.0.1', server.port, '/status.json');
      if (password != null) {
        final login = base64.encode(utf8.encode('camera:$password'));
        req.headers.set('Authorization', 'Basic $login');
      }
      final response = await req.close();
      await response.drain<void>();
      return response.statusCode;
    }

    // a browser asking without a password is not a guess
    for (var i = 0; i < 2 * CameraServer.freeAttempts; i++) {
      expect(await guess(null), 401);
    }
    // the right password starts the count again
    for (var i = 1; i < CameraServer.freeAttempts; i++) {
      expect(await guess('wrong'), 401);
    }
    expect(await guess(server.password), 200);
    for (var i = 0; i < CameraServer.freeAttempts; i++) {
      expect(await guess('wrong'), 401);
    }
    expect(await guess('wrong'), 429);
    expect(await guess(server.password), 429);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect(await guess(server.password), 200);
  });
}
