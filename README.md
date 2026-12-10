# dart_picam

[![pub package](https://img.shields.io/pub/v/dart_picam.svg)](https://pub.dev/packages/dart_picam)
[![Pub Points](https://img.shields.io/pub/points/dart_picam)](https://pub.dev/packages/dart_picam/score)
[![BSD License](https://img.shields.io/github/license/pezi/dart_picam)](https://opensource.org/license/bsd-3-clause)

Raspberry Pi camera for Dart: photos, videos, camera information and a live
frame stream, without a desktop and without Python. For the cameras on the
CSI connector and for USB webcams.

## 📖 Introduction

**dart_picam** talks to the camera through [libcamera](https://libcamera.org),
the same library `rpicam-apps` and the Python packages `picamera2` /
`picamzero` use. libcamera only has a C++ API, so the package brings a small
native library, `libpicam.so`, that wraps it in a plain C ABI and is called
with `dart:ffi`.

* **Photos** as JPEG at full sensor resolution, to a file or into memory
* **Videos** with the H.264 hardware encoder, as `.mp4` or raw `.h264`
* **Camera information**: model, sensor size, sensor modes with their frame
  rates, supported controls
* **Live stream** as RGBA frames, ready for `ui.decodeImageFromPixels`, for
  example in a [flutter-pi](https://github.com/ardera/flutter-pi) app
* **Controls**: brightness, contrast, saturation, sharpness, exposure time,
  gain, white balance, zoom, flip, focus
* **USB webcams** through the same API, see [USB webcams](#usb-webcams)
* No preview window: the package is made for systems without a desktop

```dart
import 'package:dart_picam/dart_picam.dart';

Future<void> main() async {
  print(Picam.cameras.first);

  final camera = PiCamera.open();
  await camera.takePhoto('photo.jpg');
  await camera.recordVideo('video.mp4', duration: const Duration(seconds: 5));
  await camera.dispose();
}
```

## 🏗 Installation

Everything happens on the Raspberry Pi (Raspberry Pi OS Bookworm or Trixie).

1. Install the build tools and the libcamera headers:

   ```bash
   sudo apt install -y cmake g++ pkg-config libcamera-dev libjpeg-dev
   ```

2. Add the package to your project:

   ```bash
   dart pub add dart_picam
   ```

3. Build the native library:

   ```bash
   dart run dart_picam:build_native
   ```

   This creates `native/build/libpicam.so` inside the package, where
   dart_picam finds it.

Check the camera with `rpicam-hello --list-cameras` first if nothing is found.

### 📚 Why the library is built on the Pi

libcamera does not keep a stable binary interface: every release has a new
library name (`libcamera.so.0.5`, `libcamera.so.0.8`, ...). A prebuilt
`libpicam.so` would only work with exactly one release of Raspberry Pi OS.
For the same reason **rebuild the library after a system update that brings
a new libcamera**; dart_picam tells you when the library no longer loads.

### How the library is found

In this order:

1. `Picam.setCustomLibrary('/path/to/libpicam.so')`
2. the environment variable `PICAM_LIBRARY`
3. the directory of the executable (a flutter-pi bundle, or a program built
   with `dart compile exe`)
4. the flutter-pi asset bundle directory
5. `native/build` of the package (after `build_native`)
6. the working directory
7. the system library path (`LD_LIBRARY_PATH`, `/usr/local/lib`, ...)

## 🪧 Examples

### Camera information

```dart
for (final camera in Picam.cameras) {
  print('${camera.model} ${camera.pixelArraySize}');
  for (final mode in camera.modes ?? const <SensorMode>[]) {
    print('  $mode');
  }
}
```

```
ov5647 2592x1944
  640x480 10-bit SGBRG10_CSI2P @ 62.50 fps, crop (16, 0)/2560x1920
  1296x972 10-bit SGBRG10_CSI2P @ 46.34 fps, crop (0, 0)/2592x1944
  1920x1080 10-bit SGBRG10_CSI2P @ 32.81 fps, crop (348, 434)/1928x1080
  2592x1944 10-bit SGBRG10_CSI2P @ 15.63 fps, crop (0, 0)/2592x1944
```

A USB webcam is listed after the Pi camera. Its modes are the image sizes it
offers, once per format and without a frame rate:

```
Microsoft LifeCam HD-3000: Mi 1280x800
  640x480 MJPEG
  1280x720 MJPEG
  ...
  640x480 YUYV
  1280x800 YUYV
```

### Photos

```dart
final camera = PiCamera.open();

await camera.takePhoto('full.jpg');
await camera.takePhoto('small.jpg', size: const Resolution(1296, 972), quality: 85);
final Uint8List jpeg = await camera.capturePhoto();

// shot-0001.jpg ... shot-0010.jpg, one every two seconds
await camera.captureSequence('shot.jpg', count: 10, interval: const Duration(seconds: 2));
```

### Videos

```dart
final stats = await camera.recordVideo('video.mp4', duration: const Duration(seconds: 10));
print(stats);

await camera.startRecording('long.h264', size: Resolution.fullHd);
// ...
await camera.stopRecording();
```

`.mp4` files are complete only after `stopRecording()`. A raw `.h264` stream
stays usable when the program is killed, and can be put into a container
later (`ffmpeg -framerate 30 -i long.h264 -c copy long.mp4`).

### Controls

```dart
camera.brightness = 0.1;                                  // -1.0 .. 1.0
camera.contrast = 1.2;
camera.greyscale = true;
camera.whiteBalance = WhiteBalance.daylight;
camera.exposureTime = const Duration(milliseconds: 10);   // null = automatic
camera.analogueGain = 2.0;                                // null = automatic
camera.zoom = 2.0;                                        // centre of the image
camera.crop = const Rectangle(0, 0, 1296, 972);           // or any part of the sensor
await camera.flip(horizontal: true);
print(camera.metadata);   // exposure, gain, lux, colour temperature of the last frame
```

Controls keep their values when the camera switches between preview, photo
and video.

### Live stream

```dart
final subscription = camera.frames(size: Resolution.vga).listen((frame) {
  // frame.pixels: width * height * 4 bytes, RGBA
  frame.release();
});
```

Listening starts the camera, cancelling the subscription stops it. Only the
newest frame is delivered; a slow listener skips frames instead of falling
behind. **Every frame has to be released.**

More in the [example](example) directory: `camera_info.dart`,
`take_photo.dart`, `record_video.dart`, `frame_stream.dart`, `timelapse.dart`.

### USB webcams

A USB webcam (UVC) appears in `Picam.cameras` after the Pi camera, with
`CameraInfo.isUsb` set, and is opened and used the same way:

```dart
final webcam = Picam.cameras.firstWhere((c) => c.isUsb);
final camera = PiCamera.open(webcam.index);
await camera.takePhoto('webcam.jpg');
```

Photos, the frame stream, flip and MP4/H.264 recording work. A webcam sends
YUYV or Motion JPEG instead of the YUV420 of the Pi cameras; `libpicam`
converts the frames in software. What is different:

* **Sizes.** Only the sizes in `CameraInfo.modes` exist. Another size gives
  the largest one that fits into it, preferably with the same aspect ratio;
  `activeConfig` and the frames tell the size in use. A smaller preview
  beside a recording is scaled in software.
* **Frame rate.** The camera chooses it; `frameRate` and the `fps` arguments
  have no effect or are rejected as unsupported. Images above 640x480 are
  taken as Motion JPEG, because webcams send YUYV of that size only slowly.
  Many webcams lower the rate in dim light; `v4l2-ctl -d /dev/videoN -c
  exposure_dynamic_framerate=0` turns that off.
* **Controls.** Usually brightness, contrast, saturation and exposure
  time; see `CameraInfo.controls`. The others throw `unsupported`.
* **No sensor modes, zoom, crop or exposure report.** `metadata` holds
  little more than the time of the frame.

The example apps open the webcam with `PICAM_DEMO_CAMERA=1`.

Tested with a Microsoft LifeCam HD-3000 on a Raspberry Pi 4 (30 fps live
picture and recording at 1280x720) and a Logitech C270 on a Raspberry Pi 3.

## 🍓 flutter-pi

[example/flutter_pi_camera](example/flutter_pi_camera) is a Flutter app with
a live preview, photo and record buttons. Its `PicamPreview` widget turns
each frame into a `ui.Image`:

```dart
PicamPreview(camera: camera, size: Resolution.vga)
```

Hints for Flutter apps:

* Use `PiCamera.openAsync()` and `Picam.listCameras()`; the synchronous
  variants block for a few hundred milliseconds.
* Call `Picam.reset()` first in `main()`. After a hot restart the native
  library is still loaded and may hold the camera of the previous run.
* Copy `libpicam.so` next to the app's asset bundle; see the README of the
  example.

### Face detection with OpenCV

[example/flutter_pi_face_detection](example/flutter_pi_face_detection) adds
OpenCV through [dartcv4](https://pub.dev/packages/dartcv4): faces in the live
stream are marked 30 times per second on a Raspberry Pi 4. OpenCV works on
the camera frame without a copy:

```dart
final image = cv.Mat.fromBuffer(
    frame.height, frame.width, cv.MatType.CV_8UC4, frame.pointer.cast());
```

Its README describes how to build dartcv4 for flutter-pi and what was
measured.

### Slideshow controlled by hand movements

[example/flutter_pi_slideshow](example/flutter_pi_slideshow) shows photos
with a shader transition. OpenCV looks for motion in the small camera
picture; a swipe of the hand changes the photo.

### Photobooth for a touch screen

[example/flutter_pi_photobooth](example/flutter_pi_photobooth) takes a photo
or a sheet of four after a countdown, with a choice of looks, and sends it
by e-mail to an address typed on its own on-screen keyboard.

### More apps for a touch screen

| Example | What it does |
|---|---|
| [flutter_pi_camera_controls](example/flutter_pi_camera_controls) | exposure, white balance and picture settings as sliders, with live histogram |
| [flutter_pi_timelapse](example/flutter_pi_timelapse) | a photo every few seconds, played and saved as a film |
| [flutter_pi_stop_motion](example/flutter_pi_stop_motion) | animation photo by photo, the previous one shining through the live picture |
| [flutter_pi_motion_camera](example/flutter_pi_motion_camera) | records an H.264 clip when OpenCV sees motion |
| [flutter_pi_scanner](example/flutter_pi_scanner) | OpenCV finds a page, straightens it and saves it |

They share [picam_demo_kit](example/picam_demo_kit).

## ⏱️ How it works

* All blocking camera operations (configure, start, capture, stop) run in a
  short lived helper isolate, so the calling isolate stays responsive. The
  native library is thread safe and a camera can be used from any isolate.
* Photos use a full resolution still configuration. If a preview is running,
  the camera switches mode for the capture and back afterwards.
* Videos use two streams: the main stream goes straight to the hardware
  encoder as a DMABUF (no copy), a second small stream is converted to RGBA
  with NEON for `frames()`.
* A USB webcam has one stream in YUYV or Motion JPEG. Every frame is
  converted to YUV420 in software (libjpeg-turbo and NEON) and then takes
  the same way; for the encoder it is written into a DMA heap buffer.
* `frames()` is driven by a `NativeCallable.listener`; the pixel data stays
  in native memory and is not copied on its way to Dart.

## 🔬 Limitations

* Video recording needs the H.264 hardware encoder of the Raspberry Pi 4 and
  earlier models (`CameraInfo.hasH264Encoder`); it is limited to 1920x1080.
  The Raspberry Pi 5 has no hardware encoder, so recording is not available
  there yet. Photos and the frame stream do not depend on it.
* A full resolution photo is not possible while recording.
* USB webcams: see [USB webcams](#usb-webcams). A webcam needs a stable
  5 V supply; on an under-powered Pi it drops off the USB bus.
* No audio, no EXIF data, no raw (DNG) capture.
* MP4 recordings are limited to about 13 hours.

## 📋 Tests

`dart test -x hardware` runs everywhere. The tests in `test/hardware` need a
Raspberry Pi with a camera:

```bash
dart test -t hardware --concurrency=1
```

`test/hardware/webcam_test.dart` runs against the first USB webcam and is
skipped without one.

`native/build/picam_cli` exercises the C ABI without Dart
(`picam_cli info | still | frames | video`, `--camera N` for another camera
than the first).

## License

BSD 3-Clause, see [LICENSE](LICENSE). The H.264 encoder code follows
`rpicam-apps` (BSD 2-Clause, Raspberry Pi Ltd).
