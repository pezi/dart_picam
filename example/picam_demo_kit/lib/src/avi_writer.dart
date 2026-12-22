// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:io';
import 'dart:typed_data';

/// Width and height of a JPEG image, read from its header.
({int width, int height}) jpegSize(Uint8List jpeg) {
  var i = 2;
  if (jpeg.length < 4 || jpeg[0] != 0xff || jpeg[1] != 0xd8) {
    throw const FormatException('not a JPEG image');
  }
  while (i + 9 < jpeg.length) {
    if (jpeg[i] != 0xff) {
      throw const FormatException('damaged JPEG image');
    }
    final marker = jpeg[i + 1];
    // start of frame: baseline, extended or progressive
    if (marker >= 0xc0 &&
        marker <= 0xcf &&
        marker != 0xc4 &&
        marker != 0xc8 &&
        marker != 0xcc) {
      return (
        width: jpeg[i + 7] << 8 | jpeg[i + 8],
        height: jpeg[i + 5] << 8 | jpeg[i + 6],
      );
    }
    i += 2 + (jpeg[i + 2] << 8 | jpeg[i + 3]);
  }
  throw const FormatException('JPEG image without a size');
}

/// Writes JPEG images as a video: an AVI file with Motion JPEG.
///
/// The images are stored as they are, nothing is encoded again, so this is
/// fast and needs no encoder. Players such as VLC, mpv and ffmpeg read the
/// result. All images must have the size of the first one. The file can
/// grow to 2 GB.
class MjpegAviWriter {
  /// [maxBytes] is for tests; the format allows no more than the default.
  MjpegAviWriter(this.path, {required this.fps, this.maxBytes = _limit})
    : _file = File(path).openSync(mode: FileMode.write);

  final String path;

  /// Frames per second of the video.
  final double fps;

  final RandomAccessFile _file;
  final List<int> _offsets = [];
  final List<int> _sizes = [];
  int _width = 0;
  int _height = 0;
  int _largest = 0;
  bool _closed = false;

  static const int _moviStart = 220; // position of the fourcc 'movi'
  static const int _limit = 0x7ff00000;

  /// The largest size of the file.
  final int maxBytes;

  /// Number of images written.
  int get frames => _sizes.length;

  /// Whether [jpeg] still fits into the file.
  bool hasRoomFor(Uint8List jpeg) =>
      _sizes.isEmpty ||
      _file.positionSync() + jpeg.length + 16 * (frames + 2) <= maxBytes;

  /// Adds an image. Throws a [StateError] when it does not fit any more, see
  /// [hasRoomFor].
  void add(Uint8List jpeg) {
    if (_closed) {
      throw StateError('the video is finished');
    }
    final size = jpegSize(jpeg);
    if (_sizes.isEmpty) {
      _width = size.width;
      _height = size.height;
      _file.writeFromSync(Uint8List(_moviStart + 4)); // header, filled later
    } else if (size.width != _width || size.height != _height) {
      throw ArgumentError(
        'image of ${size.width}x${size.height} in a video of '
        '${_width}x$_height',
      );
    }
    if (!hasRoomFor(jpeg)) {
      throw StateError('the video would be larger than 2 GB');
    }
    final position = _file.positionSync();
    final head = ByteData(8)
      ..setUint32(0, 0x63643030, Endian.little) // '00dc'
      ..setUint32(4, jpeg.length, Endian.little);
    _file.writeFromSync(head.buffer.asUint8List());
    _file.writeFromSync(jpeg);
    if (jpeg.length.isOdd) {
      _file.writeByteSync(0);
    }
    _offsets.add(position - _moviStart);
    _sizes.add(jpeg.length);
    if (jpeg.length > _largest) {
      _largest = jpeg.length;
    }
  }

  /// Finishes the file. Without images it is deleted.
  void close() {
    if (_closed) {
      return;
    }
    _closed = true;
    if (_sizes.isEmpty) {
      _file.closeSync();
      File(path).deleteSync();
      return;
    }
    try {
      _finish();
    } finally {
      // also when the disk is full
      _file.closeSync();
    }
  }

