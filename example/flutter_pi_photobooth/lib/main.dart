// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// A photobooth for a touch screen on flutter-pi: live picture, looks,
// countdown, one photo or a sheet of four, and the photo by e-mail to an
// address typed on an on-screen keyboard.
//
// The settings are environment variables, see lib/settings.dart, and the
// mail account is a JSON file, see lib/mail_sender.dart.

import 'dart:async';
import 'dart:io';

import 'package:dart_picam/dart_picam.dart';
import 'package:material_ui/material_ui.dart';

import 'booth_page.dart';
import 'selftest.dart';
import 'settings.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PhotoboothApp());
}

class PhotoboothApp extends StatelessWidget {
  const PhotoboothApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'dart_picam photobooth',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        scaffoldBackgroundColor: BoothColors.background,
        colorScheme: ColorScheme.fromSeed(
          seedColor: BoothColors.accent,
          brightness: Brightness.dark,
        ),
      ),
      home: const _Booth(),
    );
  }
}

/// Opens the camera, then shows the photobooth.
class _Booth extends StatefulWidget {
  const _Booth();

  @override
  State<_Booth> createState() => _BoothState();
}

class _BoothState extends State<_Booth> {
  final BoothSettings _settings = BoothSettings.fromEnvironment();
  final GlobalKey<BoothPageState> _pageKey = GlobalKey();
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
      final camera = await PiCamera.openAsync(
        // 0 is the first camera; a USB webcam comes after the Pi camera
        int.tryParse(Platform.environment['PICAM_DEMO_CAMERA'] ?? '') ?? 0,
      );
      try {
        if (_settings.rotate) {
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
      final selfTest = _settings.selfTest;
      if (selfTest != null) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) =>
              unawaited(runSelfTest(_pageKey.currentState!, camera, selfTest)),
        );
      }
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
    if (camera != null) {
      return BoothPage(key: _pageKey, camera: camera, settings: _settings);
    }
    final u = unitOf(context);
    return Scaffold(
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(48 * u),
          child: _error == null
              ? const CircularProgressIndicator(color: BoothColors.accent)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.videocam_off_rounded,
                      size: 96 * u,
                      color: BoothColors.accent2,
                    ),
                    SizedBox(height: 20 * u),
                    Text(
                      'The camera could not be started',
                      style: TextStyle(
                        fontSize: 36 * u,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 12 * u),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 22 * u,
                        color: BoothColors.dim,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
