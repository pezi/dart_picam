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
}
