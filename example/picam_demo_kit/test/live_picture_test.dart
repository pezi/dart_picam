// Copyright (c) 2026, the dart_picam authors. BSD-style license, see LICENSE.
import 'dart:async';
import 'dart:ffi';
import 'dart:ui' as ui;

import 'package:dart_picam/dart_picam.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picam_demo_kit/picam_demo_kit.dart';

class _Camera extends Fake implements PiCamera {
  var stream = StreamController<CameraFrame>.broadcast(sync: true);
  bool available = true;
  bool deliver = true;
  int released = 0, attempts = 0, detached = 0, submitted = 0;

  @override
  bool get isDisposed => false;
  @override
  CameraConfig? activeConfig;
  @override
  int? previewTextureId;
  @override
  int? get previewTextureFrames => previewTextureId == null ? null : submitted;
  @override
  int? tryCreatePreviewTexture() {
    attempts++;
    submitted = 0;
    return previewTextureId = available ? attempts : null;
  }

  @override
  bool setTextureMode({bool deliverFrames = false, bool paused = false}) {
    deliver = deliverFrames;
    return previewTextureId != null;
  }

  @override
  void detachPreviewTexture() {
    detached++;
    previewTextureId = null;
    deliver = true;
  }

  @override
  Stream<CameraFrame> frames({Resolution? size, double? fps}) => stream.stream;

  void emit() {
    if (previewTextureId != null) {
      submitted++;
      if (!deliver) return;
    }
    stream.add(
      CameraFrame.internal(
        pixels: Uint8List.fromList(
          List.filled(4, [128, 24, 0, 255]).expand((e) => e).toList(),
        ),
        pointer: nullptr,
        width: 2,
        height: 2,
        sequence: 1,
        dropped: 0,
        timestamp: Duration.zero,
        onRelease: () => released++,
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Camera camera;
  late LivePicture picture;

  setUp(() {
    camera = _Camera();
    picture = LivePicture(camera, Resolution.vga)..start();
  });

  tearDown(() async {
    await picture.dispose();
    await camera.stream.close();
  });

  test('texture preview can enable analysis and stop it again', () async {
    camera.emit();
    expect(camera.deliver, isFalse);
    expect(camera.released, 1);
    camera.emit();
    expect(picture.total, 1);
    var analysed = 0;
    picture.onFrame = (frame) {
      expect(frame.pixels.first, 128);
      analysed++;
    };
    camera.emit();
    expect(analysed, 1);
    expect(camera.released, 2);
    expect(picture.image.value, isNull);
    picture.onFrame = null;
    expect(camera.deliver, isFalse);
    await picture.stop();
    expect(camera.detached, 1);
    expect(picture.total, 2);
    picture.start();
    camera.emit();
    expect(picture.texture.value?.id, 2);
  });

  test(
    'freeze borrows one frame and returns to texture-only preview',
    () async {
      camera.emit();
      final still = picture.snapshot();
      expect(camera.deliver, isTrue);
      camera.emit();
      final image = await still;
      expect(
        (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
            .getUint8(0),
        128,
      );
      image.dispose();
      expect(camera.deliver, isFalse);
      expect(camera.released, 2);
      expect(picture.texture.value, isNotNull);
      expect(picture.image.value, isNull);
    },
  );

  test(
    'processed pixels replace the texture until live mode resumes',
    () async {
      var effect = false;
      picture.render = (frame) =>
          effect ? (frame.copyPixels()..[0] = 77) : frame.pixels;
      camera.emit();
      expect(camera.deliver, isTrue);
      effect = true;
      final still = picture.snapshot();
      camera.emit();
      final image = await still;
      expect((await image.toByteData())!.getUint8(0), 77);
      image.dispose();
      expect(camera.detached, 1);
      expect(picture.texture.value, isNull);
      expect(picture.image.value, isNotNull);
      effect = false;
      camera.emit();
      expect(picture.texture.value?.id, 2);
      expect(picture.image.value, isNull);
    },
  );

  test(
    'GPU loss falls back and reconfiguration allows a fresh attempt',
    () async {
      camera.emit();
      camera.previewTextureId = null;
      final still = picture.snapshot();
      camera.emit();
      (await still).dispose();
      expect(camera.attempts, 1);
      expect(picture.image.value, isNotNull);
      camera.activeConfig = const CameraConfig.video(
        previewSize: Resolution.vga,
      );
      camera.emit();
      expect(picture.texture.value?.id, 2);
    },
  );

  test('CPU-only cameras still support snapshots', () async {
    camera.available = false;
    final still = picture.snapshot();
    camera.emit();
    (await still).dispose();
    expect(picture.texture.value, isNull);
    expect(picture.image.value!.width, 2);
    expect(camera.released, 1);
  });

  test('stopping cancels a pending freeze', () async {
    camera.emit();
    final cancelled = expectLater(picture.snapshot(), throwsStateError);
    await picture.stop();
    await cancelled;
    expect(camera.detached, 1);
  });

  testWidgets(
    'mirrored filtered view contains the texture at its camera aspect ratio',
    (tester) async {
      picture.texture.value = (id: 42, width: 640, height: 480);
      await tester.pumpWidget(
        LiveView(
          picture: picture,
          fit: BoxFit.contain,
          mirror: true,
          colorFilter: const ColorFilter.mode(
            Color(0xff000000),
            BlendMode.screen,
          ),
        ),
      );
      final texture = find.byType(Texture);
      expect(
        find.ancestor(of: texture, matching: find.byType(ColorFiltered)),
        findsOneWidget,
      );
      expect(
        find.ancestor(of: texture, matching: find.byType(Transform)),
        findsWidgets,
      );
      final box = tester.renderObject<RenderBox>(texture);
      final size =
          box.localToGlobal(box.size.bottomRight(Offset.zero)) -
          box.localToGlobal(Offset.zero);
      expect(size.dx, closeTo(-size.dy * 4 / 3, 0.001));
      await tester.pumpWidget(const SizedBox.shrink());
      picture.texture.value = null;
    },
  );

  test('a stream that ended is started again', () async {
    final errors = <Object>[];
    picture.onError = errors.add;
    camera.emit();
    expect(picture.texture.value, isNotNull);
    final ended = camera.stream;
    camera.stream = StreamController<CameraFrame>.broadcast(sync: true);
    ended.addError('unplugged');
    await ended.close();
    expect(errors, ['unplugged']);
    expect(picture.isRunning, isFalse);
    expect(picture.texture.value, isNull);
    await Future<void>.delayed(
      LivePicture.retryDelay + const Duration(milliseconds: 200),
    );
    expect(picture.isRunning, isTrue);
    camera.emit();
    expect(picture.texture.value, isNotNull);
  });

  test('stop() ends the attempts to start again', () async {
    final ended = camera.stream;
    camera.stream = StreamController<CameraFrame>.broadcast(sync: true);
    await ended.close();
    await picture.stop();
    await Future<void>.delayed(
      LivePicture.retryDelay + const Duration(milliseconds: 200),
    );
    expect(picture.isRunning, isFalse);
    // and start() works at once
    picture.start();
    expect(picture.isRunning, isTrue);
  });
}
