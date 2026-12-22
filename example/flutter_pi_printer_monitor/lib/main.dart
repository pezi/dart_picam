// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:picam_demo_kit/camera_web.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: '3D printer monitor', builder: PrinterMonitor.new));
}

class PrinterMonitor extends InspectionPage {
  const PrinterMonitor(super.camera, {super.key});

  @override
  State<PrinterMonitor> createState() => _PrinterMonitorState();
}

class _PrinterMonitorState extends WebCameraState<PrinterMonitor> {
  @override
  String get title => '3D printer monitor';

  int interval = 30;
  final elapsed = Stopwatch();
  Timer? timer;
  Directory? folder;
  File? video;
  final frames = <String>[];
  Uint8List? latest;
  bool review = false;
  bool exporting = false;
  bool get active => elapsed.isRunning;
  String get session => active
      ? 'Monitoring'
      : exporting
      ? 'Exporting'
      : video != null
      ? 'Finished'
      : folder == null
      ? 'Ready'
      : 'Paused';
  @override
  int get defaultPort => 8081;
  @override
  bool get shortPassword => true;
  @override
  Uint8List? get progress => latest;
  @override
  String get hint => review
      ? 'Last progress photo. Remote viewers still see the live picture.'
      : 'Aim at the build plate and choose the interval between photos.';
  @override
  Map<String, Object> details() => {
    'session': session,
    'elapsed': clock(elapsed.elapsed),
    'frames': frames.length,
    'latest': frames.isEmpty ? '' : frames.last.split('/').last,
  };

  @override
  Widget preview() => review && latest != null
      ? Image.memory(latest!, fit: BoxFit.contain)
      : super.preview();

  @override
  void dispose() {
    timer?.cancel();
    elapsed.stop();
    super.dispose();
  }

  Future<void> start() => perform(() async {
    final root = await Directory(demoDirectory('printer_monitor'))
        .create(recursive: true);
    final dir = await root.createTemp('print_${timeStamp()}_');
    if (!mounted) return;
    folder = dir;
    video = null;
    latest = null;
    review = false;
    frames.clear();
    elapsed
      ..reset()
      ..start();
    timer = Timer.periodic(Duration(seconds: interval), (_) {
      if (!busy && active) perform(snapshot);
    });
    await snapshot();
  });

  Future<void> snapshot() async {
    final bytes = await feed.next();
    final name =
        'step_${frames.length.toString().padLeft(6, "0")}_${timeStamp()}.jpg';
    final file = await File('${folder!.path}/$name')
        .writeAsBytes(bytes, flush: true);
    frames.add(file.path);
    latest = bytes;
  }

  Future<void> finish() => perform(() async {
    timer?.cancel();
    elapsed.stop();
    review = false;
    if (frames.isEmpty) {
      folder = null;
      throw StateError('No snapshots were captured');
    }
    exporting = true;
    try {
      final path = '${folder!.path}/print.avi';
      final count = await makeMovie(List.of(frames), path);
      video = File(path);
      message = count < frames.length
          ? 'The film ends after $count of ${frames.length} photos: '
                'a file can be 2 GB at most. ${video!.path}'
          : 'Saved $count photos and ${video!.path}';
    } finally {
      exporting = false;
    }
  });

  @override
  List<Widget> controls() => [
    ...networkControls(),
    DemoText('$session   •   ${clock(elapsed.elapsed)}', size: 28, bold: true),
    DemoText(
      '${frames.length} photos   •   every $interval s',
      color: DemoColors.dim,
    ),
    if (!active) ...[
      DemoChoice<int>(
        keyPrefix: 'interval',
        values: const [1, 10, 30, 60, 300],
        selected: interval,
        label: (v) => v >= 60 ? '${v ~/ 60} min' : '$v s',
        onSelected: (v) => setState(() => interval = v),
      ),
      if (folder != null && video == null)
        DemoButton(label: 'Retry export', onPressed: finish),
      DemoButton(
        key: const ValueKey('start'),
        label: exporting ? 'Exporting…' : 'Start time-lapse',
        primary: true,
        onPressed: start,
      ),
    ] else ...[
      DemoButton(
        key: const ValueKey('finish'),
        label: 'Finish & save AVI',
        primary: true,
        onPressed: finish,
      ),
      DemoButton(
        key: const ValueKey('snap'),
        label: 'Take snapshot',
        height: 65,
        onPressed: () => perform(snapshot),
      ),
    ],
    if (latest != null)
      DemoButton(
        key: const ValueKey('review'),
        label: review ? 'Return to live' : 'Last snapshot',
        height: 65,
        onPressed: () => setState(() => review = !review),
      ),
  ];

  @override
  Future<void> selfTest(SelfTest t) async {
    await t.tap('interval-1');
    await t.tap('start');
    await t.until(() => frames.length >= 2 && !busy, 'automatic snapshots');
    await checkWeb(t);
    t.check(server!.password.length == 6, 'six-character demo password');
    // Start the taps just after a timed capture. During a capture the
    // controls ignore taps, so a timer tick can swallow the Finish tap.
    final before = frames.length;
    await t.until(() => frames.length > before && !busy, 'free camera');
    final automatic = frames.length;
    await t.tap('snap');
    await t.until(() => frames.length > automatic && !busy, 'manual snapshot');
    await t.tap('finish');
    await t.until(() => !active && !busy, 'export');
    if (video == null) throw StateError(message ?? 'Missing movie');
    final header = readAviHeader(video!.path);
    t.check(
      header.frames == frames.length && header.frames >= 3 && header.fps == 10,
      '${frames.length} JPEGs and ${header.width} × ${header.height} AVI',
    );
    await t.tap('review');
    t.check(review, 'last photo review');
    await t.screenshot('print');
  }
}

Future<int> makeMovie(List<String> files, String path) => Isolate.run(() async {
  final temp = '$path.part';
  final count = await exportAvi(files, temp, 10);
  await File(temp).rename(path);
  return count;
});
