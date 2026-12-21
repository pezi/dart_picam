// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:dart_picam/dart_picam.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'avi_writer.dart';
import 'camera_server.dart';
import 'env.dart';
import 'inspection.dart';
import 'self_test.dart';
import 'turbo_jpeg.dart';
import 'ui.dart';

/// All viewers and the time-lapse recorder share one encoder. No queued
/// frames and no JPEG work when there are no consumers.
class JpegFeed {
  final _port = ReceivePort();
  SendPort? _worker;
  Completer<Uint8List>? _waiting;
  bool _encoding = false;
  bool _closed = false;
  int total = 0;
  int quality = 75;

  Future<void> start() async {
    _port.listen((data) {
      if (data is SendPort) {
        if (_closed) {
          data.send(null);
          _port.close();
        } else {
          _worker = data;
        }
        return;
      }
      _encoding = false;
      final waiting = _waiting;
      _waiting = null;
      if (data is Uint8List) {
        total++;
        waiting?.complete(data);
      } else {
        waiting?.completeError(StateError('JPEG encoding failed: $data'));
      }
    });
    try {
      await Isolate.spawn(_encoder, _port.sendPort, onError: _port.sendPort);
    } catch (_) {
      _port.close();
      rethrow;
    }
  }

  Future<Uint8List> next() {
    if (_closed) throw StateError('Camera feed closed');
    return (_waiting ??= Completer<Uint8List>()).future.timeout(
      const Duration(seconds: 8),
    );
  }

  void offer(CameraFrame frame) {
    if (_worker == null || _encoding || _waiting == null || _closed) return;
    _encoding = true;
    final bytes = TransferableTypedData.fromList([frame.pixels]);
    _worker!.send((bytes, frame.width, frame.height, quality));
  }

  void close() {
    _closed = true;
    _worker?.send(null);
    if (_worker != null) _port.close();
    _waiting?.completeError(StateError('Camera stopped'));
    _waiting = null;
  }

  static Future<void> _encoder(SendPort out) async {
    final port = ReceivePort();
    var turbo = demoEnv('JPEG') == 'dart' ? null : TurboJpeg.load();
    out.send(port.sendPort);
    await for (final request in port) {
      if (request == null) break;
      try {
        final (pixels, width, height, quality) =
            request as (TransferableTypedData, int, int, int);
        final bytes = pixels.materialize();
        if (turbo != null) {
          final jpeg = turbo.encode(
            bytes.asUint8List(),
            width,
            height,
            quality,
          );
          if (jpeg != null) {
            out.send(jpeg);
            continue;
          }
          turbo = null;
        }
        final image = img.Image.fromBytes(
          width: width,
          height: height,
          bytes: bytes,
          numChannels: 4,
        );
        out.send(img.encodeJpg(image, quality: quality));
      } catch (e) {
        out.send('$e');
      }
    }
    port.close();
  }
}

