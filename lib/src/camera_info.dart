// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// Description of an attached camera.

import 'dart:convert';
import 'dart:math' show Rectangle;

import 'types.dart';

/// Where a camera is mounted.
enum CameraLocation { front, back, external }

/// One readout mode of the image sensor.
class SensorMode {
  /// Creates a sensor mode.
  const SensorMode({
    required this.size,
    required this.bitDepth,
    required this.format,
    this.maxFps,
    this.crop,
  });

  /// Creates a mode from the JSON of the native library.
  factory SensorMode.fromJson(Map<String, dynamic> json) => SensorMode(
        size: Resolution(json['width'] as int, json['height'] as int),
        bitDepth: json['bitDepth'] as int,
        format: json['format'] as String,
        maxFps: (json['maxFps'] as num?)?.toDouble(),
        crop: _rectangle(json['crop']),
      );

  /// Output size of the sensor in this mode.
  final Resolution size;

  /// Bits per pixel of the raw data.
  final int bitDepth;

  /// libcamera name of the raw format, e.g. `SGBRG10_CSI2P`.
  final String format;

  /// Highest frame rate of the mode, `null` if unknown.
  final double? maxFps;

  /// The part of the pixel array this mode reads. A crop smaller than the
  /// pixel array means a narrower field of view.
  final Rectangle<int>? crop;

  /// Selects this mode in a [CameraConfig].
  SensorModeSelection get selection =>
      SensorModeSelection(size, bitDepth: bitDepth);

  @override
  String toString() {
    final fps = maxFps == null ? '' : ' @ ${maxFps!.toStringAsFixed(2)} fps';
    final area = crop == null
        ? ''
        : ', crop (${crop!.left}, ${crop!.top})/${crop!.width}x${crop!.height}';
    // a webcam has image formats without a bit depth
    final depth = bitDepth > 0 ? ' $bitDepth-bit' : '';
    return '$size$depth $format$fps$area';
  }
}

/// Value range of a camera control.
class ControlRange {
  /// Creates a range.
  const ControlRange({this.min, this.max, this.defaultValue});

  /// Smallest value: a `num`, `bool`, or for structured controls a map/list.
  final Object? min;

  /// Largest value.
  final Object? max;

  /// Value used when the control is not set.
  final Object? defaultValue;

  @override
  String toString() => '[$min .. $max], default $defaultValue';
}

/// Describes an attached camera.
class CameraInfo {
  /// Creates a camera description.
  const CameraInfo({
    required this.index,
    required this.id,
    required this.model,
    required this.hasHardwareH264Encoder,
    this.hasSoftwareH264Encoder = false,
    this.microphone,
    required this.properties,
    required this.controls,
    required this.modes,
  });

