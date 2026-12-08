import 'dart:typed_data';

import 'package:flutter_pi_camera_controls/frame_stats.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List fill(int w, int h, int r, int g, int b) {
  final p = Uint8List(w * h * 4);
  for (var i = 0; i < p.length; i += 4) {
    p[i] = r;
    p[i + 1] = g;
    p[i + 2] = b;
    p[i + 3] = 255;
  }
  return p;
}

void main() {
  test('a grey picture', () {
    final s = FrameStats.measure(fill(64, 48, 128, 128, 128), 64, 48);
    expect(s.brightness, closeTo(128, 0.5));
    expect(s.colour, 0);
    expect(s.bins[32], 16 * 12);
    expect(s.bins.reduce((a, b) => a + b), 16 * 12);
  });

  test('a red picture', () {
    final s = FrameStats.measure(fill(64, 48, 255, 0, 0), 64, 48, step: 1);
    expect(s.red, 255);
    expect(s.blue, 0);
    expect(s.colour, 255);
    expect(s.brightness, closeTo(76, 1));
    expect(s.bins[76 >> 2], 64 * 48);
  });

  test('black and white stay inside the bins', () {
    expect(FrameStats.measure(fill(8, 8, 0, 0, 0), 8, 8).bins[0], 4);
    expect(FrameStats.measure(fill(8, 8, 255, 255, 255), 8, 8).bins[63], 4);
  });
}