abstract class WebCameraState<T extends InspectionPage>
    extends InspectionState<T> {
  final feed = JpegFeed();
  CameraServer? server;
  Timer? _timer;
  int _count = 0;
  int fps = 0;
  bool get writable => false;
  int get defaultPort => 8080;
  String url = 'Starting…';
  String? failure;
  bool get shortPassword => false;
  bool showPassword = false;

  Map<String, Object> details() => {};
  void control(String name, double value) => throw ArgumentError(name);
  Uint8List? get progress => null;
  @override
  void initState() {
    super.initState();
    startServer();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() {
        fps = feed.total - _count;
        _count = feed.total;
      });
    });
  }

  Future<void> startServer() async {
    try {
      await feed.start();
      if (!mounted) return;
      final testing = demoEnv('SELFTEST') != null;
      final bind = InternetAddress(
        testing ? '127.0.0.1' : demoEnv('BIND') ?? '0.0.0.0',
      );
      final instance = CameraServer(
        password: testing ? null : demoEnv('PASSWORD'),
        shortPassword: shortPassword,
        nextFrame: feed.next,
        change: writable ? control : null,
        progress: () => progress,
        status: () => {
          'camera': widget.camera.info.model ?? 'Camera',
          'size': '$previewSize',
          'fps': fps,
          ...details(),
        },
      );
      await instance.start(
        bind,
        testing ? 0 : demoInt('PORT', defaultPort, max: 65535),
      );
      if (!mounted) {
        await instance.close();
        return;
      }
      server = instance;
      var host = bind.address;
      if (host == '0.0.0.0') {
        final interfaces = await NetworkInterface.list(
          type: InternetAddressType.IPv4,
        );
        host =
            interfaces.expand((nic) => nic.addresses).firstOrNull?.address ??
            Platform.localHostname;
      }
      if (mounted) setState(() => url = 'http://$host:${instance.port}');
    } catch (e) {
      if (mounted) setState(() => failure = 'Server unavailable • $e');
    }
  }

  @override
  void Function(CameraFrame) get frameHandler => _onFrame;

  void _onFrame(CameraFrame frame) => feed.offer(frame);
  @override
  void dispose() {
    _timer?.cancel();
    server?.close();
    feed.close();
    super.dispose();
  }

  List<Widget> networkControls() => [
    DemoText(
      failure ?? url,
      bold: true,
      color: failure == null ? DemoColors.good : DemoColors.accent2,
      size: 21,
    ),
    if (failure == null) ...[
      DemoText(
        '${server?.viewers ?? 0} watching  •  $fps fps encoded',
        size: 21,
        color: DemoColors.dim,
      ),
      DemoButton(
        key: const ValueKey('password'),
        label: showPassword ? 'Hide password' : 'Show login',
        height: 62,
        onPressed: () => setState(() => showPassword = !showPassword),
      ),
      if (showPassword && server != null)
        SelectableText(
          'camera  /  ${server!.password}',
          style: TextStyle(fontSize: 21 * unitOf(context)),
        ),
    ],
  ];

  Future<void> checkWeb(SelfTest t) async {
    await t.until(() => server != null || failure != null, 'HTTP server');
    if (failure != null) throw StateError(failure!);
    final endpoint = server!;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    Future<HttpClientResponse> get(
      String path, {
      bool auth = true,
      bool post = false,
    }) async {
      final req = await client.openUrl(
        post ? 'POST' : 'GET',
        Uri.parse('http://127.0.0.1:${endpoint.port}$path'),
      );
      if (auth) req.headers.set('Authorization', endpoint.authorization);
      if (post) req.headers.set('X-Picam-Control', '1');
      return req.close().timeout(const Duration(seconds: 10));
    }

    try {
      final locked = await get('/stream.mjpg', auth: false);
      t.check(locked.statusCode == 401, 'stream requires login');
      await locked.drain<void>();
      final html = await utf8.decoder.bind(await get('/')).join();
      t.check(
        html.contains('/stream.mjpg') && html.contains('<h1>$title</h1>'),
        'browser panel',
      );
      final info = jsonDecode(
        await utf8.decoder.bind(await get('/status.json')).join(),
      );
      t.check(info['camera'] != null, 'JSON status');
      final jpg = BytesBuilder();
      await (await get('/snapshot.jpg')).forEach(jpg.add);
      final size = jpegSize(jpg.takeBytes());
      t.check(
        size.width == previewSize.width,
        'JPEG ${size.width} × ${size.height}',
      );
      final ctrl = await get('/control?name=brightness&value=0.25', post: true);
      t.check(
        writable
            ? ctrl.statusCode == 204 && widget.camera.brightness == .25
            : ctrl.statusCode == 405,
        'control permissions',
      );
      await ctrl.drain<void>();
      if (writable) {
        final reset = await get('/control?name=reset&value=0', post: true);
        await reset.drain<void>();
        t.check(widget.camera.brightness == 0, 'reset camera controls');
      }
      final response = await get('/stream.mjpg');
      final timer = Stopwatch()..start();
      var packets = 0;
      var prev = 0;
      await for (final bytes in response.timeout(const Duration(seconds: 8))) {
        for (final v in bytes) {
          if (prev == 255 && v == 217) packets++;
          prev = v;
        }
        if (packets >= 6) break;
      }
      t.check(
        packets >= 6 &&
            response.headers
                .value('content-type')!
                .contains('multipart/x-mixed-replace'),
        'six MJPEG frames in ${timer.elapsedMilliseconds} ms',
      );
    } finally {
      client.close(force: true);
    }
  }
}
