// Copyright (c) 2026, the dart_picam authors. BSD-style license, see LICENSE.
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dart_picam/dart_picam.dart';

// Reuse the standalone FFI encoder without bringing Flutter into this CLI.
// ignore: avoid_relative_lib_imports
import '../picam_demo_kit/lib/src/turbo_jpeg.dart';

typedef Json = Map<String, Object?>;

const sizes = {'640x480': Resolution.vga, '1280x720': Resolution.hd};

// The simple pipeline on the NanoPi exposes no libcamera image controls.
// An operator can explicitly identify the OV5640 subdevice for v4l2-ctl.
const _sensorKeys = {
  'Contrast': 'contrast',
  'Saturation': 'saturation',
  'Hue': 'hue',
  'Mirror': 'horizontal_flip',
  'Invert': 'vertical_flip',
};

class Studio {
  Studio._(this.directory, this.jpeg, this.sensor);
  static Studio? open(Directory directory, String? sensor) {
    final jpeg = TurboJpeg.load();
    return jpeg == null ? null : Studio._(directory, jpeg, sensor);
  }

  final Directory directory;
  final TurboJpeg jpeg;
  final String? sensor;
  List<CameraInfo> cameras = [];
  PiCamera? _camera;
  StreamSubscription<CameraFrame>? _frames;
  StreamSubscription<PicamException>? _errors;
  final controls = <String, Json>{};
  String size = sizes.keys.first;
  String? warning;
  int generation = 0;
  bool busy = false;
  File? _video;
  Timer? _limit;
  final _elapsed = Stopwatch();
  Completer<Uint8List?>? _pending;

  bool get recording => _video != null;
  bool get _useSensor =>
      sensor != null &&
      _camera?.info.pipelineHandler == 'simple' &&
      _camera?.info.model?.toLowerCase() == 'ov5640';

  Json get state => {
        'cameras': [
          for (final c in cameras)
            {
              'index': c.index,
              'model': c.model ?? 'Camera ${c.index + 1}',
              'pipeline': c.pipelineHandler,
              'video': c.hasH264Encoder,
            }
        ],
        'active': _camera?.info.index,
        'generation': generation,
        'size': size,
        'controls': controls,
        'recording': recording,
        'paused': recording && !_elapsed.isRunning,
        'elapsed': _elapsed.elapsed.inSeconds,
        'warning': warning,
      };

  Future<void> refresh() async {
    await close();
    cameras = [];
    warning = null;
    Picam.reset();
    cameras = await Picam.listCameras();
    if (cameras.isNotEmpty) await _open(cameras.first.index, sizes.keys.first);
  }

  Future<void> _open(int index, String resolution) async {
    if (!cameras.any((c) => c.index == index) ||
        !sizes.containsKey(resolution)) {
      throw const FormatException('Unknown camera or resolution');
    }
    await close();
    warning = null;
    final camera = await PiCamera.openAsync(index);
    if (camera.info.id != cameras.firstWhere((c) => c.index == index).id) {
      await camera.dispose();
      throw StateError('Camera list changed. Rescan to continue.');
    }
    _camera = camera;
    size = resolution;
    final ready = Completer<void>();
    void failed(Object error) {
      warning = error.toString();
      if (!ready.isCompleted) ready.completeError(error);
    }

    try {
      _errors = camera.errors.listen(failed);
      _frames = camera.frames(size: sizes[size]).listen((frame) {
        try {
          if (!ready.isCompleted) ready.complete();
          // All browsers waiting for a frame share a single encode.
          final request = _pending;
          if (request != null) {
            _pending = null;
            final bytes =
                jpeg.encode(frame.pixels, frame.width, frame.height, 78);
            if (bytes == null) {
              request.completeError(StateError('JPEG encoding failed'));
            } else {
              request.complete(bytes);
            }
          }
        } finally {
          frame.release();
        }
      }, onError: failed);
      await ready.future.timeout(const Duration(seconds: 12));
      await _loadControls(camera);
    } catch (_) {
      await close();
      rethrow;
    }
  }

  Future<Uint8List?> preview() {
    // Switching cameras invalidates a pending browser request.
    if (_camera == null) return Future.value();
    final request = _pending ??= Completer<Uint8List?>();
    return request.future.timeout(const Duration(seconds: 6), onTimeout: () {
      if (_pending == request) _pending = null;
      throw StateError('Waiting for camera frames');
    });
  }

  Future<String> _v4l(String argument) async {
    final result = await Process.run('v4l2-ctl', ['-d', sensor!, argument]);
    if (result.exitCode != 0) {
      throw StateError('Sensor control failed: ${result.stderr}');
    }
    return result.stdout as String;
  }

