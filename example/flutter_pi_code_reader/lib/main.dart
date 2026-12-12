// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// A kiosk that reads QR codes and barcodes: the live picture with the
// outline of the code it has just read, a card that says what the code
// holds, and the last scans.
//
// What a code holds is shown on the screen only. It is not saved and not
// printed.
//
// Settings (environment variables):
//   PICAM_DEMO_SCAN_SIZE=1280x960   size of the picture that is scanned
//   PICAM_DEMO_FORMATS=qr,ean13     look for these formats only (faster)
//   PICAM_DEMO_MIRROR=1             show the picture as a mirror does
//   PICAM_DEMO_ROTATE=180           camera mounted upside down
//   PICAM_DEMO_CAMERA=1             number of the camera
//   PICAM_DEMO_SELFTEST=/path/to/screenshot.png   self test, see the README

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

import 'code_content.dart';
import 'code_reader.dart';
import 'scan_log.dart';
import 'self_test.dart';
import 'test_codes.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    DemoApp(
      title: 'dart_picam code reader',
      builder: (camera) => ReaderPage(camera: camera),
    ),
  );
}

class ReaderPage extends StatefulWidget {
  const ReaderPage({super.key, required this.camera});

  final PiCamera camera;

  @override
  State<ReaderPage> createState() => ReaderPageState();
}

class ReaderPageState extends State<ReaderPage> {
  final GlobalKey screenKey = GlobalKey();

  static Resolution _scanSize() {
    final m = RegExp(r'^(\d+)x(\d+)$').firstMatch(demoEnv('SCAN_SIZE') ?? '');
    return m == null
        ? const Resolution(1280, 960)
        : Resolution(int.parse(m.group(1)!), int.parse(m.group(2)!));
  }

  static Set<CodeFormat> _formats() {
    final list = demoEnv('FORMATS');
    if (list == null) {
      return CodeFormat.defaults;
    }
    final (formats, unknown) = CodeFormat.parseList(list);
    if (unknown.isNotEmpty) {
      stdout.writeln(
        'PICAM_DEMO_FORMATS: ${unknown.join(', ')} not known; the formats '
        'are ${CodeFormat.values.map((f) => f.name).join(', ')}',
      );
    }
    return formats.isEmpty ? CodeFormat.defaults : formats;
  }

  /// The formats looked for.
  final Set<CodeFormat> formats = _formats();

  /// Whether the picture is shown as a mirror does. The codes are read in
  /// the picture as the camera sees it.
  final bool mirror = demoEnv('MIRROR') == '1';

  /// The picture that is shown is the picture that is scanned: a code
  /// needs about two pixels for its thinnest line.
  late final LivePicture picture = LivePicture(widget.camera, _scanSize());

  /// Size of the frames the camera delivers; a webcam may not have the
  /// size that was asked for.
  late int frameWidth = picture.size.width;
  late int frameHeight = picture.size.height;

  CodeReader? reader;

  /// The code in the newest scan, for its outline in the picture.
  final ValueNotifier<ScannedCode?> outline = ValueNotifier(null);

  /// Scans per second, updated about once per second.
  final ValueNotifier<double> scansPerSecond = ValueNotifier(0);

  /// A drawn picture shown in place of the camera's, for the self test.
  final ValueNotifier<ui.Image?> drawnPicture = ValueNotifier(null);

  /// Which codes are new scans, and the list of the last ones.
  final ScanLog log = ScanLog();

  /// The last scans, the newest first.
  List<Scan> get history => log.scans;

  /// The scan on the card.
  Scan? current;

  String? message;
  bool flash = false;
  Timer? _flashTimer;

  /// Whether the frames of the camera are scanned; not while a drawn
  /// picture is.
  bool cameraScans = true;

