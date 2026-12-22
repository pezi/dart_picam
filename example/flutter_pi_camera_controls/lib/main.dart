// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// A control panel for the camera: exposure, white balance, picture
// settings and zoom as sliders for a touch screen, with the live picture,
// its histogram and what the camera reports about every frame.
//
// Settings (environment variables):
//   PICAM_DEMO_ROTATE=180     camera mounted upside down
//   PICAM_DEMO_DIR=...        where photos are saved (~/picam_captures)
//   PICAM_DEMO_SELFTEST=/path/to/screenshot.png   self test, see the README

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

import 'frame_stats.dart';
import 'self_test.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    DemoApp(
      title: 'dart_picam camera controls',
      builder: (camera) => ControlsPage(camera: camera),
    ),
  );
}

/// White balance: the presets of the camera, or gains set by hand.
const List<String> whiteBalanceChoices = [
  'auto',
  'daylight',
  'cloudy',
  'indoor',
  'tungsten',
  'fluorescent',
  'manual',
];

class ControlsPage extends StatefulWidget {
  const ControlsPage({super.key, required this.camera});

  final PiCamera camera;

  @override
  State<ControlsPage> createState() => ControlsPageState();
}

class ControlsPageState extends State<ControlsPage> {
  final GlobalKey screenKey = GlobalKey();
  late final LivePicture picture = LivePicture(
    widget.camera,
    const Resolution(640, 480),
  );

  /// Brightness and colour of the live picture.
  final ValueNotifier<FrameStats?> stats = ValueNotifier(null);
  FrameMetadata? metadata;
  Timer? _metadataTimer;
  int _frame = 0;
  String? message;

  // the settings, as shown by the sliders
  bool manualExposure = false;
  double shutterMicros = 10000;
  double gain = 1;
  double compensation = 0;
  MeteringMode metering = MeteringMode.centreWeighted;
  String whiteBalance = 'auto';
  double redGain = 1.5;
  double blueGain = 1.5;
  double brightness = 0;
  double contrast = 1;
  double saturation = 1;
  double sharpness = 1;
  double zoom = 1;

  PiCamera get _camera => widget.camera;

  /// The range of a control as the camera reports it, within [low]..[high].
  (double, double) _range(String name, double low, double high) {
    final range = _camera.info.controls[name];
    final min = range?.min, max = range?.max;
    return (
      min is num ? math.max(low, min.toDouble()) : low,
      max is num ? math.min(high, max.toDouble()) : high,
    );
  }

  late final (double, double) shutterRange = _range('ExposureTime', 50, 66000);
  late final (double, double) gainRange = _range('AnalogueGain', 1, 16);

  @override
  void initState() {
    super.initState();
    picture.onFrame = (frame) {
      // every third frame is enough for the histogram
      if (_frame++ % 3 == 0) {
        stats.value = FrameStats.measure(
          frame.pixels,
          frame.width,
          frame.height,
        );
      }
    };
    picture.onError = (e) => _say('The camera stream failed: $e');
    // A USB webcam keeps its settings when a program ends: start from what
    // the panel shows, not from what the last program left.
    _applyDefaults();
    picture.start();
    _metadataTimer = Timer.periodic(const Duration(milliseconds: 400), (_) {
      final next = _camera.metadata;
      if (mounted && next != null) {
        setState(() => metadata = next);
      }
    });
    SelfTest.start(screenKey, _camera, (test) => runSelfTest(test, this));
  }

  @override
  void dispose() {
    _metadataTimer?.cancel();
    picture.dispose();
    super.dispose();
  }

  void _say(String? text) {
    if (mounted) {
      setState(() => message = text);
    }
  }

  /// Changes a setting of the camera and shows the new value, or why the
  /// camera refused it.
  void _set(void Function() change) {
    try {
      setState(change);
      message = null;
    } on PicamException catch (e) {
      _say('$e');
    }
  }

