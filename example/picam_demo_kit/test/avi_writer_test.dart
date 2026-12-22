import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

/// The smallest thing with the header of a JPEG image of the given size.
Uint8List fakeJpeg(int width, int height, {int extra = 0}) =>
    Uint8List.fromList([
      0xff, 0xd8, // start of image
      0xff, 0xe0, 0x00, 0x04, 0x00, 0x00, // an application segment
      0xff, 0xc0, 0x00, 0x0b, 0x08, height >> 8, height & 0xff, width >> 8,
      width & 0xff, 0x01, 0x01, 0x11, 0x00,
      for (var i = 0; i < extra; i++) i & 0x7f,
      0xff, 0xd9,
    ]);

void main() {
  late Directory directory;
  setUp(() => directory = Directory.systemTemp.createTempSync('avi_test'));
  tearDown(() => directory.deleteSync(recursive: true));

  test('size of a JPEG image', () {
    expect(jpegSize(fakeJpeg(1920, 1080)), (width: 1920, height: 1080));
    expect(() => jpegSize(Uint8List(20)), throwsFormatException);
  });

  test('header, frames and index of the video', () {
    final path = '${directory.path}/film.avi';
    final writer = MjpegAviWriter(path, fps: 12.5);
    final images = [for (var i = 0; i < 5; i++) fakeJpeg(640, 360, extra: i)];
    images.forEach(writer.add);
    expect(() => writer.add(fakeJpeg(320, 240)), throwsArgumentError);
    writer.close();

    expect(readAviHeader(path), (
      frames: 5,
      fps: 12.5,
      width: 640,
      height: 360,
    ));
    final bytes = File(path).readAsBytesSync();
    final data = ByteData.sublistView(bytes);
    expect(data.getUint32(4, Endian.little), bytes.length - 8);
    expect(String.fromCharCodes(bytes, 220, 224), 'movi');
    // every index entry points at its frame
    final index = bytes.length - 16 * 5;
    expect(String.fromCharCodes(bytes, index - 8, index - 4), 'idx1');
    for (var i = 0; i < 5; i++) {
      final offset = 220 + data.getUint32(index + 16 * i + 8, Endian.little);
      final size = data.getUint32(index + 16 * i + 12, Endian.little);
      expect(String.fromCharCodes(bytes, offset, offset + 4), '00dc');
      expect(data.getUint32(offset + 4, Endian.little), size);
      expect(bytes.sublist(offset + 8, offset + 8 + size), images[i]);
    }
  });

  test('no frames, no file', () {
    final path = '${directory.path}/empty.avi';
    MjpegAviWriter(path, fps: 24).close();
    expect(File(path).existsSync(), isFalse);
  });

  test('an export ends at the size limit with a complete film', () async {
    final frames = [
      for (var i = 0; i < 6; i++)
        (File(
          '${directory.path}/$i.jpg',
        )..writeAsBytesSync(fakeJpeg(640, 360, extra: 1000))).path,
    ];
    final path = '${directory.path}/film.avi';
    const limit = 224 + 3 * (8 + 1022) + 200;
    expect(await exportAvi(frames, path, 10, maxBytes: limit), 3);
    expect(readAviHeader(path).frames, 3);
    expect(File(path).lengthSync(), lessThanOrEqualTo(limit));
  });

  test('a failed export leaves no file behind', () async {
    final good = File('${directory.path}/good.jpg')
      ..writeAsBytesSync(fakeJpeg(640, 360));
    final path = '${directory.path}/film.avi';
    await expectLater(
      exportAvi([good.path, '${directory.path}/missing.jpg'], path, 10),
      throwsA(isA<FileSystemException>()),
    );
    expect(File(path).existsSync(), isFalse);
  });
}