  // statistics for the self test
  int scans = 0;
  int scanMicros = 0;
  int decoderErrors = 0;
  int _rateScans = 0;
  final Stopwatch _rateWatch = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    picture
      ..onFrame = _onFrame
      ..onError = ((e) => setState(() => message = 'Camera: $e'))
      ..start();
    CodeReader.start(formats: formats).then(
      (started) {
        if (mounted) {
          reader = started;
        } else {
          started.close();
        }
      },
      onError: (Object e) {
        stdout.writeln('the code reader did not start: $e');
        if (mounted) {
          setState(() => message = 'The code reader did not start: $e');
        }
      },
    );
    SelfTest.start(screenKey, widget.camera, (t) => runSelfTest(t, this));
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    picture.dispose();
    reader?.close();
    drawnPicture.value?.dispose();
    super.dispose();
  }

  void _onFrame(CameraFrame frame) {
    if (frame.width != frameWidth || frame.height != frameHeight) {
      setState(() {
        frameWidth = frame.width;
        frameHeight = frame.height;
      });
    }
    final reader = this.reader;
    if (reader == null || !cameraScans) {
      return;
    }
    // `null` while the reader is busy with an earlier frame: it takes the
    // next one it is free for. The frame is copied before scan() returns.
    reader
        .scan(frame.pixels, frame.width, frame.height)
        ?.then(_onScan, onError: _onScanError);
  }

  void _onScanError(Object e) {
    // not the content of a code: the reader sends its own failures only
    stdout.writeln('scan failed: $e');
  }

  void _onScan(ScanResult result) {
    if (!mounted) {
      return;
    }
    scans++;
    scanMicros += result.micros;
    decoderErrors = result.errors;
    _rateScans++;
    final elapsed = _rateWatch.elapsedMilliseconds;
    if (elapsed >= 1000) {
      scansPerSecond.value = _rateScans * 1000 / elapsed;
      _rateScans = 0;
      _rateWatch
        ..reset()
        ..start();
    }
    final scan = log.add(result.code);
    outline.value = log.inView;
    if (scan == null) {
      return;
    }
    // a new scan: on the card, with a flash of the picture frame
    setState(() {
      current = scan;
      flash = true;
    });
    _flashTimer?.cancel();
    _flashTimer = Timer(const Duration(milliseconds: 450), () {
      if (mounted) {
        setState(() => flash = false);
      }
    });
  }

  /// Shows a scan from the list on the card again.
  void show(Scan scan) => setState(() => current = scan);

  /// Empties the list and the card.
  void clear() => setState(() {
    log.clear();
    current = null;
  });

  // ---- for the self test -----------------------------------------------------

  /// Scans the drawn picture [frame] in place of the camera's, the way a
  /// frame of the camera goes, until it gives a new scan on the card or
  /// [attempts] scans are over. Returns the number of scans and the time
  /// of the last one in microseconds.
  Future<({bool added, int scans, int micros})> scanDrawn(
    TestFrame frame, {
    int attempts = 6,
  }) async {
    final reader = this.reader!;
    cameraScans = false;
    while (reader.isBusy) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final image = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      frame.rgba,
      frame.width,
      frame.height,
      ui.PixelFormat.rgba8888,
      image.complete,
    );
    final previous = drawnPicture.value;
    drawnPicture.value = await image.future;
    previous?.dispose();
    final before = current;
    var micros = 0;
    for (var n = 1; n <= attempts; n++) {
      final result = await reader.scan(frame.rgba, frame.width, frame.height)!;
      micros = result.micros;
      _onScan(result);
      if (!identical(current, before)) {
        return (added: true, scans: n, micros: micros);
      }
    }
    return (added: false, scans: attempts, micros: micros);
  }

  /// Back to the picture of the camera.
  void resumeCamera() {
    drawnPicture.value?.dispose();
    drawnPicture.value = null;
    outline.value = null;
    cameraScans = true;
  }

  // ---- user interface ------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    return Scaffold(
      body: RepaintBoundary(
        key: screenKey,
        child: ColoredBox(
          color: DemoColors.background,
          child: Row(
            children: [
              Expanded(child: _picture(context)),
              SizedBox(width: 440 * u, child: _panel(context)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _picture(BuildContext context) {
    final u = unitOf(context);
    Widget view = Stack(
      fit: StackFit.expand,
      children: [
        LiveView(picture: picture, fit: BoxFit.fill),
        ValueListenableBuilder<ui.Image?>(
          valueListenable: drawnPicture,
          builder: (context, image, _) => image == null
              ? const SizedBox.shrink()
              : RawImage(image: image, fit: BoxFit.fill),
        ),
        const CustomPaint(painter: _FinderPainter()),
        ValueListenableBuilder<ScannedCode?>(
          valueListenable: outline,
          builder: (context, code, _) =>
              CustomPaint(painter: _OutlinePainter(code)),
        ),
      ],
    );
    if (mirror) {
      // picture and outline together
      view = Transform.flip(flipX: true, child: view);
    }
    return Padding(
      padding: EdgeInsets.all(16 * u),
      child: Center(
        child: AspectRatio(
          aspectRatio: frameWidth / frameHeight,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14 * u),
              border: Border.all(
                color: flash ? DemoColors.good : const Color(0x003DDC97),
                width: 8 * u,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14 * u),
              child: view,
            ),
          ),
        ),
      ),
    );
  }

  Widget _panel(BuildContext context) {
    final u = unitOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(4 * u, 20 * u, 20 * u, 20 * u),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const DemoText('Code reader', size: 38, bold: true),
          ValueListenableBuilder<double>(
            valueListenable: scansPerSecond,
            builder: (context, rate, _) => DemoText(
              message ??
                  (rate == 0
                      ? 'Starting…'
                      : '${rate.toStringAsFixed(rate < 10 ? 1 : 0)} scans '
                            'per second'),
              size: 18,
              color: message == null ? DemoColors.dim : DemoColors.accent2,
              maxLines: 2,
            ),
          ),
          SizedBox(height: 14 * u),
          DemoPanel(
            padding: 18,
            child: current == null ? _hint(context) : _card(context, current!),
          ),
          SizedBox(height: 14 * u),
          Row(
            children: [
              Expanded(
                child: DemoText(
                  history.isEmpty
                      ? 'No scans yet'
                      : 'Last scans (${history.length})',
                  key: const ValueKey('history-title'),
                  size: 22,
                  bold: true,
                ),
              ),
              DemoButton(
                key: const ValueKey('clear'),
                label: 'Clear',
                icon: Icons.delete_outline_rounded,
                height: 52,
                onPressed: history.isEmpty ? null : clear,
              ),
            ],
          ),
          SizedBox(height: 8 * u),
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.zero,
              itemCount: history.length,
              itemBuilder: (context, i) => _historyRow(context, i),
            ),
          ),
        ],
      ),
    );
  }

  Widget _hint(BuildContext context) {
    final u = unitOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.qr_code_scanner_rounded,
          size: 56 * u,
          color: DemoColors.dim,
        ),
        SizedBox(height: 10 * u),
        const DemoText(
          'Hold a QR code or a barcode in front of the camera.',
          size: 22,
        ),
        SizedBox(height: 6 * u),
        const DemoText(
          'A barcode has to cross the middle of the picture.',
          size: 18,
          color: DemoColors.dim,
        ),
      ],
    );
  }

  Widget _card(BuildContext context, Scan scan) {
    final u = unitOf(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: 300 * u),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 52 * u,
                  height: 52 * u,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: DemoColors.accentGradient,
                  ),
                  child: Icon(
                    iconOf(scan.content.kind),
                    size: 30 * u,
                    color: Colors.white,
                  ),
                ),
                SizedBox(width: 12 * u),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DemoText(
                        scan.content.kind.label,
                        key: const ValueKey('card-kind'),
                        size: 24,
                        bold: true,
                        color: DemoColors.good,
                        maxLines: 1,
                      ),
                      DemoText(
                        '${scan.code.format.label} · ${scan.clockTime}',
                        size: 17,
                        color: DemoColors.dim,
                        maxLines: 1,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: 12 * u),
            DemoText(
              scan.content.title,
              key: const ValueKey('card-title'),
              size: 27,
              bold: true,
              maxLines: 4,
            ),
            for (final (label, value) in scan.content.details)
              Padding(
                padding: EdgeInsets.only(top: 8 * u),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DemoText(label, size: 16, color: DemoColors.dim),
                    DemoText(value, size: 21, maxLines: 3),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _historyRow(BuildContext context, int index) {
    final u = unitOf(context);
    final scan = history[index];
    return GestureDetector(
      key: ValueKey('history-$index'),
      behavior: HitTestBehavior.opaque,
      onTap: () => show(scan),
      child: Container(
        margin: EdgeInsets.only(bottom: 8 * u),
        padding: EdgeInsets.symmetric(horizontal: 14 * u, vertical: 9 * u),
        decoration: BoxDecoration(
          color: identical(scan, current)
              ? DemoColors.keyPressed
              : DemoColors.key,
          borderRadius: BorderRadius.circular(16 * u),
          border: Border.all(color: Colors.white12),
        ),
        child: Row(
          children: [
            Icon(iconOf(scan.content.kind), size: 28 * u, color: Colors.white),
            SizedBox(width: 12 * u),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DemoText(scan.content.title, size: 19, maxLines: 1),
                  DemoText(
                    '${scan.content.kind.label} · ${scan.code.format.label}',
                    size: 15,
                    color: DemoColors.dim,
                    maxLines: 1,
                  ),
                ],
              ),
            ),
            SizedBox(width: 8 * u),
            DemoText(scan.clockTime, size: 15, color: DemoColors.dim),
          ],
        ),
      ),
    );
  }
}

