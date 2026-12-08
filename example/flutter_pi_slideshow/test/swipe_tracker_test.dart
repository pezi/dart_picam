import 'package:flutter_pi_slideshow/swipe_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

/// Feeds a movement from ([x0], [y0]) to ([x1], [y1]) at 30 frames per
/// second, starting at [start] microseconds, and returns the swipes.
List<Swipe> move(
  SwipeTracker tracker,
  double x0,
  double y0,
  double x1,
  double y1, {
  int start = 0,
  int frames = 10,
  double area = 0.05,
}) {
  final swipes = <Swipe>[];
  for (var i = 0; i <= frames; i++) {
    final t = i / frames;
    final swipe = tracker.add(
      start + i * 33333,
      x0 + (x1 - x0) * t,
      y0 + (y1 - y0) * t,
      area,
    );
    if (swipe != null) {
      swipes.add(swipe);
    }
  }
  return swipes;
}

void main() {
  test('swipes in three directions', () {
    expect(move(SwipeTracker(), 0.8, 0.5, 0.2, 0.5), [Swipe.left]);
    expect(move(SwipeTracker(), 0.2, 0.5, 0.8, 0.5), [Swipe.right]);
    expect(move(SwipeTracker(), 0.5, 0.9, 0.5, 0.2), [Swipe.up]);
  });

  test('a downward or diagonal movement is no swipe', () {
    expect(move(SwipeTracker(), 0.5, 0.2, 0.5, 0.9), isEmpty);
    expect(move(SwipeTracker(), 0.2, 0.2, 0.7, 0.7), isEmpty);
  });

  test('a short movement is no swipe', () {
    expect(move(SwipeTracker(), 0.5, 0.5, 0.3, 0.5), isEmpty);
  });

  test('a slow drift is no swipe', () {
    // 0.6 of the width in 3 seconds
    expect(move(SwipeTracker(), 0.8, 0.5, 0.2, 0.5, frames: 90), isEmpty);
  });

  test('too little or too much movement is ignored', () {
    expect(move(SwipeTracker(), 0.8, 0.5, 0.2, 0.5, area: 0.005), isEmpty);
    expect(move(SwipeTracker(), 0.8, 0.5, 0.2, 0.5, area: 0.9), isEmpty);
  });

  test('the hand going back right after a swipe is ignored', () {
    final tracker = SwipeTracker();
    expect(move(tracker, 0.8, 0.5, 0.2, 0.5), [Swipe.left]);
    expect(move(tracker, 0.2, 0.5, 0.8, 0.5, start: 400000), isEmpty);
    // after the pause it counts again
    expect(move(tracker, 0.2, 0.5, 0.8, 0.5, start: 2000000), [Swipe.right]);
  });

  test('a pause starts a new movement', () {
    final tracker = SwipeTracker();
    // half the way, a pause of half a second, the other half
    expect(move(tracker, 0.8, 0.5, 0.6, 0.5, frames: 5), isEmpty);
    expect(
      move(tracker, 0.6, 0.5, 0.4, 0.5, frames: 5, start: 700000),
      isEmpty,
    );
  });

  test('jumps of the centre in one frame are no swipe', () {
    final tracker = SwipeTracker();
    expect(tracker.add(0, 0.9, 0.5, 0.05), isNull);
    expect(tracker.add(33333, 0.1, 0.5, 0.05), isNull);
  });
}