  void _finish() {
    final moviEnd = _file.positionSync();
    final index = ByteData(8 + 16 * frames)
      ..setUint32(0, 0x31786469, Endian.little) // 'idx1'
      ..setUint32(4, 16 * frames, Endian.little);
    for (var i = 0; i < frames; i++) {
      index
        ..setUint32(8 + 16 * i, 0x63643030, Endian.little)
        ..setUint32(12 + 16 * i, 0x10, Endian.little) // key frame
        ..setUint32(16 + 16 * i, _offsets[i], Endian.little)
        ..setUint32(20 + 16 * i, _sizes[i], Endian.little);
    }
    _file.writeFromSync(index.buffer.asUint8List());
    final end = _file.positionSync();

    final h = ByteData(_moviStart + 4);
    var p = 0;
    void tag(String s) {
      for (final c in s.codeUnits) {
        h.setUint8(p++, c);
      }
    }

    void u32(int v) {
      h.setUint32(p, v, Endian.little);
      p += 4;
    }

    final rate = (fps * 1000).round();
    tag('RIFF');
    u32(end - 8);
    tag('AVI ');
    tag('LIST');
    u32(192);
    tag('hdrl');
    tag('avih');
    u32(56);
    u32((1000000 / fps).round()); // microseconds per frame
    u32((_largest * fps).round()); // bytes per second at most
    u32(0);
    u32(0x10); // has an index
    u32(frames);
    u32(0);
    u32(1); // streams
    u32(_largest);
    u32(_width);
    u32(_height);
    p += 16;
    tag('LIST');
    u32(116);
    tag('strl');
    tag('strh');
    u32(56);
    tag('vids');
    tag('MJPG');
    u32(0);
    u32(0);
    u32(0);
    u32(1000); // scale
    u32(rate); // rate / scale = frames per second
    u32(0);
    u32(frames);
    u32(_largest);
    u32(0xffffffff);
    u32(0);
    h.setUint16(p + 4, _width, Endian.little);
    h.setUint16(p + 6, _height, Endian.little);
    p += 8;
    tag('strf');
    u32(40);
    u32(40);
    u32(_width);
    u32(_height);
    h.setUint16(p, 1, Endian.little);
    h.setUint16(p + 2, 24, Endian.little);
    p += 4;
    tag('MJPG');
    u32(_width * _height * 3);
    p += 16;
    tag('LIST');
    u32(moviEnd - _moviStart);
    tag('movi');
    assert(p == _moviStart + 4);
    _file
      ..setPositionSync(0)
      ..writeFromSync(h.buffer.asUint8List());
  }
}

/// What the header of an AVI file written by [MjpegAviWriter] says.
({int frames, double fps, int width, int height}) readAviHeader(String path) {
  final file = File(path).openSync();
  try {
    final bytes = file.readSync(224);
    final h = ByteData.sublistView(bytes);
    if (bytes.length < 224 ||
        String.fromCharCodes(bytes, 0, 4) != 'RIFF' ||
        String.fromCharCodes(bytes, 8, 12) != 'AVI ') {
      throw FormatException('$path is not an AVI file');
    }
    return (
      frames: h.getUint32(48, Endian.little),
      fps: h.getUint32(132, Endian.little) / h.getUint32(128, Endian.little),
      width: h.getUint32(64, Endian.little),
      height: h.getUint32(68, Endian.little),
    );
  } finally {
    file.closeSync();
  }
}

/// Writes the JPEG files [frames] as the video [path], in the background.
/// Returns the number of images in it: fewer than [frames] when the video
/// reached 2 GB, the most an AVI file can hold, and ends there.
///
/// After a failure no unfinished file is left behind.
Future<int> exportAvi(
  List<String> frames,
  String path,
  double fps, {
  int maxBytes = MjpegAviWriter._limit,
}) async {
  final writer = MjpegAviWriter(path, fps: fps, maxBytes: maxBytes);
  try {
    for (final frame in frames) {
      final jpeg = await File(frame).readAsBytes();
      if (!writer.hasRoomFor(jpeg)) {
        break;
      }
      writer.add(jpeg);
    }
    writer.close();
  } catch (_) {
    try {
      writer.close();
    } catch (_) {
      // the first error is the one to report
    }
    final file = File(path);
    if (file.existsSync()) {
      file.deleteSync();
    }
    rethrow;
  }
  return writer.frames;
}
