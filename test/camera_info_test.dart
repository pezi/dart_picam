// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'dart:math' show Rectangle;

import 'package:dart_picam/dart_picam.dart';
import 'package:test/test.dart';

const _json = '''
{"index":0,"id":"/base/soc/i2c0mux/i2c@1/ov5647@36","model":"ov5647","h264Encoder":true,
 "properties":{"Location":2,"Rotation":180,"Model":"ov5647",
   "UnitCellSize":{"width":1400,"height":1400},
   "PixelArrayArea":{"x":0,"y":0,"width":2592,"height":1944},
   "PixelArrayActiveAreas":[{"x":16,"y":6,"width":2592,"height":1944}],
   "ColorFilterArrangement":2,"PipelineHandler":"rpi/vc4"},
 "controls":{"Brightness":{"min":-1,"max":1,"default":0},
   "AwbEnable":{"min":false,"max":true,"default":null},
   "ScalerCrop":{"min":{"x":0,"y":0,"width":64,"height":64},
                 "max":{"x":0,"y":0,"width":2592,"height":1944},
                 "default":{"x":0,"y":0,"width":2592,"height":1944}}},
 "modes":[
   {"width":640,"height":480,"bitDepth":10,"format":"SGBRG10_CSI2P","maxFps":62.5,
    "crop":{"x":16,"y":0,"width":2560,"height":1920}},
   {"width":2592,"height":1944,"bitDepth":10,"format":"SGBRG10_CSI2P","maxFps":null,"crop":null}]}
''';

void main() {
  group('CameraInfo.fromJson', () {
    final info = CameraInfo.fromJson(_json);

    test('point focus requires both window and metering controls', () {
      expect(info.supportsFocusPoint, isFalse);
      CameraInfo withFocus(String controls) => CameraInfo.fromJson(
          '{"index":0,"id":"af","controls":{"AfMode":{},$controls}}');
      expect(withFocus('"AfMetering":{}').supportsFocusPoint, isFalse);
      expect(withFocus('"AfWindows":{}').supportsFocusPoint, isFalse);
      expect(withFocus('"AfWindows":{},"AfMetering":{}').supportsFocusPoint,
          isTrue);
    });

    test('basic fields', () {
      expect(info.index, 0);
      expect(info.id, '/base/soc/i2c0mux/i2c@1/ov5647@36');
      expect(info.model, 'ov5647');
      expect(info.hasH264Encoder, isTrue);
    });

    test('properties', () {
      expect(info.location, CameraLocation.external);
      expect(info.rotation, 180);
      expect(info.pipelineHandler, 'rpi/vc4');
      expect(info.unitCellSize, const Resolution(1400, 1400));
      expect(info.colorFilterArrangement, 2);
      expect(info.pixelArraySize, const Resolution(2592, 1944));
    });

    test('controls', () {
      expect(info.supports('Brightness'), isTrue);
      expect(info.supports('LensPosition'), isFalse);
      expect(info.hasAutofocus, isFalse);
      expect(info.controls['Brightness']!.min, -1);
      expect(info.controls['Brightness']!.max, 1);
      expect(info.controls['Brightness']!.defaultValue, 0);
      expect(info.controls['AwbEnable']!.defaultValue, isNull);
    });

    test('sensor modes', () {
      final modes = info.modes!;
      expect(modes, hasLength(2));
      expect(modes[0].size, Resolution.vga);
      expect(modes[0].bitDepth, 10);
      expect(modes[0].format, 'SGBRG10_CSI2P');
      expect(modes[0].maxFps, 62.5);
      expect(modes[0].crop, const Rectangle<int>(16, 0, 2560, 1920));
      expect(modes[0].selection.size, Resolution.vga);
      expect(modes[0].selection.bitDepth, 10);
      expect(modes[1].maxFps, isNull);
      expect(modes[1].crop, isNull);
      expect(modes[0].toString(),
          contains('640x480 10-bit SGBRG10_CSI2P @ 62.50 fps'));
    });

    test('toString lists the modes', () {
      expect(info.toString(), startsWith('0: ov5647 [2592x1944]'));
      expect(info.toString(), contains('640x480'));
    });
  });

  group('CameraInfo with missing data', () {
    test('webcam with a microphone', () {
      final info = CameraInfo.fromJson(
          '{"index":2,"id":"/base/usb@0,0-1.3:1.0-046d:0825","model":"UVC Camera",'
          '"properties":{"PipelineHandler":"uvcvideo"},"controls":{},"modes":null,'
          '"microphone":"plughw:CARD=U0x46d0x825,DEV=0"}');
      expect(info.isUsb, isTrue);
      expect(info.microphone, 'plughw:CARD=U0x46d0x825,DEV=0');
    });

    test('recording is possible with either encoder', () {
      CameraInfo parse(String encoders) =>
          CameraInfo.fromJson('{"index":0,"id":"x","model":null,$encoders'
              '"properties":{},"controls":{},"modes":null}');
      // a Raspberry Pi 5 with a library built with OpenH264
      final pi5 = parse('"h264Encoder":false,"softwareH264Encoder":true,');
      expect(pi5.hasHardwareH264Encoder, isFalse);
      expect(pi5.hasSoftwareH264Encoder, isTrue);
      expect(pi5.hasH264Encoder, isTrue);
      // a Raspberry Pi 4 with a library from before the software encoder
      final pi4 = parse('"h264Encoder":true,');
      expect(pi4.hasHardwareH264Encoder, isTrue);
      expect(pi4.hasSoftwareH264Encoder, isFalse);
      expect(pi4.hasH264Encoder, isTrue);
    });

    test('camera in use by another process has no modes', () {
      final info = CameraInfo.fromJson(
          '{"index":1,"id":"x","model":null,"properties":{},"controls":{},"modes":null}');
      expect(info.modes, isNull);
      expect(info.model, isNull);
      expect(info.hasH264Encoder, isFalse);
      expect(info.hasHardwareH264Encoder, isFalse);
      expect(info.hasSoftwareH264Encoder, isFalse);
      expect(info.microphone, isNull);
      expect(info.location, isNull);
      expect(info.rotation, 0);
      expect(info.pixelArraySize, isNull);
    });

    test('sensor size falls back to the largest mode', () {
      final info = CameraInfo.fromJson(
          '{"index":0,"id":"x","model":"m","properties":{},'
          '"controls":{},"modes":['
          '{"width":640,"height":480,"bitDepth":10,"format":"R10","maxFps":30,"crop":null},'
          '{"width":1920,"height":1080,"bitDepth":10,"format":"R10","maxFps":30,"crop":null}]}');
      expect(info.pixelArraySize, Resolution.fullHd);
    });

    test('older libcamera property name PixelArraySize', () {
      final info = CameraInfo.fromJson('{"index":0,"id":"x","model":"m",'
          '"properties":{"PixelArraySize":{"width":4056,"height":3040}},'
          '"controls":{},"modes":null}');
      expect(info.pixelArraySize, const Resolution(4056, 3040));
    });
  });
}
