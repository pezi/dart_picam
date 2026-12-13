// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// Helpers for the hardware tests: minimal JPEG, H.264 and MP4 parsers.

import 'dart:io';
import 'dart:typed_data';

import 'package:dart_picam/dart_picam.dart';

/// Directory for files written by the tests.
Directory testOutputDirectory() {
  final dir = Directory('${Directory.systemTemp.path}/dart_picam_test');
  dir.createSync(recursive: true);
  return dir;
}

/// Width and height from the SOF marker of a JPEG, after checking that the
/// data starts with SOI and ends with EOI.
Resolution jpegSize(Uint8List data) {
  if (data.length < 4 || data[0] != 0xFF || data[1] != 0xD8) {
    throw const FormatException('no JPEG start marker');
  }
  if (data[data.length - 2] != 0xFF || data[data.length - 1] != 0xD9) {
    throw const FormatException('no JPEG end marker');
  }
  var i = 2;
  while (i + 9 < data.length) {
    if (data[i] != 0xFF) {
      throw FormatException('invalid JPEG marker at offset $i');
    }
    final marker = data[i + 1];
    final length = (data[i + 2] << 8) | data[i + 3];
    // SOF0 .. SOF15 except DHT (C4), JPG (C8) and DAC (CC)
    if (marker >= 0xC0 &&
        marker <= 0xCF &&
        marker != 0xC4 &&
        marker != 0xC8 &&
        marker != 0xCC) {
      final height = (data[i + 5] << 8) | data[i + 6];
      final width = (data[i + 7] << 8) | data[i + 8];
      return Resolution(width, height);
    }
    i += 2 + length;
  }
  throw const FormatException('no JPEG frame header');
}

/// NAL unit types of an H.264 Annex-B stream, in order.
List<int> nalTypes(Uint8List data) {
  final types = <int>[];
  for (var i = 0; i + 3 < data.length; i++) {
    if (data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 1) {
      types.add(data[i + 3] & 0x1F);
      i += 2;
    }
  }
  return types;
}

/// Number of pictures in an H.264 Annex-B stream.
///
/// An encoder may write one picture as several slices, each a NAL unit of
/// type 1 or 5. Only the first slice of a picture is counted: the one that
/// begins with macroblock 0, which is written as a single 1 bit.
/// With [idrOnly], count only IDR pictures (type 5).
int h264FrameCount(Uint8List data, {bool idrOnly = false}) {
  var count = 0;
  for (var i = 0; i + 4 < data.length; i++) {
    if (data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 1) {
      final type = data[i + 3] & 0x1F;
      if ((type == 5 || (!idrOnly && type == 1)) && (data[i + 4] & 0x80) != 0) {
        count++;
      }
      i += 2;
    }
  }
  return count;
}

/// A box of an MP4 file.
class Mp4Box {
  Mp4Box(this.type, this.offset, this.size, this.headerSize);

  final String type;
  final int offset;
  final int size;
  final int headerSize;
  final List<Mp4Box> children = [];

  /// First box with this type among the descendants.
  Mp4Box? find(String type) {
    for (final child in children) {
      if (child.type == type) {
        return child;
      }
      final found = child.find(type);
      if (found != null) {
        return found;
      }
    }
    return null;
  }
}

// Boxes with child boxes, and the number of bytes before the first child.
const _containers = {
  'moov': 0,
  'trak': 0,
  'mdia': 0,
  'minf': 0,
  'stbl': 0,
  'dinf': 0,
  'stsd': 8, // version/flags, entry count
  'avc1': 78, // visual sample entry
  'Opus': 28, // audio sample entry
};

/// Parses the box structure of an MP4 file; the result is a synthetic root.
Mp4Box parseMp4(Uint8List data) {
  final view = ByteData.sublistView(data);
  final root = Mp4Box('root', 0, data.length, 0);
  void parse(Mp4Box parent, int start, int end) {
    var offset = start;
    while (offset + 8 <= end) {
      var size = view.getUint32(offset);
      var header = 8;
      final type = String.fromCharCodes(data.sublist(offset + 4, offset + 8));
      if (size == 1) {
        size = view.getUint64(offset + 8);
        header = 16;
      }
      if (size < header || offset + size > end) {
        throw FormatException('box $type at $offset has invalid size $size');
      }
      final box = Mp4Box(type, offset, size, header);
      parent.children.add(box);
      final skip = _containers[type];
      if (skip != null) {
        parse(box, offset + header + skip, offset + size);
      }
      offset += size;
    }
    if (offset != end) {
      throw FormatException('trailing bytes after the last box at $offset');
    }
  }

  parse(root, 0, data.length);
  return root;
}

/// Number of samples in the `stsz` box of an MP4 file.
int mp4SampleCount(Uint8List data) {
  final stsz = parseMp4(data).find('stsz');
  if (stsz == null) {
    throw const FormatException('no stsz box');
  }
  // header, version/flags, sample_size, sample_count
  return ByteData.sublistView(data)
      .getUint32(stsz.offset + stsz.headerSize + 8);
}
