// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'package:picam_demo_kit/camera_web.dart';
import 'package:material_ui/material_ui.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DemoApp(title: 'IP camera', builder: IpCamera.new));
}

class IpCamera extends InspectionPage {
  const IpCamera(super.camera, {super.key});

  @override
  State<IpCamera> createState() => _IpCameraState();
}

class _IpCameraState extends WebCameraState<IpCamera> {
  @override
  String get title => 'IP camera';

  @override
  bool get writable => true;
  @override
  bool get shortPassword => true;
  @override
  String get hint =>
      'Open the address in a browser on your trusted network. Use Show login for the credentials.';

  @override
  Map<String, Object> details() => {
    'brightness': widget.camera.brightness,
    'contrast': widget.camera.contrast,
    'saturation': widget.camera.saturation,
  };
  @override
  void control(String name, double value) {
    if (name == 'reset') {
      widget.camera
        ..brightness = 0
        ..contrast = 1
        ..saturation = 1;
    } else if (name == 'brightness' && value >= -1 && value <= 1) {
      widget.camera.brightness = value;
    } else if (name == 'contrast' && value >= 0 && value <= 2) {
      widget.camera.contrast = value;
    } else if (name == 'saturation' && value >= 0 && value <= 2) {
      widget.camera.saturation = value;
    } else {
      throw ArgumentError(name);
    }
    if (mounted) setState(() {});
  }

  @override
  List<Widget> controls() => [
    ...networkControls(),
    const DemoText('JPEG quality', bold: true),
    DemoChoice<int>(
      keyPrefix: 'quality',
      values: const [55, 75, 90],
      selected: feed.quality,
      label: (v) => '$v%',
      onSelected: (v) => setState(() => feed.quality = v),
    ),
    for (final entry in details().entries)
      DemoText(
        '${entry.key}   ${(entry.value as double).toStringAsFixed(2)}',
        size: 21,
      ),
    DemoButton(
      key: const ValueKey('reset'),
      label: 'Reset controls',
      height: 70,
      onPressed: () {
        try {
          control('reset', 0);
        } catch (e) {
          setState(() => message = '$e');
        }
      },
    ),
  ];
  @override
  Future<void> selfTest(SelfTest t) async {
    await t.tap('quality-55');
    t.check(feed.quality == 55, 'quality selection');
    await checkWeb(t);
    t.check(server!.password.length == 6, 'six-character demo password');
    await t.screenshot('panel');
  }
}
