// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

// Only the small stable TensorFlow Lite C API needed by these two models.
// Keep this library and all native buffers in a single worker isolate.
typedef _Ptr = Pointer<Void>;
final _lib = _load();

DynamicLibrary _load() {
  final custom = Platform.environment['PICAM_DEMO_TFLITE'];
  if (custom != null) return DynamicLibrary.open(custom);
  for (final path in [
    'libtensorflow-lite.so.2.20.0',
    'libtensorflow-lite.so',
    'libtensorflowlite_c.so',
  ]) {
    try {
      return DynamicLibrary.open(path);
    } on ArgumentError {
      continue;
    }
  }
  throw StateError('Install libtensorflow-lite2.20.0 or set PICAM_DEMO_TFLITE');
}

final _createModel = _lib
    .lookupFunction<_Ptr Function(_Ptr, Size), _Ptr Function(_Ptr, int)>(
      'TfLiteModelCreate',
    );
final _options = _lib.lookupFunction<_Ptr Function(), _Ptr Function()>(
  'TfLiteInterpreterOptionsCreate',
);
final _threads = _lib
    .lookupFunction<Void Function(_Ptr, Int32), void Function(_Ptr, int)>(
      'TfLiteInterpreterOptionsSetNumThreads',
    );
final _create = _lib
    .lookupFunction<_Ptr Function(_Ptr, _Ptr), _Ptr Function(_Ptr, _Ptr)>(
      'TfLiteInterpreterCreate',
    );
final _allocate = _status('TfLiteInterpreterAllocateTensors');
final _invoke = _status('TfLiteInterpreterInvoke');
final _type = _status('TfLiteTensorType');
final _outputs = _status('TfLiteInterpreterGetOutputTensorCount');
final _input = _tensor('TfLiteInterpreterGetInputTensor');
final _output = _tensor('TfLiteInterpreterGetOutputTensor');
final _size = _lib.lookupFunction<Size Function(_Ptr), int Function(_Ptr)>(
  'TfLiteTensorByteSize',
);
final _data = _lib.lookupFunction<_Ptr Function(_Ptr), _Ptr Function(_Ptr)>(
  'TfLiteTensorData',
);

int Function(_Ptr) _status(String name) =>
    _lib.lookupFunction<Int32 Function(_Ptr), int Function(_Ptr)>(name);
_Ptr Function(_Ptr, int) _tensor(String name) => _lib
    .lookupFunction<_Ptr Function(_Ptr, Int32), _Ptr Function(_Ptr, int)>(name);
void _delete(String name, _Ptr p) {
  if (p != nullptr) {
    _lib.lookupFunction<Void Function(_Ptr), void Function(_Ptr)>(name)(p);
  }
}

void _validate(_Ptr tensor, int type, int length) {
  if (tensor == nullptr ||
      _type(tensor) != type ||
      _size(tensor) != length ||
      _data(tensor) == nullptr) {
    throw StateError('Unexpected tensor type or size');
  }
}

Future<void> runModel((SendPort, Uint8List, bool) config) async {
  final (reply, bytes, pose) = config;
  final requests = ReceivePort();
  final memory = malloc<Uint8>(bytes.length);
  _Ptr model = nullptr, options = nullptr, interpreter = nullptr;
  try {
    memory.asTypedList(bytes.length).setAll(0, bytes);
    model = _createModel(memory.cast(), bytes.length);
    if (model == nullptr) throw StateError('Invalid TensorFlow Lite model');
    options = _options();
    if (options == nullptr) {
      throw StateError('Cannot allocate interpreter options');
    }
    _threads(options, 2);
    interpreter = _create(model, options);
    if (interpreter == nullptr || _allocate(interpreter) != 0) {
      throw StateError('Cannot prepare interpreter');
    }
    final lengths = pose ? [51] : [100, 25, 25, 1];
    if (_outputs(interpreter) != lengths.length) {
      throw StateError('Unexpected model outputs');
    }
    reply.send(requests.sendPort);
    await for (final message in requests) {
      if (message == null) break;
      final pixels = message as Uint8List;
      final input = _input(interpreter, 0);
      _validate(input, 3, pixels.length);
      _data(input).cast<Uint8>().asTypedList(pixels.length).setAll(0, pixels);
      if (_invoke(interpreter) != 0) throw StateError('Inference failed');
      final result = <Float32List>[];
      for (var i = 0; i < lengths.length; i++) {
        final tensor = _output(interpreter, i);
        _validate(tensor, 1, lengths[i] * 4);
        result.add(
          Float32List.fromList(
            _data(tensor).cast<Float>().asTypedList(lengths[i]),
          ),
        );
      }
      reply.send(result);
    }
  } catch (e) {
    reply.send('$e');
  } finally {
    requests.close();
    _delete('TfLiteInterpreterDelete', interpreter);
    _delete('TfLiteInterpreterOptionsDelete', options);
    _delete('TfLiteModelDelete', model);
    malloc.free(memory);
  }
}
