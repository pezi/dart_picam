// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';

import 'env.dart';
import 'ui.dart';

/// The frame of an example app: opens the camera and shows what [builder]
/// makes of it, or why the camera could not be opened.
///
/// `PICAM_DEMO_ROTATE=180` turns the picture of a camera that is mounted
/// upside down.
class DemoApp extends StatefulWidget {
  const DemoApp({super.key, required this.title, required this.builder});

  final String title;
  final Widget Function(PiCamera camera) builder;

  @override
  State<DemoApp> createState() => _DemoAppState();
}

class _DemoAppState extends State<DemoApp> {
  PiCamera? _camera;
  String? _error;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      // After a hot restart the native library may still hold the camera.
      Picam.reset();
      // 0 is the first camera; a USB webcam comes after the Pi camera
      final camera = await PiCamera.openAsync(demoInt('CAMERA', 0, max: 15));
      try {
        if (demoEnv('ROTATE') == '180') {
          await camera.flip(horizontal: true, vertical: true);
        }
      } catch (_) {
        await camera.dispose();
        rethrow;
      }
      if (!mounted) {
        await camera.dispose();
        return;
      }
      setState(() => _camera = camera);
    } catch (e) {
      debugPrint('start failed: $e');
      if (mounted) {
        setState(() => _error = '$e');
      }
    }
  }

  @override
  void dispose() {
    _camera?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    return MaterialApp(
      title: widget.title,
      debugShowCheckedModeBanner: false,
      theme: demoTheme(),
      home: camera != null
          ? widget.builder(camera)
          : Scaffold(
              body: Center(
                child: _error == null
                    ? const CircularProgressIndicator(color: DemoColors.accent)
                    : Padding(
                        padding: const EdgeInsets.all(40),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.videocam_off_rounded,
                              size: 80,
                              color: DemoColors.accent2,
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'The camera could not be started',
                              style: TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 18,
                                color: DemoColors.dim,
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
            ),
    );
  }
}