  /// Sets the camera first: a camera that refuses leaves the panel as it is.
  void setManualExposure(bool manual) => _set(() {
    if (!manual) {
      _camera.exposureTime = null;
      _camera.analogueGain = null;
      manualExposure = false;
      return;
    }
    var shutter = shutterMicros;
    var newGain = gain;
    final m = metadata;
    if (!manualExposure && m != null) {
      // start from what the automatic chose
      shutter = m.exposureTime.inMicroseconds.toDouble().clamp(
        shutterRange.$1,
        shutterRange.$2,
      );
      newGain = m.analogueGain.clamp(gainRange.$1, gainRange.$2);
    }
    _camera.exposureTime = Duration(microseconds: shutter.round());
    try {
      _camera.analogueGain = newGain;
    } on PicamException {
      // a webcam can have the one without the other: not half manual
      _camera.exposureTime = null;
      rethrow;
    }
    shutterMicros = shutter;
    gain = newGain;
    manualExposure = true;
  });

  void setWhiteBalance(String choice) => _set(() {
    if (choice == 'manual') {
      var red = redGain;
      var blue = blueGain;
      // start from what the automatic chose
      final m = metadata;
      if (m != null && m.colourGainRed > 0 && m.colourGainBlue > 0) {
        red = m.colourGainRed.clamp(0.5, 4);
        blue = m.colourGainBlue.clamp(0.5, 4);
      }
      _camera.setColourGains(red, blue);
      redGain = red;
      blueGain = blue;
    } else {
      _camera.whiteBalance = WhiteBalance.values.byName(choice);
    }
    whiteBalance = choice;
  });

  void reset() {
    setState(() {
      manualExposure = false;
      compensation = 0;
      metering = MeteringMode.centreWeighted;
      whiteBalance = 'auto';
      brightness = 0;
      contrast = 1;
      saturation = 1;
      sharpness = 1;
      zoom = 1;
      message = null;
    });
    _applyDefaults();
  }

  /// Sets the camera to what the panel shows after [reset]. Every setting
  /// on its own: a camera without one of them, such as a USB webcam
  /// without zoom, still gets the others.
  void _applyDefaults() {
    for (final apply in <void Function()>[
      () => _camera.exposureTime = null,
      () => _camera.analogueGain = null,
      () => _camera.exposureCompensation = 0,
      () => _camera.meteringMode = MeteringMode.centreWeighted,
      () => _camera.whiteBalance = WhiteBalance.auto,
      () => _camera.brightness = 0,
      () => _camera.contrast = 1,
      () => _camera.saturation = 1,
      () => _camera.sharpness = 1,
      () => _camera.zoom = 1,
    ]) {
      try {
        apply();
      } on PicamException {
        // nothing to reset where the camera has no such setting
      }
    }
  }

  /// The last photo taken.
  String? photoPath;
  bool _busy = false;

  Future<void> takePhoto() async {
    if (_busy) {
      return;
    }
    _busy = true;
    try {
      final directory = demoDirectory('picam_captures');
      Directory(directory).createSync(recursive: true);
      final path = await _camera.takePhoto(
        '$directory/photo_${timeStamp()}.jpg',
      );
      photoPath = path;
      _say('Saved $path (${fileSize(File(path).lengthSync())})');
    } catch (e) {
      _say('The photo failed: $e');
    } finally {
      _busy = false;
    }
  }

  // ---- user interface ------------------------------------------------------

  static String _shutter(double micros) => micros >= 1000000 / 3
      ? '${(micros / 1000000).toStringAsFixed(1)} s'
      : '1/${(1000000 / micros).round()} s';

  String get _report {
    final m = metadata;
    if (m == null) {
      return 'waiting for the camera…';
    }
    final fps = '${picture.shownFps.value.toStringAsFixed(0)} fps';
    if (m.exposureTime <= Duration.zero) {
      // a USB webcam says nothing about its exposure and its colours
      return 'this camera does not report its exposure  ·  $fps';
    }
    return '${_shutter(m.exposureTime.inMicroseconds.toDouble())}  ·  '
        'gain ${(m.analogueGain * m.digitalGain).toStringAsFixed(2)}  ·  '
        '${m.lux.round()} lux  ·  ${m.colourTemperature} K  ·  '
        'red ${m.colourGainRed.toStringAsFixed(2)} '
        'blue ${m.colourGainBlue.toStringAsFixed(2)}  ·  $fps';
  }

