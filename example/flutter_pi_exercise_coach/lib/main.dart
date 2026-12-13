// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'Exercise coach', builder: ExerciseCoach.new));
}

class ExerciseCoach extends InspectionPage {
  const ExerciseCoach(super.camera, {super.key});

  @override
  State<ExerciseCoach> createState() => _ExerciseCoachState();
}

class _ExerciseCoachState extends VisionState<ExerciseCoach> {
  @override
  String get title => 'Exercise coach';

  @override
  bool get pose => true;
  List<Joint> joints = [];
  final counter = Reps();
  bool squat = true;
  double? angle;
  int? lockedSide;
  @override
  String get hint =>
      'Stand sideways with the working joints visible. Complete a bend and straighten to count.';
  @override
  void analyse(ModelInput input, List<Float32List> tensors) {
    final raw = tensors.first;
    joints = [
      for (var i = 0; i < 51; i += 3)
        (point: input.point(raw[i + 1], raw[i]), score: raw[i + 2]),
    ];
    final first = squat ? 11 : 5;
    double score(int i) => math.min(
      joints[i].score,
      math.min(joints[i + 2].score, joints[i + 4].score),
    );
    // Do not complete a partially tracked repetition with the other limb.
    final i =
        lockedSide ?? (score(first) >= score(first + 1) ? first : first + 1);
    angle = null;
    if (score(i) >= .28) {
      Offset at(int j) => joints[j].point.scale(
        input.width.toDouble(),
        input.height.toDouble(),
      );
      final a = at(i) - at(i + 2), b = at(i + 4) - at(i + 2);
      if (a.distance > 5 && b.distance > 5) {
        angle =
            math.acos(
              ((a.dx * b.dx + a.dy * b.dy) / (a.distance * b.distance)).clamp(
                -1,
                1,
              ),
            ) *
            180 /
            math.pi;
      }
    }
    counter.observe(angle);
    lockedSide = counter.ready ? i : null;
  }

  @override
  CustomPainter get markings => Skeleton(joints);
  @override
  List<Widget> controls() => [
    speed,
    DemoChoice<bool>(
      keyPrefix: 'move',
      values: const [true, false],
      selected: squat,
      label: (v) => v ? 'Squat' : 'Curl',
      onSelected: (v) => setState(() {
        squat = v;
        counter.reset();
        lockedSide = null;
        angle = null;
      }),
    ),
    const DemoText('Repetitions', bold: true),
    DemoText('${counter.count}', bold: true, size: 92, color: DemoColors.good),
    DemoText(
      angle == null
          ? 'Waiting for joints'
          : '${squat ? "Knee" : "Elbow"}   ${angle!.round()}°',
    ),
    DemoText(
      counter.bent
          ? 'Bent'
          : counter.ready
          ? 'Extended'
          : 'Start extended',
      color: DemoColors.dim,
    ),
    DemoButton(
      key: const ValueKey('reset'),
      label: 'Reset',
      onPressed: () => setState(() {
        counter.reset();
        lockedSide = null;
      }),
    ),
  ];

  @override
  Future<void> selfTest(SelfTest t) async {
    await t.tap('move-false');
    await checkInference(t);
    final visible = joints.where((j) => j.score >= .28).length;
    t.check(
      !squat && joints.length == 17 && (!testing || visible >= 8),
      'MoveNet • $visible visible joints',
    );
    counter.reset();
    for (final angle in [165, 140, 75, 90, 120, 165, 170]) {
      counter.observe(angle.toDouble());
    }
    t.check(counter.count == 1, 'one complete repetition');
    await t.tap('reset');
    t.check(counter.count == 0, 'reset counter');
  }
}

class Reps {
  int count = 0, misses = 0;
  bool ready = false, bent = false;
  void reset() {
    count = 0;
    misses = 0;
    ready = false;
    bent = false;
  }

  void observe(double? angle) {
    if (angle == null) {
      if (++misses >= 3) {
        ready = false;
        bent = false;
      }
      return;
    }
    misses = 0;
    if (angle >= 150) {
      if (bent) count++;
      ready = true;
      bent = false;
    } else if (ready && angle <= 100) {
      bent = true;
    }
  }
}

typedef Joint = ({Offset point, double score});

class Skeleton extends CustomPainter {
  Skeleton(this.joints);
  final List<Joint> joints;
  static const edges = [
    (0, 1),
    (0, 2),
    (1, 3),
    (2, 4),
    (5, 6),
    (5, 7),
    (7, 9),
    (6, 8),
    (8, 10),
    (5, 11),
    (6, 12),
    (11, 12),
    (11, 13),
    (13, 15),
    (12, 14),
    (14, 16),
  ];
  @override
  void paint(Canvas canvas, Size size) {
    if (joints.isEmpty) return;
    canvas.clipRect(Offset.zero & size);
    Offset at(int i) => joints[i].point.scale(size.width, size.height);
    final pen = Paint()
      ..color = DemoColors.good
      ..strokeWidth = 4;
    for (final (a, b) in edges) {
      if (joints[a].score >= .28 && joints[b].score >= .28) {
        canvas.drawLine(at(a), at(b), pen);
      }
    }
    for (var i = 0; i < joints.length; i++) {
      if (joints[i].score >= .28) {
        canvas.drawCircle(at(i), 5, pen..color = Colors.yellowAccent);
      }
    }
  }

  @override
  bool shouldRepaint(Skeleton old) => joints != old.joints;
}
