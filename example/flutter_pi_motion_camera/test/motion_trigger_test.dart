import 'package:flutter_pi_motion_camera/motion_trigger.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const frame = 33333; // microseconds at 30 fps
  late MotionTrigger trigger;
  late int now;

  /// Feeds [count] frames with [area] and returns the events.
  List<TriggerEvent> feed(int count, double area) {
    final events = <TriggerEvent>[];
    for (var i = 0; i < count; i++) {
      now += frame;
      final event = trigger.add(now, area);
      if (event != null) {
        events.add(event);
      }
    }
    return events;
  }

  setUp(() {
    trigger = MotionTrigger(
      minArea: 0.02,
      startFrames: 3,
      quiet: const Duration(seconds: 2),
      maxLength: const Duration(seconds: 10),
      cooldown: const Duration(seconds: 1),
    );
    now = 0;
  });

  test('nothing moves, nothing happens', () {
    expect(feed(300, 0), isEmpty);
    expect(feed(300, 0.019), isEmpty);
  });

  test('a single frame with motion is not enough', () {
    expect(feed(2, 0.5), isEmpty);
    expect(feed(1, 0), isEmpty);
    expect(feed(2, 0.5), isEmpty);
    expect(trigger.isRecording, isFalse);
  });

  test('motion starts a recording, quiet ends it', () {
    expect(feed(3, 0.1), [TriggerEvent.start]);
    expect(trigger.isRecording, isTrue);
    expect(feed(30, 0.1), isEmpty);
    // 2 s of quiet are 60 frames
    expect(feed(59, 0), isEmpty);
    expect(feed(2, 0), [TriggerEvent.stop]);
    expect(trigger.isRecording, isFalse);
  });

  test('motion during the recording keeps it going', () {
    feed(3, 0.1);
    for (var i = 0; i < 5; i++) {
      expect(feed(50, 0), isEmpty);
      expect(feed(1, 0.1), isEmpty);
    }
    expect(trigger.isRecording, isTrue);
  });

  test('a recording ends after the longest length', () {
    feed(3, 0.1);
    expect(feed(296, 0.1), isEmpty);
    expect(feed(5, 0.1), [TriggerEvent.stop]);
  });

  test('motion right after a recording is ignored', () {
    feed(3, 0.1);
    feed(61, 0);
    expect(trigger.isRecording, isFalse);
    // 1 s of cooldown
    expect(feed(29, 0.1), isEmpty);
    expect(feed(4, 0.1), [TriggerEvent.start]);
  });

  test('cancel ends a recording', () {
    expect(trigger.cancel(now), isNull);
    feed(3, 0.1);
    expect(trigger.cancel(now), TriggerEvent.stop);
    expect(trigger.isRecording, isFalse);
  });

  test('sensitivity can change', () {
    expect(feed(10, 0.01), isEmpty);
    trigger.minArea = 0.005;
    expect(feed(3, 0.01), [TriggerEvent.start]);
  });
}
