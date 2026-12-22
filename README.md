# dart_picam

![Pet camera demo using dart_picam](https://raw.githubusercontent.com/pezi/dart_picam/main/images/pet_cam.webp)

[![pub package](https://img.shields.io/pub/v/dart_picam.svg)](https://pub.dev/packages/dart_picam)
[![Pub Points](https://img.shields.io/pub/points/dart_picam)](https://pub.dev/packages/dart_picam/score)
[![BSD License](https://img.shields.io/github/license/pezi/dart_picam)](https://opensource.org/license/bsd-3-clause)

Raspberry Pi camera for Dart: photos, videos, camera information and a live
frame stream, without a desktop and without Python. For the cameras on the
CSI connector and for USB webcams. Also supports the
[NanoPi NEO Air with an OV5640](#nanopi-neo-air-with-an-ov5640).

## 📖 Introduction

**dart_picam** talks to the camera through [libcamera](https://libcamera.org),
the same library `rpicam-apps` and the Python packages `picamera2` /
`picamzero` use. libcamera only has a C++ API, so the package brings a small
native library, `libpicam.so`, that wraps it in a plain C ABI and is called
with `dart:ffi`.

* **Photos** as JPEG at full sensor resolution, to a file or into memory
* **Videos** with hardware H.264 or software OpenH264, as `.mp4` or raw `.h264`
* **Camera information**: model, sensor size, sensor modes with their frame
  rates, supported controls
* **Live stream** as RGBA frames, ready for `ui.decodeImageFromPixels`, for
  example in a [flutter-pi](https://github.com/ardera/flutter-pi) app
* **Controls**: brightness, contrast, saturation, sharpness, exposure time,
  gain, white balance, zoom, flip, focus
* **USB webcams** through the same API, see [USB webcams](#usb-webcams)
* Runs without a desktop or in a [Flutter Linux window](#desktop---flutter-snap-version)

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

## 📷 camera_picam for existing Flutter camera apps

Already using Flutter’s [camera](https://pub.dev/packages/camera) plugin?
You can keep your `CameraController`, `CameraPreview`, photo and video code
when you move your app to [flutter-pi](https://github.com/ardera/flutter-pi).
Keep `camera` in your dependencies and add `camera_picam` to your project.

```bash
flutter pub add camera_picam
```

Flutter automatically registers [camera_picam](https://pub.dev/packages/camera_picam)
as the Linux implementation of `camera`. It uses `dart_picam` to access Pi
cameras and USB webcams. The official `camera` 0.12.2 example ran on a Pi 3
and a Pi 4 with its Dart sources unchanged.

![CameraController and CameraPreview use camera_picam on Linux, which calls dart_picam to reach libcamera.](https://raw.githubusercontent.com/pezi/camera_picam/main/images/camera-stack.svg)

Build `libpicam.so` on the Pi using the installation steps below. Build your
app with [flutterpi_tool](https://pub.dev/packages/flutterpi_tool), then copy
the app to the Pi and place `libpicam.so` next to the `flutter-pi` executable.
See the [example deployment script](https://github.com/pezi/camera_picam/blob/main/example/deploy.sh).

**Porting from a phone?** The preview is landscape and `startImageStream()`
delivers single-plane BGRA8888 frames, even if you request YUV420. Check the
[supported features and limitations](https://pub.dev/packages/camera_picam#what-works)
if your app processes frames, uses flash or selects a focus point.

**Playing back recordings?** flutter-pi supports `video_player` through
[its GStreamer adapter](https://pub.dev/packages/flutterpi_gstreamer_video_player).
Register the adapter before creating a player. See the
[Pi 4 playback setup](https://github.com/pezi/camera_picam#video-playback-on-flutter-pi)
for the GStreamer packages and H.264 pipeline used in the example.

## 🏗 Installation

For Raspberry Pi OS Bookworm or Trixie, run these steps on the Raspberry Pi.
For Armbian, see [NanoPi NEO Air](#nanopi-neo-air-with-an-ov5640).

**Use the latest libcamera available for your Raspberry Pi OS release.**
On a Zero 2 W running Trixie, libcamera 0.7.2 headers failed to compile
the native library. Updating to 0.8.0 resolved the problem. Check the
installed version with `pkg-config --modversion libcamera` after step 1.

**Upgrading to 0.5.0?** For GPU preview, install the optional graphics
packages in step 1 before rebuilding `libpicam.so` in step 3. Replace the
library in each app bundle to enable the preview improvements. The native
ABI remains at version 3. Flutter apps using the `camera` plugin need
[camera_picam](https://pub.dev/packages/camera_picam) 0.3.0 or later
for automatic GPU preview.

1. Install the build tools and the libcamera headers:

   ```bash
   sudo apt update
   sudo apt install -y cmake g++ pkg-config libcamera-dev libjpeg-dev
   ```

   Optional, each adds a feature to the library when it is built (a library
   built with them needs `libasound2`, `libopus0` or `libopenh264` on every
   device it is copied to):

   ```bash
   # GPU preview on flutter-pi (runtime libraries libegl1 and libgles2)
   sudo apt install -y libegl-dev libgles-dev libdrm-dev
   # videos with sound
   sudo apt install -y libasound2-dev libopus-dev
   # video recording without the hardware encoder (Raspberry Pi 5)
   sudo apt install -y libopenh264-dev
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
`libpicam.so` needs a compatible libcamera ABI and CPU architecture.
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

### Picam Studio — browser camera controls

[Picam Studio](example/camera_web.dart) is a Dart CLI server. Select a camera
from the live device list, adjust its controls and preview at 640×480 or
1280×720. Capture JPEGs or record silent MP4 video with pause and resume.
Open a capture in the gallery to review it or download the original file.

After building `libpicam.so` as described above, run from the repository root
on the camera host. Video requires a hardware H.264 encoder or a build with
OpenH264.

```sh
sudo apt install libturbojpeg0
dart pub get
dart run example/camera_web.dart
```

Open `http://<device-ip>:8080/` using one of the IPv4 addresses printed at
startup. **Use a trusted LAN only.** There is no login. Anyone who can reach
the server can see the live picture, control the shared camera and download
captures. Recordings stop after five minutes, including time spent paused.
Files stay in `$HOME/picam_web` until you remove them. Set `PICAM_WEB_DIR` to
choose another directory.

On the NanoPi NEO Air with an OV5640 and libcamera's simple pipeline,
install `v4l-utils` for direct sensor controls. Find the OV5640 subdevice
with `media-ctl -p -d /dev/media1` (device numbers vary). For example, if
the sensor is `/dev/v4l-subdev1`, start the server with

```sh
PICAM_WEB_SENSOR=/dev/v4l-subdev1 dart run example/camera_web.dart
```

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

### Pause, resume and take snapshots

```dart
await camera.startRecording('clip.mp4', size: Resolution.hd);
// Once camera.recordingHasFrames is true, the clip has video to save.
await Future<void>.delayed(const Duration(seconds: 3));
await camera.takePhoto('snapshot.jpg');
await camera.pauseRecording();
// The live preview continues. A snapshot here captures the current scene.
await Future<void>.delayed(const Duration(seconds: 2));
await camera.resumeRecording();
await Future<void>.delayed(const Duration(seconds: 3));
final stats = await camera.stopRecording();
```

Video and audio omit paused time. `isRecording` stays true while
`isRecordingPaused` is true. You can stop while paused. A recording
needs at least one encoded frame to finish, so check `recordingHasFrames`
before pausing a very short clip. The timer in `recordVideo()` includes
paused time.

During recording, `takePhoto()` and `capturePhoto()` use the actual video
resolution. Omit `size` to accept it. Requesting another size fails with
`PicamErrorCode.busy` and leaves the recording running.

### Hardware and software encoder

The Raspberry Pi 4 and earlier models encode H.264 in hardware, with almost
no processor load. The Raspberry Pi 5 has no such encoder; there dart_picam
encodes in software with [OpenH264](https://www.openh264.org) (BSD
licence), if `libopenh264-dev` was installed when `libpicam.so` was built.
The right one is chosen automatically:

```dart
print(camera.info.hasH264Encoder); // true when recording is possible
final stats = await camera.recordVideo('video.mp4');
print(stats.encoder); // VideoEncoder.hardware or VideoEncoder.software

// force the software encoder
await camera.startRecording('video.mp4',
    options: const VideoOptions(encoder: VideoEncoder.software));
```

A video with more picture area than 1920x1080 (for example 1920x1440) is
encoded in software as well, because the hardware encoder cannot take it.

The software encoder produces the baseline profile and uses up to four
processor cores. Frames it cannot keep up with are dropped and counted in
`RecordingStats.dropped`. Measured on a Raspberry Pi 4 (slower than a Pi 5)
with a Pi camera at 30 fps:

| Size | Frames per second | Processor load |
|---|---|---|
| 640x480 | 30 | 0.5 cores |
| 1280x720 | 30 | 1.2 cores |
| 1920x1080 | 28 (5 % of the frames dropped) | 2.6 cores |

It has not been run on a Raspberry Pi 5 yet.

### Videos with sound

An MP4 recording can carry the sound of a microphone, encoded as Opus:

```dart
// a USB webcam: its built-in microphone
await camera.recordVideo('talk.mp4',
    duration: const Duration(seconds: 10),
    options: const VideoOptions(audio: AudioOptions()));

// a Pi camera, or another microphone: name it
final mic = Picam.microphones.first;
await camera.startRecording('talk.mp4',
    options: VideoOptions(audio: AudioOptions(device: mic.device)));
```

`Picam.microphones` lists the ALSA capture devices, and
`CameraInfo.microphone` is the one built into a webcam (`null` for the Pi
cameras, which have none). Sound and picture are kept in step by their time
stamps; `RecordingStats.audioGaps` counts how often sound was lost.

* Sound needs the packages `libasound2-dev` and `libopus-dev` when
  `libpicam.so` is built (see [Installation](#-installation)). Without them
  the library is built without sound and these calls throw `unsupported`.
* Opus in MP4 plays in VLC, mpv, ffmpeg, Chrome and Firefox, but not in
  QuickTime Player or Safari. `ffmpeg -i talk.mp4 -c:v copy -c:a aac
  talk_aac.mp4` converts the sound for those.
* A raw `.h264` stream has no sound.
* `AudioOptions(stereo: true)` records two channels. It needs a stereo
  microphone (webcam microphones are mono, their sound would be the same on
  both sides) and has not been tested yet.
* Some webcams pause their picture when the microphone is switched on; see
  "Start of a recording" under [USB webcams](#usb-webcams).
* A microphone that another program is recording from cannot be used; the
  recording then fails at once. If the microphone is lost during a
  recording, the video goes on without sound: `PiCamera.errors` reports
  `PicamErrorCode.audio` and `RecordingStats.audioDuration` is shorter than
  the video.
* With two webcams of the same model, `CameraInfo.microphone` is matched by
  the USB port. On different USB controllers with the same port number both
  may get the same microphone; name the device in `AudioOptions` then.
* Whether sound and picture match when played has been checked by their
  time stamps, not yet by eye and ear.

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

On cameras with autofocus windows, such as Camera Module 3, select a point
in the displayed image. Coordinates run from 0 to 1 from the top left.
The focus region follows zoom, crop and flips.

```dart
if (camera.info.supportsFocusPoint) {
  camera.autofocusMode = AutofocusMode.continuous;
  camera.setFocusPoint(0.75, 0.25);
  // Later, restore automatic region selection.
  camera.resetFocusPoint();
}
```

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

For HD and larger previews, a persistent helper converts the second half
of the frame in parallel on multicore systems. This reduces latency at the
cost of more aggregate CPU time. For a fixed smaller display, request a
smaller preview directly. USB previews have fast paths for exact 2× and
3× reductions after centre cropping.

For a display that sometimes falls behind, set `camera.adaptivePreview = true`
before listening. Rebuild the native library first. This option is off by
default. For previews at least 1280×720 with both dimensions divisible by
four, four or more deliveries with skipped frames in a window of 15 halve
both output dimensions. Two clean windows restore full size. Read
`frame.width` and `frame.height` on every frame. The camera keeps running
at its configured resolution and recordings keep their original size.

More in the [example](example) directory: `camera_info.dart`,
`take_photo.dart`, `record_video.dart`, `frame_stream.dart`, `timelapse.dart`.

### Adafruit Zero Spy Camera on Raspberry Pi Zero 2 W

The fixed-focus OV5647 CSI camera captured 2592×1944 JPEGs on a Zero 2 W
running 64-bit Raspberry Pi OS Trixie with libcamera 0.8.0. A full-size
photo took 1.44 seconds.

| Resolution | Native RGBA preview | Hardware H.264 recording with a 640×360 preview |
|---|---:|---:|
| 1280×720 | 30 fps | 30 fps |
| 1920×1080 | 15.4 fps | 30 fps |

Leave the encoder on `VideoEncoder.auto` to use the Zero 2 W hardware
encoder. It dropped no frames in either 10-second test. At 720p, software
OpenH264 delivered about 21 fps when asked for 30 fps. At 15 fps it kept up.

### Camera Module 2 on Raspberry Pi 3 Model B+

Measured with the IMX219, `dart_picam` 0.5.1 and 64-bit Raspberry Pi OS
Trixie, without undervoltage.

| Resolution | Native RGBA preview | Hardware H.264 recording with a 640×360 preview |
|---|---:|---:|
| 1280×720 | 30 fps | 30 fps |
| 1920×1080 | 30 fps | 30 fps |

Each preview ran for 200 frames, three times, and skipped none. The encoder
dropped no frames in either 10-second test. A Flutter app that also processes
every RGBA frame in Dart is slower, see the
[measurements of camera_picam](https://github.com/pezi/camera_picam#on-a-raspberry-pi-3-model-b).

**Check the power supply and its cable if the Pi is slow.** With a poor cable
this board ran at 600 MHz instead of 1400 MHz, and the frame rate of
`camera_picam` image streams at 720p and 1080p fell by about half.
`vcgencmd get_throttled` prints `0x0` when all is well. A last digit of 1 or 5
means undervoltage now. `0x80008` is only the temperature limit of 60 °C,
where the Pi 3 B+ slows down to 1200 MHz.

### NanoPi NEO Air with an OV5640

The NanoPi NEO Air supports Dart streaming, JPEG photos and software H.264
recording with the FriendlyARM OV5640 on its parallel DVP connector. This
is a different camera from the FriendlyARM USB webcam below. The test board
ran 32-bit Armbian (Ubuntu 26.04, kernel 6.18.70) on an Allwinner H3 with
512 MB RAM, Dart 3.14.5 for Linux ARM and libcamera 0.8.0.

1. Check that the kernel exposes the OV5640 and `sun6i-csi` capture device.
   Use `media-ctl` from `v4l-utils` to inspect the media graph, for example
   `media-ctl -p -d /dev/media1`.
   On the test board `/dev/video1` was the camera and `/dev/video0` was
   the Cedrus codec. Give the app user access to the video and media nodes.
2. Use **libcamera 0.8.0** with the `simple` pipeline. The Ubuntu 26.04
   package on this board supplied 0.7.0 headers, which did not compile
   with dart_picam 0.5.1. If building [libcamera from source](https://libcamera.org/getting-started.html),
   select `-Dpipelines=simple` at Meson setup. Check that
   `pkg-config --modversion libcamera` finds the intended headers and
   that the runtime loader can find the matching libraries.
3. Install CMake, a C++20 compiler, pkg-config, `libjpeg-dev` and
   `libopenh264-dev`. Build from the dart_picam repository root with one
   job on this low-memory board, then check the camera and live stream.

   ```bash
   cmake -S native -B native/build -DCMAKE_BUILD_TYPE=Release -DPICAM_OPENH264=ON
   cmake --build native/build -j1
   native/build/picam_cli info
   native/build/picam_cli frames --size 640x480 --count 61
   ```

   With the Linux ARM Dart SDK, run `dart pub get` and
   `dart run example/frame_stream.dart 61 640 480` from the same directory.

**ARMv7 NEON.** On native 32-bit ARM Linux builds, CMake checks the CPU
and compiler before adding `-mfpu=neon` to the pixel conversion files.
When cross-compiling for the H3, pass `-DPICAM_ARM_NEON=ON` or enable NEON
in the target toolchain. The default `AUTO` skips the CPU probe in cross
builds. `OFF` prevents CMake from adding the flag. Existing toolchain
flags and AArch64 builds are unaffected. A NEON build requires a NEON CPU.

| Native RGBA preview | Scalar | NEON |
|---|---:|---:|
| 640×480 | 4.9 fps | 30.1 fps |
| 1280×720 | 3.1 fps | 30.4 fps |

These are 61-frame runs with libcamera 0.8.0 and Cortex-A7 release builds.
The native CMake build with automatic NEON detection matched both NEON
results. The Dart example received 61 frames at 640×480 and 30.0 fps
with one reported drop. JPEGs at 640×480 and
1280×720 decoded successfully. The 640×480 OpenH264 MP4 contained 81
decodable frames in 2.73 seconds, about 29.6 fps despite a 15 fps request.
Check the actual frame rate if timing matters.

**Limits.** Full-resolution 2592×1944 capture timed out with the earlier
0.7 test build and remains unverified on 0.8. The tests covered the Dart
API and native CLI. Flutter display support was not tested on this board.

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
  have no effect or are rejected as unsupported. For video and preview
  above 640×480, `dart_picam` prefers Motion JPEG when available. Webcams
  that only offer YUYV can run more slowly at larger sizes.
  Many webcams lower the rate in dim light. If the webcam exposes
  `exposure_dynamic_framerate`, you can disable it with
  `v4l2-ctl -d /dev/videoN -c exposure_dynamic_framerate=0`.
* **Start of a recording.** Some webcams (e.g. the Logitech C270) pause
  their picture for one to three seconds right after they were started, or
  when their microphone is switched on. The recording begins when the
  picture is flowing again, so a video can be that much shorter than the
  time between `startRecording()` and `stopRecording()`. Listening to
  `frames` before recording keeps the camera running and avoids most of it.
* **Controls.** Usually brightness, contrast, saturation and exposure
  time; see `CameraInfo.controls`. The others throw `unsupported`. A webcam
  keeps a setting when the program ends, until it is set again or the
  camera is unplugged: a webcam left at `saturation = 0` is black and
  white for the next program too.
* **No sensor modes, zoom, crop or exposure report.** `metadata` holds
  little more than the time of the frame.

The example apps open the webcam with `PICAM_DEMO_CAMERA=1`.

#### Camera comparison on Raspberry Pi 4

These are observed preview rates from separate runs with different lighting.
The Camera Module 2 is included as a CSI reference. The LifeCam, C270 and
Trust recorded 720p video with sound from their built-in microphones.

| Camera | Largest photo tested | 720p preview | Notes |
|---|---|---|---|
| Camera Module 2 (IMX219) | 3280×2464 | 30 fps | Needs a separate microphone for sound |
| Microsoft LifeCam HD-3000 | 1280×800 | 7–30 fps | Slowed to 7 fps in dim light |
| Logitech C270 | 1280×960 | 15–30 fps | Can pause for about 2 s at startup |
| Trust 17676 (`145f:019f`) | 1920×1080 | 7.5 fps | Also recorded 1080p with sound at 7.5 fps |
| FriendlyARM / Alcor Micro (`058f:5608`) | 1600×1200 | 10 fps | YUYV only, no microphone |

The **FriendlyARM** webcam appears as `USB 2.0 Camera`. It delivered about
15 fps at 640×480 despite advertising 30 fps. Direct V4L2 capture gave the
same result. The Pi 4 hardware encoder recorded 1280×720 at 10 fps and
1600×1200 at 4.6 fps with no dropped frames in two 12-second clips.

The **Trust 17676** advertises 30 fps over Motion JPEG. At 720p, requesting
30 fps directly through V4L2 yielded the same 7.5 fps as `dart_picam`.
In two 12-second recordings at 720p and 1080p, the encoder dropped no frames and
there were no audio gaps. Audio and video track lengths differed by at most
8 ms. The webcam had continuous autofocus enabled, but libcamera exposed
no focus controls. The first preview frame occasionally showed very little
colour variation, so sample several frames when checking image quality.

**Preview size during recording.** Neither the FriendlyARM nor the Trust
has a native 640×360 mode. Asking for `frames(size: const Resolution(640, 360))`
alone gives 352×288. When you start a 720p recording with that listener
still active, `dart_picam` scales the video to deliver a 640×360 preview.
To get 640×360 from the first frame, configure both sizes before listening.

```dart
await camera.configure(const CameraConfig.video(
  size: Resolution.hd,
  previewSize: Resolution(640, 360),
));
await camera.start();
```

The LifeCam and C270 also passed the Pi 4 example app self-tests except
for unsupported camera controls (exposure report, colour gains and zoom)
and the C270 time-lapse timing check (2.6 s per photo). The C270 was also
tested without sound on a Raspberry Pi 3.

## 🍓 flutter-pi

[Deutsch · Alle 33 Kamera-Apps im Überblick](https://github.com/pezi/dart_picam/blob/main/example/README.de.md)

[example/flutter_pi_camera](example/flutter_pi_camera) is a Flutter app with
a live preview, photo and record buttons. Its [PicamPreview widget](example/flutter_pi_camera/lib/picam_preview.dart)
uses a Flutter texture when available and falls back to decoding RGBA frames.

```dart
PicamPreview(camera: camera, size: Resolution.vga)
```

#### GPU preview on flutter-pi

See the [CPU and GPU preview diagrams](#appendix-cpu-and-gpu-preview-on-flutter-pi)
for how frames reach the screen.

The demos use GPU textures for live camera views when available. Apps
such as face detection and the code reader also request CPU frames for
analysis. When an effect changes the actual pixels, the
[shared preview widget](example/picam_demo_kit/README.md#gpu-and-cpu-previews)
shows the processed image. For example, the plant monitor switches from
a texture to a CPU image when you turn on leaf highlighting.

Rebuild the library with the optional graphics headers in step 1. CMake
detects EGL, GLES2 and libdrm. Use `-DPICAM_TEXTURE=OFF` for a CPU-only build.
The bridge uses the private OpenGL texture ABI of flutter-pi. Set
`PICAM_TEXTURE_LOG=1` to log texture allocations, the first submission,
shader diagnostics and GPU fallback reasons. Set
`PICAM_DISABLE_TEXTURE=1` to force the CPU path if an embedder is incompatible.

For a custom widget, listen to `frames()`, release the first frame and call
`camera.tryCreatePreviewTexture()` once. Display a non-null id with
`Texture(textureId: id)`. Keep the subscription alive. If attachment fails,
or delivery resumes with `camera.previewTextureId == null`, display the
RGBA frames instead. Release every received frame, including any queued
before attachment. Detach with `camera.detachPreviewTexture()` after a
failed submission or when removing the widget. Disposing the camera also
releases the texture. The demo retries on incoming frames after 2, 4 and
8 seconds and starts a fresh retry budget when the configuration changes.

* By default the texture replaces CPU frame delivery. For analysis call
  `camera.setTextureMode(deliverFrames: true)`. The `paused` flag freezes
  the texture independently of recording and analysis.
* EGL imports the YUV planes from a DMA-BUF. A shader writes a separate
  GPU-owned RGBA texture. The camera buffer returns to the producer once
  GPU sampling completes. Flutter releases its output texture separately.
  The pool reuses up to four outputs. When all four are in use, the next
  preview update is skipped so Flutter can finish displaying earlier frames.
* USB capture still decodes MJPEG or converts YUYV on the CPU. USB previews
  requiring a separate software-scaled buffer fall back to RGBA. Adaptive
  sizing applies only to CPU frames. The texture keeps the configured size.
* `previewTextureFrames` counts submissions to flutter-pi. Display refresh
  and compositor drops can affect the actual number shown.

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
| [flutter_pi_code_reader](example/flutter_pi_code_reader) | reads QR codes and barcodes and says what they hold, in pure Dart with zxing_lib |
| [flutter_pi_microscope](example/flutter_pi_microscope) | Inspect details with 1–8× digital zoom, freeze, calibrated measurements and numbered pins |
| [flutter_pi_magnifier](example/flutter_pi_magnifier) | Enlarge text with contrast, inversion and a movable reading guide |
| [flutter_pi_negative_scanner](example/flutter_pi_negative_scanner) | Convert film negatives into full-resolution positive JPEGs with colour and exposure controls |
| [flutter_pi_parcel_measure](example/flutter_pi_parcel_measure) | Measure the length and width of a flat parcel on a calibrated surface using OpenCV |
| [flutter_pi_colour_inspector](example/flutter_pi_colour_inspector) | Sample RGB, HEX and HSV at a touch and see the colour name and complement |

### Local vision and monitoring

| Example | What it does |
|---|---|
| [flutter_pi_object_detection](example/flutter_pi_object_detection) | Detect everyday objects locally with labelled boxes and confidence scores |
| [flutter_pi_pet_monitor](example/flutter_pi_pet_monitor) | Watch for cats and dogs and keep a local activity timeline |
| [flutter_pi_exercise_coach](example/flutter_pi_exercise_coach) | Estimate body pose and count squats or curls with a live skeleton overlay |
| [flutter_pi_plant_monitor](example/flutter_pi_plant_monitor) | Log projected leaf area, growth and leaf colour over time |
| [flutter_pi_gauge_reader](example/flutter_pi_gauge_reader) | Calibrate a dial by touch, track its needle and plot readings over time |
| [flutter_pi_quality_inspection](example/flutter_pi_quality_inspection) | Highlight missing or misplaced components against a stored reference |

### Creative cameras and motion

| Example | What it does |
|---|---|
| [flutter_pi_light_painting](example/flutter_pi_light_painting) | Paint with moving light and see the accumulated photograph live |
| [flutter_pi_delayed_mirror](example/flutter_pi_delayed_mirror) | Replay a mirrored live view with a selectable delay of 1, 3, 5 or 7 seconds |
| [flutter_pi_retro_camera](example/flutter_pi_retro_camera) | Apply four live palettes with adjustable pixel size and save a PNG |
| [flutter_pi_kaleidoscope](example/flutter_pi_kaleidoscope) | Create mirrored live patterns with a movable source point and rotation |
| [flutter_pi_green_screen](example/flutter_pi_green_screen) | Replace a green or blue screen with a photo or virtual scene |
| [flutter_pi_photo_finish](example/flutter_pi_photo_finish) | Build a finish-line strip from timestamped columns of successive frames |
| [flutter_pi_air_drawing](example/flutter_pi_air_drawing) | Draw over live video by moving a coloured marker |
| [flutter_pi_star_trails](example/flutter_pi_star_trails) | Stack bright night-sky pixels with shutter, gain and duration controls |

### Network cameras and sensors

| Example | What it does |
|---|---|
| [flutter_pi_ip_camera](example/flutter_pi_ip_camera) | Stream MJPEG directly from Dart with an authenticated browser control panel |
| [flutter_pi_video_doorbell](example/flutter_pi_video_doorbell) | Ring via GPIO or touch, browse visitor photos and optionally send a webhook |
| [flutter_pi_printer_monitor](example/flutter_pi_printer_monitor) | Watch a 3D print remotely, save progress photos and export an AVI time-lapse |
| [flutter_pi_weather_camera](example/flutter_pi_weather_camera) | Overlay live BME680 readings and 24-hour weather trends on outdoor photos |

They share [picam_demo_kit](example/picam_demo_kit).

## Desktop - Flutter Snap version

The [camera demo](example/flutter_pi_camera) also runs in a regular Linux
window. On a Raspberry Pi 4 with an IMX219, **all three preview modes held
30 fps**, including during video recording. The flutter-pi GPU preview used
the least CPU. Choose the desktop build when you want to use the camera
alongside other applications.

### Performance comparison

These are release builds of the same camera demo on 64-bit Raspberry Pi OS
Trixie with a physical 1920 × 1080 HDMI display at 60 Hz. The camera supplied
640 × 480 frames. The desktop build used Flutter 3.50.4 from the stable Snap
channel, Dart 3.14.4 and Wayland (labwc).

| Camera demo | App surface | Live preview | App CPU | Resident memory |
|---|---|---:|---:|---:|
| flutter-pi, DMA-BUF texture | 1920 × 1080 | 30.0 fps | 19.0% | 122 MiB |
| flutter-pi, CPU RGBA (`PICAM_DISABLE_TEXTURE=1`) | 1920 × 1080 | 30.0 fps | 49.9% | 118 MiB |
| Flutter Desktop, CPU RGBA | 1280 × 720 | 30.0 fps | 66.7% | 159 MiB |

CPU and memory are medians of three consecutive 10-second preview samples
after an 8-second warm-up. CPU is process time from `/proc`, with 100% equal
to one core. Memory is process RSS. Both exclude the desktop compositor
and other processes. The window sizes and rendering backends differ, so
these figures describe the tested setups. The two flutter-pi rows isolate
the effect of changing the preview path.

On Desktop, Impeller renders the UI with OpenGL ES. The camera widget
uses its existing RGBA fallback because the DMA-BUF bridge requires
flutter-pi's texture API. The FPS counter measures submitted textures or
decoded images. In separate self-tests, each build saved a full-resolution
JPEG and recorded an 89-frame MP4 over three seconds. GStreamer decoded
all three videos. The preview measured 30.0 fps before, during and after
recording in all three runs.

### Desktop demo tests

All 33 demos ran on HDMI. **31 passed on the first run, 32 passed after
one retry.** A shared Linux release runner launched each demo's original
Dart entry point in a separate process with its assets and native libraries.
The tests used the real camera and simulated taps. The performance table
above uses standalone camera builds.

* **Photobooth** passed unchanged on retry. The first idle-reset test
  could not find the Send button after taking a photo.
* **Weather Camera** opened the preview, but the BME680 read failed on
  I²C. Sensor readings and weather overlays remain unverified.
* **Delayed Mirror** measured 1,000 ms and 3,000 ms at the two tested
  settings. **Time-lapse** played its exported film at 12 fps without
  dropping a frame.
* **Face Detection** ran 17.7 inferences/s with 320 × 240 input and
  no face in view. **Code Reader** scanned 1280 × 960 frames 4.5 times/s
  with a 17 fps preview. These are sample processing rates from the
  self-tests. Recognition accuracy was outside the scope of these tests.
* **IP Camera** and **Printer Monitor** tested authentication and MJPEG
  over loopback. **Video Doorbell** read GPIO 17 and used a simulated ring
  and a local webhook. No external notification service was tested.

## ⏱️ How it works

* All blocking camera operations (configure, start, capture, stop) run in a
  short lived helper isolate, so the calling isolate stays responsive. The
  native library is thread safe and a camera can be used from any isolate.
* Photos normally use a still configuration. During recording, the camera
  encodes a live video frame as JPEG without switching modes.
* On a Pi camera with hardware encoding, the main stream goes straight
  to the encoder as a DMA-BUF without copying. A second small stream feeds
  the GPU texture or is converted to RGBA with NEON for `frames()`.
* A USB webcam has one stream in YUYV or Motion JPEG. Every frame is
  converted to YUV420 in software (libjpeg-turbo and NEON) and then takes
  the same way; for the encoder it is written into a DMA heap buffer.
* `frames()` is driven by a `NativeCallable.listener`; the pixel data stays
  in native memory and is not copied on its way to Dart.

## 🔬 Limitations

* Video recording needs an H.264 encoder (`CameraInfo.hasH264Encoder`): the
  hardware encoder of the Raspberry Pi 4 and earlier models, limited to
  1920x1080, or the software encoder, see
  [Hardware and software encoder](#hardware-and-software-encoder). Photos
  and the frame stream do not depend on it.
* Tested boards include the Raspberry Pi 3, 4 and Zero 2 W and the
  NanoPi NEO Air. The Raspberry Pi 5 is untested.
* Snapshots during recording are limited to the video resolution.
* `greyscale` (`saturation = 0`) is not perfectly grey with a Pi camera on
  a Raspberry Pi 3 or 4: the image processor delivers both colour planes
  as 127 instead of 128, which leaves green 3 of 255 above red and blue in
  the frames.
* USB webcams: see [USB webcams](#usb-webcams). A webcam needs a stable
  5 V supply; on an under-powered Pi it drops off the USB bus.
* Sound is Opus only, see [Videos with sound](#videos-with-sound).
* No EXIF data, no raw (DNG) capture.
* MP4 recordings are limited to about 13 hours.

## 📋 Tests

On a Pi with the graphics development packages installed, run
`native/tools/test_preview.sh` to build both CPU-only and GPU-enabled
libraries and run CTest in each build. Set `JOBS=1` on low-memory boards.
The native pixel, recording control and raw file tests need no camera.
Testing EGL import and texture display also requires running the
[flutter-pi camera demo](example/flutter_pi_camera/README.md).

`dart test -x hardware` runs everywhere. The tests in `test/hardware` need a
Raspberry Pi with a camera:

```bash
dart test -t hardware --concurrency=1
```

`test/hardware/webcam_test.dart` runs against the first USB webcam and is
skipped without one.

`test/hardware/recording_controls_test.dart` checks each attached camera
for pause and resume, snapshots, audio timing when a microphone is available
and focus point support.

`native/build/picam_cli` exercises the C ABI without Dart
(`picam_cli info | still | frames | video | mics`, `--camera N` for another
camera than the first, `video --audio` for sound, `video --encoder soft` for
the software encoder).

## License

BSD 3-Clause, see [LICENSE](LICENSE). The H.264 encoder code follows
`rpicam-apps` (BSD 2-Clause, Raspberry Pi Ltd).

## Appendix: CPU and GPU preview on flutter-pi

The [camera demo](example/flutter_pi_camera/lib/picam_preview.dart) supports
two ways to display the same live preview. The main difference is where
YUV420 becomes RGBA and whether each frame passes through Dart.

### CPU preview

```text
Camera → YUV420 buffer
             ↓
         CPU conversion (NEON when available)
             ↓
         RGBA pixels → Dart CameraFrame
                            ↓
                       ui.decodeImageFromPixels
                            ↓
                       ui.Image → Flutter RawImage
```

The demo keeps the RGBA buffer until Flutter has copied the pixels. If
another frame arrives while decoding is in progress, the demo releases it
immediately to keep the preview responsive.

### GPU preview

```text
Camera → YUV420 DMA-BUF → EGLImage
                             ↓
                         GPU conversion (OpenGL ES)
                             ↓
                         RGBA texture → flutter-pi → Flutter Texture
```

EGL imports the camera buffer directly. The GPU reads the YUV planes and
writes a separate RGBA texture. Once the GPU finishes reading, the camera
can reuse its buffer while Flutter still displays the texture. Dart only
needs the texture ID for display, so it skips per-frame pixel delivery.

### How the demo chooses a path

The demo starts with `camera.frames()` and tries to attach a texture on the
first frame. It keeps the subscription open so it can display CPU frames
if texture creation or GPU submission fails. USB webcams first need CPU
decoding or conversion to YUV420. If the result requires a separate
software scaling step, the demo uses the CPU preview.

Apps that also need pixels for image analysis can enable
`camera.setTextureMode(deliverFrames: true)`. This keeps the GPU preview
and also runs the CPU conversion for the Dart frame stream.