  /// Parses the JSON produced by the native library.
  factory CameraInfo.fromJson(String source) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    final controls = <String, ControlRange>{};
    (json['controls'] as Map<String, dynamic>? ?? const {})
        .forEach((name, value) {
      final range = value as Map<String, dynamic>;
      controls[name] = ControlRange(
          min: range['min'], max: range['max'], defaultValue: range['default']);
    });
    final modes = (json['modes'] as List<dynamic>?)
        ?.map((m) => SensorMode.fromJson(m as Map<String, dynamic>))
        .toList();
    return CameraInfo(
      index: json['index'] as int,
      id: json['id'] as String,
      model: json['model'] as String?,
      hasHardwareH264Encoder: json['h264Encoder'] as bool? ?? false,
      hasSoftwareH264Encoder: json['softwareH264Encoder'] as bool? ?? false,
      microphone: json['microphone'] as String?,
      properties: Map<String, Object?>.unmodifiable(
          json['properties'] as Map<String, dynamic>? ?? const {}),
      controls: Map<String, ControlRange>.unmodifiable(controls),
      modes: modes == null ? null : List<SensorMode>.unmodifiable(modes),
    );
  }

  /// Position in [Picam.cameras], used by [PiCamera.open].
  final int index;

  /// libcamera's unique id, usually the device tree path of the sensor.
  final String id;

  /// Sensor model, for example `ov5647` or `imx708`.
  final String? model;

  /// Whether this Raspberry Pi has the H.264 hardware encoder (all models
  /// before the Pi 5).
  final bool hasHardwareH264Encoder;

  /// Whether `libpicam.so` was built with the software H.264 encoder
  /// (OpenH264), which records on systems without the hardware encoder.
  final bool hasSoftwareH264Encoder;

  /// Whether video recording is possible: there is a hardware or a software
  /// H.264 encoder. See [VideoOptions.encoder].
  bool get hasH264Encoder => hasHardwareH264Encoder || hasSoftwareH264Encoder;

  /// The microphone built into this camera, as an ALSA device name; `null`
  /// when it has none (the Pi cameras, some webcams). It is what
  /// `VideoOptions(audio: AudioOptions())` records from.
  final String? microphone;

  /// All libcamera properties of the camera by name.
  final Map<String, Object?> properties;

  /// The controls the camera supports, by libcamera name, with their ranges.
  final Map<String, ControlRange> controls;

  /// The sensor modes, or `null` if they could not be determined because
  /// another process is using the camera.
  final List<SensorMode>? modes;

  /// Where the camera is mounted, if known.
  CameraLocation? get location {
    final value = properties['Location'];
    return value is int && value >= 0 && value < CameraLocation.values.length
        ? CameraLocation.values[value]
        : null;
  }

  /// Mounting rotation of the sensor in degrees.
  int get rotation => (properties['Rotation'] as int?) ?? 0;

  /// Name of the libcamera pipeline handler, e.g. `rpi/vc4` (Pi 4 and
  /// earlier), `rpi/pisp` (Pi 5) or `uvcvideo` (USB webcam).
  String? get pipelineHandler => properties['PipelineHandler'] as String?;

  /// Whether this is a USB webcam (UVC) rather than a camera on the CSI
  /// connector.
  ///
  /// A webcam delivers only the image sizes listed in [modes], chooses its
  /// frame rate itself and has few controls; see the README.
  bool get isUsb => pipelineHandler == 'uvcvideo';

  /// Size of one pixel in nanometres.
  Resolution? get unitCellSize => _resolution(properties['UnitCellSize']);

  /// Bayer pattern of the sensor as reported by libcamera
  /// (0 RGGB, 1 GRBG, 2 GBRG, 3 BGGR, 4 RGB, 5 mono).
  int? get colorFilterArrangement =>
      properties['ColorFilterArrangement'] as int?;

  /// The full resolution of the sensor: the size of its active pixel area,
  /// which is the largest image the camera delivers.
  Resolution? get pixelArraySize {
    final active = properties['PixelArrayActiveAreas'];
    if (active is List && active.isNotEmpty) {
      final first = _resolution(active.first);
      if (first != null) {
        return first;
      }
    }
    // without an active area: the whole array, which may include a border
    // (the property name differs between libcamera versions)
    final size = _resolution(properties['PixelArraySize']) ??
        _resolution(properties['PixelArrayArea']);
    if (size != null) {
      return size;
    }
    Resolution? largest;
    for (final mode in modes ?? const <SensorMode>[]) {
      if (largest == null ||
          mode.size.width * mode.size.height > largest.width * largest.height) {
        largest = mode.size;
      }
    }
    return largest;
  }

  /// Whether the camera has the control with this libcamera name, e.g.
  /// `LensPosition` for a focus motor.
  bool supports(String control) => controls.containsKey(control);

  /// Whether the camera has autofocus.
  bool get hasAutofocus => supports('AfMode');

  /// Whether this camera can autofocus on a selected region.
  bool get supportsFocusPoint =>
      hasAutofocus && supports('AfMetering') && supports('AfWindows');

  @override
  String toString() {
    final buffer = StringBuffer('$index: ${model ?? 'camera'}');
    final size = pixelArraySize;
    if (size != null) {
      buffer.write(' [$size]');
    }
    buffer.write(' ($id)');
    for (final mode in modes ?? const <SensorMode>[]) {
      buffer.write('\n    $mode');
    }
    return buffer.toString();
  }
}

Resolution? _resolution(Object? value) {
  if (value is Map && value['width'] is int && value['height'] is int) {
    return Resolution(value['width'] as int, value['height'] as int);
  }
  return null;
}

Rectangle<int>? _rectangle(Object? value) {
  if (value is Map &&
      value['x'] is int &&
      value['y'] is int &&
      value['width'] is int &&
      value['height'] is int) {
    return Rectangle<int>(value['x'] as int, value['y'] as int,
        value['width'] as int, value['height'] as int);
  }
  return null;
}
