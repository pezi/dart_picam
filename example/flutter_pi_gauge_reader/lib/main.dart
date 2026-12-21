// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

import 'dial.dart';
import 'display.dart';
import 'history.dart';
import 'sample.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Gauge reader', builder: GaugeReader.new));
}

class GaugeReader extends InspectionPage {
  const GaugeReader(super.camera, {super.key});
  @override
  State<GaugeReader> createState() => _GaugeReaderState();
}

class _GaugeReaderState extends StudioState<GaugeReader> {
  final testMode = demoEnv('SELFTEST') != null;
  final sampleMode = demoEnv('SAMPLE') == '1';
  late final directory = Directory(
    '${demoDirectory('gauge_reader')}${testMode
        ? '/test'
        : sampleMode
        ? '/sample'
        : ''}',
  );
  GaugeLog? log;
  late NeedleDetector detector;
  late Tracker tracker;
  double? fraction;
  final _watch = Stopwatch()..start();
  int _lastFrame = -1000, _retry = 0;
  Timer? _expiry;
  Uint8List? _sample;

  // Pending calibration is independent of the active log until Save.
  final points = <Offset>[];
  bool clockwise = true, full = false, rangePage = false;
  Needle needle = Needle.dark;
  double minimum = 0, maximum = 100;
  String unit = '°C';
  String? editing;

  @override
  String get title => sampleMode ? 'Sample gauge' : 'Gauge reader';

  @override
  void initState() {
    super.initState();
    try {
      if (!testMode) {
        final saved = GaugeLog.load(directory);
        if (sampleMode && saved == null) {
          _startSample();
        } else {
          _activate(saved);
        }
      }
    } catch (e) {
      message = 'Could not load calibration. $e';
    }
    if (sampleMode && !testMode) _animate();
  }

  Future<void> _startSample() => perform(() async {
    final dial = Dial(
      const Offset(320, 240),
      const Offset(192, 368),
      const Offset(448, 368),
      true,
      Needle.dark,
      0,
      100,
      '°C',
    );
    final sample = GaugeLog(
      directory,
      dial,
      DateTime.now().microsecondsSinceEpoch,
      10,
    );
    await sample.save(10);
    if (mounted) _activate(sample);
  });

  Future<void> _animate() async {
    const values = [
      20,
      25,
      30,
      40,
      50,
      60,
      65,
      60,
      52,
      48,
      42,
      38,
      34,
      32,
      28,
      25,
    ];
    var index = 0;
    while (mounted) {
      _sample = await sampleDial(values[index].toDouble());
      if (!mounted) return;
      index = (index + 1) % values.length;
      await Future<void>.delayed(const Duration(seconds: 3));
    }
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  void _activate(GaugeLog? next) {
    log = next;
    fraction = null;
    _retry = 0;
    if (next != null) {
      detector = NeedleDetector(next.dial);
      tracker = Tracker(next.dial);
    }
  }

  @override
  Uint8List render(CameraFrame frame) {
    final bytes = _sample ?? frame.pixels;
    final active = log;
    final now = _watch.elapsedMilliseconds;
    if (active == null ||
        frozen ||
        now - _lastFrame < 180 ||
        (sampleMode && _sample == null)) {
      return bytes;
    }
    _lastFrame = now;
    if (frame.width != 640 || frame.height != 480) {
      throw StateError('This gauge needs a 640 × 480 preview.');
    }
    final next = tracker.update(detector.read(bytes));
    if (next != fraction) setState(() => fraction = next);
    _expiry?.cancel();
    _expiry = Timer(const Duration(seconds: 2), () {
      tracker.update(null);
      if (mounted) setState(() => fraction = null);
    });
    if (next != null && !busy && now >= _retry && active.due(DateTime.now())) {
      _record();
    }
    return bytes;
  }

  Future<void> _record() => perform(() async {
    final active = log!;
    final reading = Reading(DateTime.now(), active.dial.value(fraction!));
    _retry = _watch.elapsedMilliseconds + 10000;
    await active.append(reading);
    _retry = 0;
  });

  void _calibrate() {
    if (current == null && picture.texture.value == null) return;
    _expiry?.cancel();
    fraction = null;
    final d = log?.dial;
    points.clear();
    clockwise = d?.clockwise ?? true;
    full = d != null && d.high == null;
    needle = d?.needle ?? Needle.dark;
    minimum = d?.minimum ?? 0;
    maximum = d?.maximum ?? 100;
    unit = d?.unit ?? '°C';
    rangePage = false;
    toggleFreeze();
  }

  void _resume(GaugeLog? next) {
    _activate(next);
    resetZoom();
    toggleFreeze();
  }

  bool get complete => points.length == (full ? 2 : 3);
  Dial _draft({bool geometryOnly = false}) => Dial(
    points[0],
    points[1],
    full ? null : points[2],
    clockwise,
    needle,
    geometryOnly ? 0 : minimum,
    geometryOnly ? 1 : maximum,
    unit,
  );

  @override
  void tapImage(Offset position) {
    if (!frozen || complete) return;
    final p = position.scale(view.width, view.height);
    setState(() {
      message = null;
      if (points.isNotEmpty && (points.first - p).distance < 60) {
        message = 'Move closer or tap farther from the pivot.';
        return;
      }
      points.add(p);
      if (complete) {
        try {
          _draft(geometryOnly: true);
        } on FormatException catch (e) {
          points.removeLast();
          message = e.message;
        }
      }
    });
  }

  @override
  String get hint {
    if (!frozen) {
      if (log == null) {
        return 'Face the dial squarely and keep the camera fixed.';
      }
      return fraction == null
          ? 'Waiting for one clear, steady needle.'
          : 'Check that the green line follows the needle.';
    }
    if (editing != null) return 'Enter a signed number using the keypad.';
    if (rangePage && full) {
      return 'Enter the values for one complete revolution.';
    }
    if (rangePage) return 'Enter the values at the blue and orange marks.';
    if (complete) return 'Check that the white arc follows the numbered scale.';
    return switch (points.length) {
      0 => 'Tap the centre of the needle pivot.',
      1 => 'Tap the minimum tick on the outer scale.',
      _ => 'Tap the maximum tick on the outer scale.',
    };
  }

  @override
  CustomPainter? get markings {
    if (frozen) {
      return DialOverlay(
        List.of(points),
        complete ? _draft(geometryOnly: true) : null,
        null,
      );
    }
    final d = log?.dial;
    return d == null
        ? null
        : DialOverlay([d.center, d.low, ?d.high], d, fraction);
  }

  Widget _button(
    String key,
    String label,
    VoidCallback? action, {
    bool primary = false,
  }) => DemoButton(
    key: ValueKey(key),
    label: label,
    height: 66,
    primary: primary,
    onPressed: action,
  );

  Widget _pair(Widget a, Widget b) => Row(
    children: [
      Expanded(child: a),
      SizedBox(width: 10 * unitOf(context)),
      Expanded(child: b),
    ],
  );

  @override
  List<Widget> controls() {
    final active = log;
    if (frozen) return _setup();
    if (active == null) {
      return [
        const DemoText(
          'Set up a dial',
          size: 28,
          bold: true,
          color: DemoColors.good,
        ),
        const DemoText(
          '1   Fill the view with one dial.\n\n2   Freeze the view and tap the pivot, minimum and maximum.\n\n3   Set the scale and needle colour.',
          size: 23,
        ),
        _button('calibrate', 'Freeze & calibrate', _calibrate, primary: true),
        const DemoText(
          'Use a circular dial with evenly spaced ticks.',
          size: 20,
          color: DemoColors.dim,
        ),
      ];
    }
    final d = active.dial;
    return [
      DemoPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DemoText(
              fraction == null ? 'NO STABLE READING' : 'CURRENT READING',
              size: 18,
              bold: true,
              color: fraction == null ? DemoColors.accent2 : DemoColors.good,
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: DemoText(
                '${fraction == null ? '—' : d.format(d.value(fraction!))} ${d.unit}',
                size: 55,
                bold: true,
              ),
            ),
            DemoText(
              '${d.format(d.minimum)} – ${d.format(d.maximum)} ${d.unit}',
              size: 20,
              color: DemoColors.dim,
            ),
          ],
        ),
      ),
      Trend(active),
      DemoChoice<int>(
        keyPrefix: 'interval',
        values: intervals.keys.toList(),
        selected: active.seconds,
        height: 52,
        label: (i) => intervals[i]!,
        onSelected: (i) => perform(() => active.save(i)),
      ),
      _button(
        'log',
        'Log now',
        fraction == null ? null : _record,
        primary: true,
      ),
      _button('calibrate', 'Recalibrate', _calibrate),
    ];
  }

  List<Widget> _setup() {
    if (editing != null) {
      return [
        NumberPad(
          editing!,
          editing == 'Minimum' ? minimum : maximum,
          (value) => setState(() {
            if (value != null) {
              if (editing == 'Minimum') {
                minimum = value;
              } else {
                maximum = value;
              }
            }
            editing = null;
          }),
        ),
      ];
    }
    if (rangePage) {
      return [
        const DemoText('2 / 2    Scale', bold: true, color: DemoColors.good),
        _pair(
          _button(
            'min',
            'Min   $minimum',
            () => setState(() => editing = 'Minimum'),
          ),
          _button(
            'max',
            'Max   $maximum',
            () => setState(() => editing = 'Maximum'),
          ),
        ),
        if (minimum >= maximum)
          const DemoText(
            'Maximum must exceed minimum.',
            size: 20,
            color: DemoColors.accent2,
          ),
        DemoChoice<String>(
          keyPrefix: 'unit',
          values: Dial.units,
          selected: unit,
          height: 56,
          label: (s) => s.isEmpty ? 'None' : s,
          onSelected: (s) => setState(() => unit = s),
        ),
        const DemoText('Needle', size: 20, color: DemoColors.dim),
        DemoChoice<Needle>(
          keyPrefix: 'needle',
          values: Needle.values,
          selected: needle,
          height: 60,
          label: (n) => n.name,
          onSelected: (n) => setState(() => needle = n),
        ),
        _pair(
          _button('back', 'Back', () => setState(() => rangePage = false)),
          _button(
            'save',
            'Start',
            minimum >= maximum ? null : _save,
            primary: true,
          ),
        ),
        if (log != null)
          const DemoText(
            'Start creates a new log. The previous CSV stays on disk.',
            size: 18,
            color: DemoColors.dim,
          ),
      ];
    }
    return [
      const DemoText(
        '1 / 2    Mark the dial',
        bold: true,
        color: DemoColors.good,
      ),
      for (final (i, name) in [
        'Pivot',
        'Minimum',
        if (!full) 'Maximum',
      ].indexed)
        DemoText(
          '${i + 1}     $name',
          bold: i == points.length,
          color: i < points.length
              ? DemoColors.good
              : i == points.length
              ? DemoColors.text
              : DemoColors.dim,
        ),
      DemoChoice<bool>(
        keyPrefix: 'full',
        values: const [false, true],
        selected: full,
        height: 58,
        label: (v) => v ? 'Full turn' : 'Arc',
        onSelected: (v) => setState(() {
          full = v;
          if (v && points.length == 3) points.removeLast();
          message = null;
        }),
      ),
      DemoChoice<bool>(
        keyPrefix: 'cw',
        values: const [true, false],
        selected: clockwise,
        height: 58,
        label: (v) => v ? 'Clockwise' : 'Anticlockwise',
        onSelected: (v) => setState(() {
          clockwise = v;
          if (complete) {
            try {
              _draft(geometryOnly: true);
            } on FormatException catch (e) {
              points.removeLast();
              message = e.message;
            }
          }
        }),
      ),
      zoomButtons,
      _pair(
        _button(
          'undo',
          'Undo',
          points.isEmpty
              ? null
              : () => setState(() {
                  points.removeLast();
                  message = null;
                }),
        ),
        _button(
          'next',
          'Next',
          complete ? () => setState(() => rangePage = true) : null,
          primary: true,
        ),
      ),
      _button('cancel', 'Cancel', () => _resume(log)),
    ];
  }

  Future<void> _save() => perform(() async {
    final next = GaugeLog(
      directory,
      _draft(),
      DateTime.now().microsecondsSinceEpoch,
      60,
    );
    await next.save(next.seconds);
    if (mounted) _resume(next);
  });

  @override
  Future<void> selfTest(SelfTest t) async {
    _sample = await sampleDial(50);
    final start = picture.total;
    await t.until(() => picture.total > start + 3, 'sample dial');
    await t.tap('calibrate');
    await t.tap('view');
    await t.tap('view', fx: .30, fy: .7667);
    await t.tap('view', fx: .70, fy: .7667);
    await t.screenshot('marks');
    await t.tap('next');
    await t.tap('max');
    for (final key in ['1', '0', '0']) {
      await t.tap('digit-$key');
    }
    await t.tap('done');
    await t.tap('unit-kPa');
    t.check(unit == 'kPa', 'unit selection');
    await t.tap('unit-°C');
    await t.tap('save');
    await t.until(
      () => log?.readings.isNotEmpty == true && !busy,
      'automatic reading',
    );
    await t.tap('interval-0');
    await t.until(() => !busy, 'manual mode');
    for (final value in [65, 40, 30, 55]) {
      _sample = await sampleDial(value.toDouble());
      await t.until(
        () => fraction != null && (fraction! * 100 - value).abs() < 1,
        'needle at $value',
      );
      await t.tap('log');
      await t.until(() => !busy, 'manual log');
    }
    final stored = GaugeLog.load(directory)!;
    t.check(
      stored.seconds == 0 &&
          stored.dial.unit == '°C' &&
          stored.dial.maximum == 100,
      'saved settings',
    );
    t.check(
      stored.readings.length == 5 &&
          (stored.readings.first.value - 50).abs() < 1 &&
          (stored.readings.last.value - 55).abs() < 1,
      'automatic and manual readings',
    );
    await t.screenshot('trend');
    await t.tap('chart', fx: .01);
    await t.screenshot('history');
    await t.tap('calibrate');
    await t.tap('zoom-2');
    await t.tap('cancel');
    t.check(
      !frozen && zoom == 1 && log?.id == stored.id,
      'cancel preserves history',
    );
  }
}
