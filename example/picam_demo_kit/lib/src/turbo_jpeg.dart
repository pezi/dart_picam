// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

typedef _Init = Pointer<Void> Function();
typedef _Destroy = Int32 Function(Pointer<Void>);
typedef _Free = Void Function(Pointer<Uint8>);
typedef _Compress = Int32 Function(
  Pointer<Void>,
  Pointer<Uint8>,
  Int32,
  Int32,
  Int32,
  Int32,
  Pointer<Pointer<Uint8>>,
  Pointer<UnsignedLong>,
  Int32,
  Int32,
  Int32,
);

/// Optional libjpeg-turbo 2.x API, used only inside the JPEG worker.
class TurboJpeg {
  final DynamicLibrary _library;
  TurboJpeg._(this._library);

  static TurboJpeg? load() {
    try {
      return TurboJpeg._(DynamicLibrary.open('libturbojpeg.so.0'));
    } on ArgumentError {
      return null;
    }
  }

  late final _init = _library.lookupFunction<_Init, Pointer<Void> Function()>(
    'tjInitCompress',
  );
  late final _destroy = _library
      .lookupFunction<_Destroy, int Function(Pointer<Void>)>('tjDestroy');
  late final _free = _library
      .lookupFunction<_Free, void Function(Pointer<Uint8>)>('tjFree');
  late final _compress = _library
      .lookupFunction<
        _Compress,
        int Function(
          Pointer<Void>,
          Pointer<Uint8>,
          int,
          int,
          int,
          int,
          Pointer<Pointer<Uint8>>,
          Pointer<UnsignedLong>,
          int,
          int,
          int,
        )
      >('tjCompress2');

  Uint8List? encode(Uint8List rgba, int width, int height, int quality) {
    if (width <= 0 || height <= 0 || rgba.length != width * height * 4) {
      return null;
    }
    return using((arena) {
      final src = arena<Uint8>(rgba.length);
      src.asTypedList(rgba.length).setAll(0, rgba);
      final output = arena<Pointer<Uint8>>()..value = nullptr;
      final size = arena<UnsignedLong>()..value = 0;
      final handle = _init();
      if (handle == nullptr) return null;
      try {
        const tjpfRgba = 7, tjsamp420 = 2;
        final code = _compress(
          handle,
          src,
          width,
          width * 4,
          height,
          tjpfRgba,
          output,
          size,
          tjsamp420,
          quality,
          0,
        );
        if (code != 0 || output.value == nullptr) return null;
        return Uint8List.fromList(output.value.asTypedList(size.value));
      } finally {
        if (output.value != nullptr) _free(output.value);
        _destroy(handle);
      }
    });
  }
}
