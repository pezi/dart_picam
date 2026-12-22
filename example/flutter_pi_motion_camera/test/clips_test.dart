import 'dart:io';

import 'package:flutter_pi_motion_camera/clips.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;

  setUp(() => directory = Directory.systemTemp.createTempSync('clips_test'));
  tearDown(() => directory.deleteSync(recursive: true));

  void write(String name) =>
      File('${directory.path}/$name').writeAsStringSync('x');

  test('only videos with the names of the app are clips', () {
    for (final name in [
      'clip_20261208_142752.mp4',
      'clip_20261208_142752.jpg',
      'clip_20261209_080000.mp4',
      'holiday.mp4',
      'holiday.jpg',
      'clip_holiday.mp4',
      'my_clip_20261208_142752.mp4',
      'clip_20261208_142752.mp4.bak',
    ]) {
      write(name);
    }
    final clips = Clip.load(directory.path);
    expect(clips.map((c) => c.video.split('/').last).toSet(), {
      'clip_20261208_142752.mp4',
      'clip_20261209_080000.mp4',
    });
  });

  test('deleting every clip leaves the other files alone', () {
    for (final name in [
      'clip_20261208_142752.mp4',
      'clip_20261208_142752.jpg',
      'clip_20261208_142752.json',
      'holiday.mp4',
      'holiday.jpg',
      'holiday.json',
    ]) {
      write(name);
    }
    for (final clip in Clip.load(directory.path)) {
      clip.delete();
    }
    final left = directory
        .listSync()
        .map((f) => f.path.split('/').last)
        .toSet();
    expect(left, {'holiday.mp4', 'holiday.jpg', 'holiday.json'});
  });

  group('pruneClips', () {
    late List<Clip> clips;
    setUp(() {
      clips = [
        for (var i = 5; i > 0; i--)
          Clip('${directory.path}/clip_20261208_14000$i', DateTime(2026)),
      ];
      for (final clip in clips) {
        File(clip.video).writeAsBytesSync(List.filled(100, 0));
      }
    });
    List<Clip> prune({int maxClips = 200, int minFree = 0, int? free = 1000}) =>
        pruneClips(
          clips,
          maxClips: maxClips,
          minFree: minFree,
          freeBytes: () => free,
        );
    int files() => directory.listSync().length;

    test('keeps the newest up to the limit', () {
      expect(prune(maxClips: 2), clips.sublist(0, 2));
      expect(files(), 2);
    });

    test('deletes as many as it takes to have room', () {
      expect(prune(minFree: 1150), clips.sublist(0, 3));
      expect(files(), 3);
    });

    test('deletes nothing when that would not help, or is not known', () {
      expect(prune(minFree: 5000), clips);
      expect(prune(minFree: 5000, free: null), clips);
      expect(files(), 5);
    });

    test('reads the free space of the disk', () {
      expect(freeBytes(directory.path), greaterThan(0));
      expect(freeBytes('${directory.path}/missing'), isNull);
    });
  });
}
