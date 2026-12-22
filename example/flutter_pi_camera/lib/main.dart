// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// A camera app for flutter-pi: live stream, photos and videos.
//
// Self test for a Raspberry Pi without display: start the app with the
// environment variable PICAM_DEMO_SELFTEST=/path/to/screenshot.png. It then
// shows the stream for a few seconds, saves a screenshot of its own window,
// takes a photo, records a short video, prints the results and exits.

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dart_picam/dart_picam.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'picam_preview.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CameraApp());
}

class CameraApp extends StatelessWidget {
  const CameraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'dart_picam',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFC51A4A),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const CameraPage(),
    );
  }
}

class CameraPage extends StatefulWidget {
  const CameraPage({super.key});

  @override
  State<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends State<CameraPage> {
  final GlobalKey _screenKey = GlobalKey();
  PiCamera? _camera;
  String? _error;
  String _status = 'Opening camera ...';
  double _fps = 0;
  bool _busy = false;
  bool _recording = false;
  bool _greyscale = false;
  bool _hflip = false;
  double _brightness = 0;
  late final Directory _outputDirectory;

  @override
  void initState() {
    super.initState();
    final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
    _outputDirectory = Directory('$home/picam_captures');
    _open();
  }

  Future<void> _open() async {
    try {
      // After a hot restart the native library may still hold the camera.
      Picam.reset();
      _outputDirectory.createSync(recursive: true);
      final camera = await PiCamera.openAsync(
        // 0 is the first camera; a USB webcam comes after the Pi camera
        int.tryParse(Platform.environment['PICAM_DEMO_CAMERA'] ?? '') ?? 0,
      );
      if (!mounted) {
        await camera.dispose();
        return;
      }
      setState(() {
        _camera = camera;
        _status = 'Ready';
      });
      final selftest = Platform.environment['PICAM_DEMO_SELFTEST'];
      if (selftest != null && selftest.isNotEmpty) {
        unawaited(_selfTest(camera, selftest));
      }
    } catch (e) {
      debugPrint('camera error: $e');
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

  String _fileName(String extension) {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
    return '${_outputDirectory.path}/picam_$stamp.$extension';
  }

  Future<void> _run(
    String label,
    Future<String> Function(PiCamera camera) action,
  ) async {
    final camera = _camera;
    if (camera == null || _busy) {
      return;
    }
    setState(() {
      _busy = true;
      _status = label;
    });
    try {
      final result = await action(camera);
      if (mounted) {
        setState(() => _status = result);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _status = 'Failed: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _takePhoto() => _run('Taking photo ...', (camera) async {
    final path = await camera.takePhoto(_fileName('jpg'));
    return 'Saved $path';
  });

  Future<void> _toggleRecording() =>
      _run(_recording ? 'Stopping ...' : 'Starting ...', (camera) async {
        if (_recording) {
          try {
            final stats = await camera.stopRecording();
            return 'Saved ${stats.path} (${stats.frames} frames, '
                '${(stats.bytes / 1e6).toStringAsFixed(1)} MB)';
          } finally {
            // the recording has ended, also when its file could not be finished
            if (mounted) {
              setState(() => _recording = camera.isRecording);
            }
          }
        }
        await camera.startRecording(_fileName('mp4'));
        setState(() => _recording = true);
        return 'Recording ...';
      });

  Future<void> _toggleFlip() => _run('Flipping ...', (camera) async {
    await camera.flip(horizontal: !_hflip);
    setState(() => _hflip = !_hflip);
    return 'Ready';
  });

  /// Exercises the app without a human, see the comment at the top.
  Future<void> _selfTest(PiCamera camera, String screenshotPath) async {
    void log(String message) => stdout.writeln('SELFTEST: $message');
    var failed = false;
    try {
      log('camera ${camera.info.model} ${camera.info.pixelArraySize}');
      await Future<void>.delayed(const Duration(seconds: 5));
      log(
        'preview ${camera.activeConfig?.previewSize} at ${_fps.toStringAsFixed(1)} fps',
      );
      if (_fps < 5) {
        failed = true;
        log('ERROR: the preview is not running');
      }

      final boundary =
          _screenKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File(screenshotPath).writeAsBytesSync(png!.buffer.asUint8List());
      log('screenshot $screenshotPath ${image.width}x${image.height}');
      image.dispose();

      await _takePhoto();
      log('photo: $_status');
      if (_status.startsWith('Failed')) {
        failed = true;
      }
      await _toggleRecording();
      await Future<void>.delayed(const Duration(seconds: 3));
      log('preview while recording at ${_fps.toStringAsFixed(1)} fps');
      await _toggleRecording();
      log('video: $_status');
      if (_status.startsWith('Failed')) {
        failed = true;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
      log('preview after recording at ${_fps.toStringAsFixed(1)} fps');
      if (_fps < 5) {
        failed = true;
        log('ERROR: the preview did not come back');
      }
    } catch (e, stack) {
      failed = true;
      log('ERROR: $e\n$stack');
    }
    await camera.dispose();
    log(failed ? 'FAILED' : 'PASSED');
    exit(failed ? 1 : 0);
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    final Widget body;
    if (_error != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center),
        ),
      );
    } else if (camera == null) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = Row(
        children: [
          Expanded(child: _buildPreview(camera)),
          SizedBox(width: 280, child: _buildPanel(camera)),
        ],
      );
    }
    return RepaintBoundary(
      key: _screenKey,
      child: Scaffold(body: SafeArea(child: body)),
    );
  }

  Widget _buildPreview(PiCamera camera) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: Colors.black,
          child: PicamPreview(
            camera: camera,
            onFps: (fps) => setState(() => _fps = fps),
            onError: (error) =>
                setState(() => _status = 'Stream failed: $error'),
          ),
        ),
        Positioned(
          left: 12,
          top: 12,
          child: _Badge(text: '${_fps.toStringAsFixed(1)} fps'),
        ),
        if (_recording)
          const Positioned(
            right: 12,
            top: 12,
            child: _Badge(text: '● REC', color: Colors.red),
          ),
      ],
    );
  }

  Widget _buildPanel(PiCamera camera) {
    final info = camera.info;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(info.model ?? 'Camera', style: theme.textTheme.headlineSmall),
          Text(
            '${info.pixelArraySize ?? ''}  •  libcamera ${Picam.libcameraVersion}',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          if (info.isUsb)
            Text(
              // a webcam lists every size once per format
              '${{for (final m in info.modes ?? const <SensorMode>[]) m.format}.join(' and ')}, '
              '${{for (final m in info.modes ?? const <SensorMode>[]) m.size}.length} sizes',
              style: theme.textTheme.bodySmall,
            )
          else
            for (final mode in info.modes ?? const <SensorMode>[])
              Text(
                '${mode.size}  ${mode.maxFps?.toStringAsFixed(0) ?? '?'} fps',
                style: theme.textTheme.bodySmall,
              ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _busy || _recording ? null : _takePhoto,
            icon: const Icon(Icons.photo_camera),
            label: const Text('Photo'),
          ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: _busy || !info.hasH264Encoder ? null : _toggleRecording,
            icon: Icon(_recording ? Icons.stop : Icons.videocam),
            label: Text(_recording ? 'Stop' : 'Record'),
          ),
          const SizedBox(height: 16),
          Text('Brightness', style: theme.textTheme.labelMedium),
          Slider(
            value: _brightness,
            min: -1,
            max: 1,
            onChanged: (value) {
              camera.brightness = value;
              setState(() => _brightness = value);
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Greyscale'),
            value: _greyscale,
            onChanged: (value) {
              camera.greyscale = value;
              setState(() => _greyscale = value);
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Mirror'),
            value: _hflip,
            onChanged: _busy || _recording ? null : (_) => _toggleFlip(),
          ),
          const Spacer(),
          Text(_status, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, this.color = Colors.black54});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(text, style: const TextStyle(color: Colors.white)),
      ),
    );
  }
}