/// The picture for a kind of content.
IconData iconOf(CodeKind kind) => switch (kind) {
  CodeKind.wifi => Icons.wifi_rounded,
  CodeKind.web => Icons.language_rounded,
  CodeKind.link => Icons.link_rounded,
  CodeKind.contact => Icons.person_rounded,
  CodeKind.email => Icons.mail_outline_rounded,
  CodeKind.phone => Icons.phone_rounded,
  CodeKind.sms => Icons.sms_outlined,
  CodeKind.place => Icons.place_outlined,
  CodeKind.calendar => Icons.event_rounded,
  CodeKind.product => Icons.shopping_bag_outlined,
  CodeKind.book => Icons.menu_book_rounded,
  CodeKind.text => Icons.notes_rounded,
};

/// Marks where to hold a code: the corners of the middle of the picture,
/// and the line a barcode has to cross.
class _FinderPainter extends CustomPainter {
  const _FinderPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xAAFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = size.shortestSide / 140;
    final area = Rect.fromLTRB(
      0.2 * size.width,
      0.2 * size.height,
      0.8 * size.width,
      0.8 * size.height,
    );
    final arm = size.shortestSide / 12;
    for (final (corner, dx, dy) in [
      (area.topLeft, 1, 1),
      (area.topRight, -1, 1),
      (area.bottomRight, -1, -1),
      (area.bottomLeft, 1, -1),
    ]) {
      canvas
        ..drawLine(corner, corner + Offset(dx * arm, 0), paint)
        ..drawLine(corner, corner + Offset(0, dy * arm), paint);
    }
    canvas.drawLine(
      Offset(0.32 * size.width, size.height / 2),
      Offset(0.68 * size.width, size.height / 2),
      paint..color = const Color(0x55FFFFFF),
    );
  }

  @override
  bool shouldRepaint(_FinderPainter old) => false;
}

/// The code that was read, marked in the picture: the outline of a
/// two-dimensional code, the line along which a barcode was read.
class _OutlinePainter extends CustomPainter {
  _OutlinePainter(this.code);

  final ScannedCode? code;

  @override
  void paint(Canvas canvas, Size size) {
    final code = this.code;
    if (code == null || code.outline.length < 2) {
      return;
    }
    final points = [
      for (final p in code.outline) Offset(p.x * size.width, p.y * size.height),
    ];
    final stroke = Paint()
      ..color = DemoColors.good
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (points.length == 2) {
      canvas.drawLine(
        points[0],
        points[1],
        stroke..strokeWidth = size.shortestSide / 50,
      );
      return;
    }
    final path = Path()..addPolygon(points, true);
    canvas
      ..drawPath(path, Paint()..color = const Color(0x403DDC97))
      ..drawPath(path, stroke..strokeWidth = size.shortestSide / 110);
  }

  @override
  bool shouldRepaint(_OutlinePainter old) => !identical(old.code, code);
}
