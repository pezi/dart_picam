// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';
import 'dart:typed_data';

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Part inspection', builder: QualityInspection.new));
}

class QualityInspection extends InspectionPage {
  const QualityInspection(super.camera, {super.key});

  @override
  State<QualityInspection> createState() => _QualityInspectionState();
}

class _QualityInspectionState extends StudioState<QualityInspection> {
  @override
  String get title => 'Part inspection';

  Uint8List? reference;
  final buffer = PixelBuffer();
  int sensitivity = 35;
  int changed = 0;
  int cells = 0;
  bool compare = true;
  late final File file;
  @override
  String get hint => reference == null
      ? 'Fix the camera above a good part, align it and set the reference.'
      : 'Align each part in the same jig. Red tiles indicate visible changes.';
  @override
  void initState() {
    super.initState();
    final test = demoEnv('SELFTEST') != null;
    file = File(
      '${demoDirectory('part_inspection')}/${test ? 'test_' : ''}reference.rgba',
    );
    try {
      if (!test && file.existsSync()) {
        if (file.lengthSync() != previewSize.width * previewSize.height * 4) {
          throw const FormatException(
            'Reference size changed. Set a new reference.',
          );
        }
        reference = file.readAsBytesSync();
      }
    } catch (e) {
      message = '$e';
    }
  }

  bool learning = false;
  Future<void> learn() => perform(() async {
    final raw = last;
    if (raw == null) throw StateError('Wait for a camera frame');
    final data = Uint8List.fromList(raw);
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(data, flush: true);
    await tmp.rename(file.path);
    reference = data;
    compare = true;
    learning = false;
  });
  Uint8List? last;
  int tick = 0;
  bool showReference = false;
  @override
  Uint8List render(CameraFrame f) {
    final src = f.pixels;
    if (last?.length != src.length) last = Uint8List(src.length);
    last!.setAll(0, src);
    final expected = reference;
    if (expected == null || !compare) return src;
    if (expected.length != src.length) {
      throw StateError('Set a new reference for this camera');
    }
    if (showReference) return expected;
    final output = buffer.forFrame(f);
    final n = highlight(src, expected, output, f.width, f.height, sensitivity);
    if (++tick % 3 == 0) {
      setState(() {
        changed = n;
        cells = ((f.width + 7) ~/ 8) * ((f.height + 7) ~/ 8);
      });
    }
    return output;
  }

  @override
  List<Widget> controls() => [
    if (reference != null) ...[
      DemoText(
        showReference
            ? 'Reference'
            : !compare
            ? 'Live view'
            : cells == 0
            ? 'Comparing…'
            : '${(100 * changed / cells).toStringAsFixed(2)}% changed',
        size: 30,
        bold: true,
        color: changed > 0 ? DemoColors.accent2 : DemoColors.good,
      ),
      DemoChoice<int>(
        keyPrefix: 'viewMode',
        values: const [0, 1, 2],
        selected: showReference
            ? 2
            : compare
            ? 1
            : 0,
        label: (v) => ['Live', 'Compare', 'Reference'][v],
        onSelected: (v) => setState(() {
          compare = v != 0;
          showReference = v == 2;
          message = null;
        }),
      ),
      const DemoText('Tolerance', bold: true),
      DemoChoice<int>(
        keyPrefix: 'diff',
        values: const [18, 35, 60],
        selected: sensitivity,
        label: (v) => v == 18
            ? 'Low'
            : v == 35
            ? 'Mid'
            : 'High',
        onSelected: (v) => setState(() => sensitivity = v),
      ),
      saveButton(enabled: compare && !showReference),
    ],
    if (reference == null || learning)
      DemoButton(
        key: const ValueKey('learn'),
        label: learning ? 'Confirm replacement' : 'Set reference',
        primary: true,
        onPressed: learn,
      ),
    if (reference != null)
      DemoButton(
        key: const ValueKey('replace'),
        label: learning ? 'Cancel' : 'Replace reference',
        height: 65,
        onPressed: () => setState(() {
          learning = !learning;
          showReference = false;
          if (learning) compare = false;
        }),
      ),
  ];
  @override
  Future<void> selfTest(SelfTest t) async {
    final original = Uint8List(32 * 16 * 4);
    final copy = Uint8List.fromList(original);
    final out = Uint8List(copy.length);
    t.check(
      highlight(copy, original, out, 32, 16, 30) == 0,
      'identical parts match',
    );
    for (int y = 0; y < 8; y++) {
      copy.fillRange(y * 128, y * 128 + 32, 255);
    }
    t.check(
      highlight(copy, original, out, 32, 16, 30) == 1 && out[0] > out[1],
      'one missing block highlighted',
    );
    await t.tap('learn');
    await t.until(() => reference != null && !busy, 'reference');
    await t.tap('diff-18');
    await t.tap('viewMode-2');
    t.check(
      file.lengthSync() == reference!.length &&
          showReference &&
          sensitivity == 18,
      'reference on disk and review',
    );
    await t.tap('viewMode-1');
    await t.screenshot('comparison');
    await t.tap('save');
    await t.until(() => !busy, 'evidence');
    t.check(saved?.existsSync() ?? false, 'saved inspection');
  }
}

/// Mean of the largest channel difference per sampled pixel in each 8×8 tile.
/// Small isolated variations matter less than a missing component.
int highlight(
  Uint8List src,
  Uint8List ref,
  Uint8List output,
  int w,
  int h,
  int tolerance,
) {
  output.setAll(0, src);
  var changed = 0;
  for (var y = 0; y < h; y += 8) {
    for (var x = 0; x < w; x += 8) {
      var error = 0, n = 0;
      for (var j = y; j < y + 8 && j < h; j += 2) {
        for (var k = x; k < x + 8 && k < w; k += 2) {
          final i = (j * w + k) * 4;
          var max = 0;
          for (var c = i; c < i + 3; c++) {
            final d = (src[c] - ref[c]).abs();
            if (d > max) max = d;
          }
          error += max;
          n++;
        }
      }
      if (error <= tolerance * n) continue;
      changed++;
      for (var j = y; j < y + 8 && j < h; j++) {
        for (var k = x; k < x + 8 && k < w; k++) {
          final i = (j * w + k) * 4;
          output[i] = 165 + src[i] ~/ 3;
          output[i + 1] = src[i + 1] ~/ 3;
          output[i + 2] = src[i + 2] ~/ 3;
        }
      }
    }
  }
  return changed;
}
