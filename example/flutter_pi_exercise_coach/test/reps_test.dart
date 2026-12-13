// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'package:flutter_pi_exercise_coach/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'partial repetitions and tracking loss do not increment the counter',
    () {
      final reps = Reps();
      for (final angle in <double?>[
        85,
        155,
        135,
        125,
        155,
        99,
        null,
        null,
        null,
        160,
      ]) {
        reps.observe(angle);
      }
      expect(reps.count, 0);
      for (final angle in <double>[90, 98, 142, 150, 151, 145, 86, 170]) {
        reps.observe(angle);
      }
      expect(reps.count, 2);
      reps.reset();
      expect(reps.count, 0);
      expect(reps.ready, isFalse);
    },
  );
}
