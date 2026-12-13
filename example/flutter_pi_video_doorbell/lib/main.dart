// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dart_periphery/dart_periphery.dart' as hw;
import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

import 'doorbell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Video doorbell', builder: VideoDoorbell.new));
}

class VideoDoorbell extends InspectionPage {
  const VideoDoorbell(super.camera, {super.key});

  @override
  State<VideoDoorbell> createState() => _VideoDoorbellState();
}

class _VideoDoorbellState extends InspectionState<VideoDoorbell> {
  @override
  String get title => 'Video doorbell';

  final folder = Directory(demoDirectory('doorbell'));
  final pin = demoInt('GPIO', 17, max: 1023);
  final chip = demoInt('GPIO_CHIP', 0, max: 255);
  final watch = Stopwatch()..start();
  final button = DoorButton();
  hw.GPIO? line;
  Timer? poll;
  Uri? webhook;
  List<File> photos = [];
  int index = 0;
  int lastRing = -3000;
  bool? idle;
  String status = 'Notifications off';

  @override
  String get hint => frozen
      ? 'Visitor ${index + 1} of ${photos.length}   •   ${photos[index].uri.pathSegments.last.substring(8, 23)}'
      : 'A button press saves a timestamped visitor photo.';
  @override
  void initState() {
    super.initState();
    try {
      photos = visitors(folder);
    } catch (e) {
      message = 'History unavailable • $e';
    }
    final url = demoEnv('WEBHOOK');
    if (url != null && demoEnv('SELFTEST') == null) {
      final endpoint = Uri.tryParse(url);
      if (endpoint != null &&
          (endpoint.scheme == 'https' || endpoint.scheme == 'http') &&
          endpoint.host.isNotEmpty) {
        webhook = endpoint;
        status = 'Notifications on';
      } else {
        status = 'Invalid webhook address';
      }
    }
    if (demoEnv('GPIO') != 'off') connect();
  }

  void connect() {
    try {
      final config = hw.GPIOconfig.defaultValues()
        ..bias = hw.GPIObias.gpioBiasPullUp
        ..label = 'picam-doorbell';
      line = hw.GPIO.advanced(pin, config, chip);
      idle = line!.read();
      poll = Timer.periodic(const Duration(milliseconds: 20), (_) {
        try {
          final high = line!.read();
          if (high != idle) setState(() => idle = high);
          if (button.update(!high, watch.elapsedMilliseconds)) ring();
        } catch (e) {
          disconnect();
          setState(() => message = 'Button unavailable • $e');
        }
      });
    } catch (e) {
      disconnect();
      message = 'Button unavailable • $e';
    }
  }

  void disconnect() {
    poll?.cancel();
    line?.dispose();
    line = null;
  }

  @override
  void dispose() {
    disconnect();
    super.dispose();
  }

  Future<void> ring() async {
    if (busy || watch.elapsedMilliseconds - lastRing < 3000) return;
    lastRing = watch.elapsedMilliseconds;
    if (frozen) toggleFreeze();
    await perform(() async {
      final at = DateTime.now();
      final name = 'visitor_${timeStamp(at)}_${at.microsecondsSinceEpoch}.jpg';
      final jpeg = await widget.camera.capturePhoto(
        size: const Resolution(1280, 960),
      );
      await folder.create(recursive: true);
      final tmp = File('${folder.path}/$name.part');
      await tmp.writeAsBytes(jpeg, flush: true);
      final photo = await tmp.rename('${folder.path}/$name');
      photos.insert(0, photo);
      index = 0;
      message = 'Visitor recorded   •   ${timeStamp(at)}';
      final endpoint = webhook;
      if (endpoint != null) unawaited(notify(endpoint, at, name));
    });
  }

  Future<void> notify(Uri endpoint, DateTime at, String name) async {
    status = 'Sending notification…';
    final generation = lastRing;
    String result;
    try {
      await notifyVisitor(endpoint, at, name);
      result = 'Notification delivered';
    } catch (_) {
      result = 'Notification failed • photo saved';
    }
    if (mounted && lastRing == generation) setState(() => status = result);
  }

  Future<void> review(int number) => perform(() async {
    final bytes = await photos[number].readAsBytes();
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 640,
      allowUpscaling: false,
    );
    try {
      final frame = await codec.getNextFrame();
      index = number;
      holdPhoto(frame.image);
    } finally {
      codec.dispose();
    }
  });

  @override
  List<Widget> controls() => [
    DemoText(
      line == null
          ? 'Screen button only'
          : 'GPIO $pin   •   ${idle == true ? "Ready" : "Pressed"}',
      bold: true,
      color: line == null ? DemoColors.accent2 : DemoColors.good,
    ),
    DemoText(status, size: 21, color: DemoColors.dim),
    if (!frozen) ...[
      DemoButton(
        key: const ValueKey('ring'),
        label: busy ? 'Saving…' : 'Ring bell',
        primary: true,
        icon: Icons.notifications_active,
        onPressed: ring,
      ),
      DemoText('${photos.length} visitor photos', bold: true),
      if (photos.isNotEmpty)
        GestureDetector(
          key: const ValueKey('latest'),
          onTap: () => review(0),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.file(
              photos.first,
              height: 170 * unitOf(context),
              fit: BoxFit.cover,
              cacheWidth: 320,
              errorBuilder: (_, _, _) => const DemoText('Unreadable photo'),
            ),
          ),
        ),
      DemoButton(
        key: const ValueKey('history'),
        label: 'Visitor history',
        onPressed: photos.isEmpty ? null : () => review(0),
      ),
    ] else ...[
      DemoButton(
        key: const ValueKey('back'),
        label: 'Live view',
        primary: true,
        onPressed: toggleFreeze,
      ),
      DemoButton(
        label: 'Older',
        onPressed: index + 1 < photos.length ? () => review(index + 1) : null,
      ),
      DemoButton(
        label: 'Newer',
        onPressed: index > 0 ? () => review(index - 1) : null,
      ),
    ],
  ];

  @override
  Future<void> selfTest(SelfTest t) async {
    if (demoEnv('GPIO') != 'off') {
      t.check(line != null && idle != null, 'GPIO $pin input, high=$idle');
    }
    final key = DoorButton();
    t.check(
      !key.update(true, 10) &&
          !key.update(false, 30) &&
          !key.update(true, 45) &&
          key.update(true, 100) &&
          !key.update(true, 600),
      'debounced one press',
    );
    final local = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final event = Completer<String>();
    local.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      req.response.statusCode = 204;
      await req.response.close();
      event.complete(body);
    });
    try {
      webhook = Uri.parse('http://127.0.0.1:${local.port}/');
      final before = photos.length;
      await t.tap('ring');
      await t.until(() => !busy, 'visitor capture');
      final body = jsonDecode(
        await event.future.timeout(const Duration(seconds: 8)),
      );
      t.check(
        photos.length == before + 1 &&
            body['photo'] == photos.first.uri.pathSegments.last &&
            visitors(folder).first.path == photos.first.path,
        'snapshot ${t.imageSize(photos.first.path)}, history and local webhook',
      );
      await t.tap('history');
      await t.until(() => !busy, 'review');
      t.check(frozen, 'review visitor photo');
      await t.screenshot('visitor');
      await t.tap('back');
      t.check(!frozen, 'live again');
    } finally {
      await local.close(force: true);
    }
  }
}