  Future<void> _loadControls(PiCamera camera) async {
    if (_useSensor) {
      try {
        final lines = (await _v4l('--list-ctrls')).split('\n');
        for (final entry in _sensorKeys.entries) {
          for (final line in lines) {
            if (!line.trimLeft().startsWith('${entry.value} ')) continue;
            final values = {
              for (final m in RegExp(r'(\w+)=(-?\d+)').allMatches(line))
                m[1]!: int.parse(m[2]!)
            };
            if (values['value'] == null || values['default'] == null) continue;
            controls[entry.key] = {
              'min': values['min'] ?? 0,
              'max': values['max'] ?? 1,
              'step': values['step'] ?? 1,
              'value': values['value'],
              'default': values['default'],
            };
          }
        }
        return;
      } on Exception catch (e) {
        warning = 'Sensor controls unavailable: $e';
      } on StateError catch (e) {
        warning = e.message;
      }
    }
    for (final name in [
      'Brightness',
      'Contrast',
      'Saturation',
      'Sharpness',
      'ExposureValue',
      'ScalerCrop'
    ]) {
      final range = camera.info.controls[name];
      if (range == null) continue;
      final zoom = name == 'ScalerCrop';
      if (!zoom && (range.min is! num || range.max is! num)) continue;
      final initial = zoom ? 1 : range.defaultValue;
      if (initial is! num) continue;
      controls[zoom ? 'Zoom' : name] = {
        'min': zoom ? 1 : range.min,
        'max': zoom ? 4 : range.max,
        'step': .01,
        'value': initial,
        'default': initial,
      };
    }
    for (final key in ['Mirror', 'Invert']) {
      controls[key] = {'min': 0, 'max': 1, 'step': 1, 'value': 0, 'default': 0};
    }
  }

  Future<void> _set(String key, Object? value) async {
    final control = controls[key];
    if (control == null ||
        value is! num ||
        !value.isFinite ||
        value < (control['min'] as num) ||
        value > (control['max'] as num) ||
        (control['step'] == 1 && value != value.round())) {
      throw const FormatException('Invalid camera control');
    }
    final camera = _camera!;
    if (_useSensor && _sensorKeys.containsKey(key)) {
      await _v4l('--set-ctrl=${_sensorKeys[key]}=${value.toInt()}');
    } else {
      final v = value.toDouble();
      switch (key) {
        case 'Brightness':
          camera.brightness = v;
        case 'Contrast':
          camera.contrast = v;
        case 'Saturation':
          camera.saturation = v;
        case 'Sharpness':
          camera.sharpness = v;
        case 'ExposureValue':
          camera.exposureCompensation = v;
        case 'Zoom':
          camera.zoom = v;
        case 'Mirror':
          await camera.flip(horizontal: v == 1);
        case 'Invert':
          await camera.flip(vertical: v == 1);
        default:
          throw const FormatException('Unsupported control');
      }
    }
    control['value'] = value;
  }

  File _newFile(String extension) {
    final id = DateTime.now().toUtc().microsecondsSinceEpoch;
    final suffix =
        Random.secure().nextInt(1 << 24).toRadixString(16).padLeft(6, '0');
    return File('${directory.path}/.picam-$id-$suffix.$extension');
  }

  Future<void> _publish(File file) async {
    if (await file.length() == 0) throw StateError('Capture was empty');
    await file
        .rename('${directory.path}/${file.uri.pathSegments.last.substring(1)}');
  }

  Future<void> _finish() async {
    final video = _video!;
    try {
      await _camera!.stopRecording();
      await _publish(video);
    } finally {
      _limit?.cancel();
      _video = null;
      _elapsed
        ..stop()
        ..reset();
    }
  }

  Future<void> act(Json data) async {
    if (busy) throw StateError('Camera busy. Please retry.');
    if (data['generation'] != generation) {
      throw StateError('Camera changed. Refresh and retry.');
    }
    busy = true;
    try {
      final action = data['action'];
      if (recording && !['pause', 'resume', 'stop', 'photo'].contains(action)) {
        throw StateError('Stop recording before changing camera settings.');
      }
      if (action == 'refresh') return await refresh();
      if (action == 'select' && data['index'] is int) {
        return await _open(data['index'] as int, sizes.keys.first);
      }
      final camera = _camera;
      if (camera == null) throw StateError('Choose a camera first.');
      switch (action) {
        case 'size':
          await _open(camera.info.index, data['size'].toString());
        case 'control':
          await _set(data['key'].toString(), data['value']);
        case 'reset':
          for (final item in controls.entries) {
            if (item.value['value'] != item.value['default']) {
              await _set(item.key, item.value['default']);
            }
          }
        case 'photo':
          final file = _newFile('jpg');
          await camera.takePhoto(file.path, size: sizes[size]);
          await _publish(file);
        case 'record':
          final file = _newFile('mp4');
          await camera.startRecording(file.path, size: sizes[size]);
          _video = file;
          _elapsed.start();
          // Bound wall time even if a browser disconnects while paused.
          _limit = Timer.periodic(const Duration(seconds: 1), (timer) async {
            if (busy ||
                _video != file ||
                (timer.tick < 300 && camera.isRecording)) {
              return;
            }
            try {
              await act({'action': 'stop', 'generation': generation});
            } catch (e) {
              warning = e.toString();
            }
          });
        case 'stop' when recording:
          await _finish();
        case 'pause' when recording:
          await camera.pauseRecording();
          _elapsed.stop();
        case 'resume' when recording:
          await camera.resumeRecording();
          _elapsed.start();
        default:
          throw const FormatException('Invalid action for current state');
      }
    } finally {
      busy = false;
    }
  }

  Future<void> close() async {
    generation++;
    try {
      if (recording) await _finish();
    } finally {
      _pending?.complete(null);
      _pending = null;
      controls.clear();
      final camera = _camera;
      _camera = null;
      await _errors?.cancel();
      await _frames?.cancel();
      await camera?.dispose();
    }
  }
}