  @override
  Widget build(BuildContext context) {
    final u = unitOf(context);
    Widget section(String title, List<Widget> children) => Padding(
      padding: EdgeInsets.only(bottom: 14 * u),
      child: DemoPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(left: 6 * u, bottom: 8 * u),
              child: DemoText(title, size: 22, bold: true),
            ),
            ...children,
          ],
        ),
      ),
    );

    return Scaffold(
      body: RepaintBoundary(
        key: screenKey,
        child: ColoredBox(
          color: DemoColors.background,
          child: Row(
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    LiveView(picture: picture, fit: BoxFit.contain),
                    Positioned(
                      left: 16 * u,
                      bottom: 16 * u,
                      right: 16 * u,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 320 * u,
                            height: 130 * u,
                            child: DemoPanel(
                              padding: 8,
                              radius: 14,
                              child: ValueListenableBuilder<FrameStats?>(
                                valueListenable: stats,
                                builder: (context, s, _) => CustomPaint(
                                  size: Size.infinite,
                                  painter: _HistogramPainter(s),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 10 * u),
                          DemoPanel(
                            padding: 10,
                            radius: 14,
                            child: DemoText(
                              message ?? _report,
                              size: 19,
                              maxLines: 2,
                              color: message == null
                                  ? DemoColors.text
                                  : DemoColors.accent2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 560 * u,
                // a column and not a lazy list: everything exists, also
                // what is scrolled out of sight
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(14 * u),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      section('Exposure', [
                        DemoChoice<bool>(
                          keyPrefix: 'exposure',
                          values: const [false, true],
                          selected: manualExposure,
                          label: (m) => m ? 'Manual' : 'Automatic',
                          onSelected: setManualExposure,
                        ),
                        if (manualExposure) ...[
                          _slider(
                            'shutter',
                            'Shutter',
                            // a logarithmic scale: every step doubles the time
                            math.log(shutterMicros / shutterRange.$1) /
                                math.log(shutterRange.$2 / shutterRange.$1),
                            0,
                            1,
                            _shutter(shutterMicros),
                            (t) => _set(() {
                              final shutter =
                                  shutterRange.$1 *
                                  math.pow(
                                    shutterRange.$2 / shutterRange.$1,
                                    t,
                                  );
                              _camera.exposureTime = Duration(
                                microseconds: shutter.round(),
                              );
                              shutterMicros = shutter;
                            }),
                          ),
                          _slider(
                            'gain',
                            'Gain',
                            gain,
                            gainRange.$1,
                            gainRange.$2,
                            gain.toStringAsFixed(1),
                            (v) => _set(() {
                              _camera.analogueGain = v;
                              gain = v;
                            }),
                          ),
                        ] else ...[
                          _slider(
                            'compensation',
                            'Compensation',
                            compensation,
                            -4,
                            4,
                            '${compensation >= 0 ? '+' : ''}'
                                '${compensation.toStringAsFixed(1)} EV',
                            (v) => _set(() {
                              _camera.exposureCompensation = v;
                              compensation = v;
                            }),
                          ),
                          SizedBox(height: 6 * u),
                          DemoChoice<MeteringMode>(
                            keyPrefix: 'metering',
                            values: MeteringMode.values,
                            selected: metering,
                            height: 54,
                            label: (m) => switch (m) {
                              MeteringMode.centreWeighted => 'Centre',
                              MeteringMode.spot => 'Spot',
                              MeteringMode.matrix => 'Matrix',
                            },
                            onSelected: (m) => _set(() {
                              _camera.meteringMode = m;
                              metering = m;
                            }),
                          ),
                        ],
                      ]),
                      section('White balance', [
                        DemoChoice<String>(
                          keyPrefix: 'wb',
                          values: whiteBalanceChoices,
                          selected: whiteBalance,
                          height: 54,
                          label: (c) => c[0].toUpperCase() + c.substring(1),
                          onSelected: setWhiteBalance,
                        ),
                        if (whiteBalance == 'manual') ...[
                          _slider(
                            'red',
                            'Red',
                            redGain,
                            0.5,
                            4,
                            redGain.toStringAsFixed(2),
                            (v) => _set(() {
                              _camera.setColourGains(v, blueGain);
                              redGain = v;
                            }),
                          ),
                          _slider(
                            'blue',
                            'Blue',
                            blueGain,
                            0.5,
                            4,
                            blueGain.toStringAsFixed(2),
                            (v) => _set(() {
                              _camera.setColourGains(redGain, v);
                              blueGain = v;
                            }),
                          ),
                        ],
                      ]),
                      section('Picture', [
                        _slider(
                          'brightness',
                          'Brightness',
                          brightness,
                          -1,
                          1,
                          brightness.toStringAsFixed(2),
                          (v) => _set(() {
                            _camera.brightness = v;
                            brightness = v;
                          }),
                        ),
                        _slider(
                          'contrast',
                          'Contrast',
                          contrast,
                          0,
                          2,
                          contrast.toStringAsFixed(2),
                          (v) => _set(() {
                            _camera.contrast = v;
                            contrast = v;
                          }),
                        ),
                        _slider(
                          'saturation',
                          'Saturation',
                          saturation,
                          0,
                          2,
                          saturation.toStringAsFixed(2),
                          (v) => _set(() {
                            _camera.saturation = v;
                            saturation = v;
                          }),
                        ),
                        _slider(
                          'sharpness',
                          'Sharpness',
                          sharpness,
                          0,
                          4,
                          sharpness.toStringAsFixed(2),
                          (v) => _set(() {
                            _camera.sharpness = v;
                            sharpness = v;
                          }),
                        ),
                        _slider(
                          'zoom',
                          'Zoom',
                          zoom,
                          1,
                          4,
                          '${zoom.toStringAsFixed(1)}x',
                          (v) => _set(() {
                            _camera.zoom = v;
                            zoom = v;
                          }),
                        ),
                      ]),
                      Row(
                        children: [
                          Expanded(
                            child: DemoButton(
                              key: const ValueKey('reset'),
                              label: 'Reset',
                              icon: Icons.restart_alt_rounded,
                              expand: true,
                              onPressed: reset,
                            ),
                          ),
                          SizedBox(width: 14 * u),
                          Expanded(
                            child: DemoButton(
                              key: const ValueKey('photo'),
                              label: 'Photo',
                              icon: Icons.photo_camera_rounded,
                              primary: true,
                              expand: true,
                              onPressed: takePhoto,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A slider with its name and value. The slider has the key
  /// `ValueKey('slider-<id>')`.
  Widget _slider(
    String id,
    String name,
    double value,
    double min,
    double max,
    String text,
    ValueChanged<double> onChanged,
  ) {
    final u = unitOf(context);
    return Row(
      children: [
        SizedBox(
          width: 150 * u,
          child: Padding(
            padding: EdgeInsets.only(left: 6 * u),
            child: DemoText(name, size: 20, color: DemoColors.dim),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderThemeData(
              trackHeight: 8 * u,
              thumbShape: RoundSliderThumbShape(enabledThumbRadius: 16 * u),
              overlayShape: RoundSliderOverlayShape(overlayRadius: 28 * u),
              activeTrackColor: DemoColors.accent,
              inactiveTrackColor: DemoColors.key,
              thumbColor: Colors.white,
            ),
            child: SizedBox(
              height: 62 * u,
              child: Slider(
                key: ValueKey('slider-$id'),
                value: value.clamp(min, max),
                min: min,
                max: max,
                onChanged: onChanged,
              ),
            ),
          ),
        ),
        SizedBox(
          width: 96 * u,
          child: DemoText(text, size: 20, align: TextAlign.right),
        ),
      ],
    );
  }
}

/// The distribution of brightness in the picture: dark on the left.
class _HistogramPainter extends CustomPainter {
  _HistogramPainter(this.stats);

  final FrameStats? stats;

  @override
  void paint(Canvas canvas, Size size) {
    final s = stats;
    if (s == null) {
      return;
    }
    var peak = 1;
    for (final count in s.bins) {
      peak = math.max(peak, count);
    }
    final width = size.width / s.bins.length;
    final paint = Paint()..color = Colors.white70;
    for (var i = 0; i < s.bins.length; i++) {
      // a square root keeps small counts visible beside a large peak
      final height = size.height * math.sqrt(s.bins[i] / peak);
      canvas.drawRect(
        Rect.fromLTWH(i * width, size.height - height, width - 0.5, height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_HistogramPainter old) => old.stats != stats;
}
