# flutter_pi_face_detection

Live face detection for [flutter-pi](https://github.com/ardera/flutter-pi):
the stream of the Raspberry Pi camera from dart_picam, with the faces found
by OpenCV marked on top. OpenCV is used through
[dartcv4](https://pub.dev/packages/dartcv4), its `dart:ffi` bindings.

The app shows the preview at 30 frames per second, a box, five landmarks
(eyes, nose, corners of the mouth) and the score for every face, and how
fast the detector runs. Detection can be switched off and its minimum score
changed.

With dart_picam 0.5.0 the demo tries a GPU texture for the live picture
and falls back to CPU preview automatically. OpenCV still analyses CPU
frames. Switching detection off stops CPU frame delivery during GPU preview.
Set `PICAM_TEXTURE_LOG=1` to check the selected path.

Measured on a Raspberry Pi 4 with a 640x480 stream: 30 detections per
second, 23 ms each, while the preview stays at 30 fps.

## 🏗️ Getting it running

Tested with a Raspberry Pi 4 Model B, Raspberry Pi OS based on Debian 13
(64-bit), an OV5647 camera, libcamera 0.8, Dart 3.14 on the Pi, and Flutter
3.50.2 with flutterpi_tool 0.14.0 on a Mac. Also tested on a Raspberry Pi 3
Model B+ with an IMX219 camera and an HDMI display, see the findings.

### 1. On the Raspberry Pi, once

```bash
# to build libpicam.so and libdartcv.so
sudo apt install -y cmake make g++ pkg-config curl libcamera-dev libjpeg-dev
# optional GPU preview and text fonts for Raspberry Pi OS Lite
sudo apt install -y libegl-dev libgles-dev libdrm-dev fontconfig fonts-dejavu-core
# what the flutter-pi binary of flutterpi_tool links to
sudo apt install -y libgstreamer1.0-0 libgstreamer-plugins-base1.0-0
```

A [Dart SDK](https://dart.dev/get-dart) 3.10 or newer has to be installed
too, in the `PATH`, in `/opt/dart-sdk` or in `~/dart-sdk`. It is only needed to build
`libdartcv.so`; the app itself brings its own Dart runtime.

About 400 MB of free disk space are needed.

### 2. On the development machine, once

```bash
flutter pub global activate flutterpi_tool
```

### 3. Build and deploy

With SSH key login to the Pi:

```bash
# in the root of dart_picam: copies the package and builds libpicam.so
tool/deploy.sh user@raspberry

# in this directory
./deploy.sh user@raspberry
```

For a Raspberry Pi 3 use `PICAM_CPU=pi3 ./deploy.sh user@raspberry`; the
default is `pi4`.

The first run takes about five minutes, because `libdartcv.so` is built on
the Pi; later runs take seconds.

### 4. Start

```bash
ssh user@raspberry
cd flutter_pi_face_detection
./flutter-pi --release .
```

Look into the camera.

## What `deploy.sh` does

Each step can be done by hand:

1. **Model.** `tool/fetch_model.sh` downloads the YuNet face detection
   model (230 KB, MIT license, from the
   [OpenCV Zoo](https://huggingface.co/opencv/face_detection_yunet) on
   Hugging Face)
   into `assets/`. It is an asset of the app and not part of this repository.
2. **App.** `flutter pub get`, then
   `flutterpi_tool build --arch=arm64 --cpu=pi4 --release` (or `pi3`). The
   bundle in `build/flutter-pi/pi4-64` is copied to the Pi with `rsync`.
3. **libpicam.so** is copied from `~/dart_picam/native/build` on the Pi into
   the bundle directory, where dart_picam looks for it.
4. **libdartcv.so** is built on the Pi by `tool/build_dartcv.sh` and copied
   into the bundle directory:

   ```bash
   ssh user@raspberry sh -s -- 2.3.3 < tool/build_dartcv.sh
   ssh user@raspberry "cp dartcv_build/libdartcv-2.3.3.so flutter_pi_face_detection/libdartcv.so"
   ```

5. **Native assets manifest.** dartcv4 does not open its library by file
   name; Dart looks it up in `NativeAssetsManifest.json` of the bundle. The
   build writes an empty one, so `deploy.sh` replaces it with:

   ```json
   {"format-version":[1,0,0],"native-assets":{"linux_arm64":{
     "package:dartcv4/dartcv.dart":["absolute","/home/user/flutter_pi_face_detection/libdartcv.so"]}}}
   ```

   The path is absolute: after moving the bundle directory, deploy again or
   edit the file.

## 🔬 Findings

### dartcv4 and flutter-pi

* **The build hook of dartcv4 cannot run on the development machine.**
  dartcv4 compiles its native library in a Dart build hook with CMake.
  flutterpi_tool does run that hook, but on the development machine and for
  the target `linux-arm64`. On a Mac CMake then uses Apple's compiler for a
  Linux target and stops in the configuration step (`find_package(Iconv)`
  fails). It would need a cross toolchain for aarch64 Linux.
* **So the hook is skipped and the library is built on the Pi.**
  `skip_build: true` in the `hooks` section of `pubspec.yaml` turns the hook
  off for the app. On the Pi the same hook runs natively without any setup;
  `tool/build_dartcv.sh` creates a minimal Dart project that depends on
  dartcv4 and runs it once.
* **Use the prebuilt OpenCV.** By default dartcv4 2.3.3 downloads the OpenCV
  4.13 sources and compiles them. That was not tried here; expect it to take
  much longer on a Raspberry Pi than the build with the prebuilt library.
  The author of dartcv4 publishes
  [prebuilt static OpenCV libraries](https://github.com/rainyl/opencv.full/releases),
  also for Linux arm64, and the option `opencv_dir` makes the hook use them.
  The newest one is OpenCV 4.12, the oldest version dartcv4 2.3 builds
  against. With it the whole script takes about four minutes on a
  Raspberry Pi 4, download included.
* **Only the needed modules.** `include_modules: [imgproc, imgcodecs,
  objdetect, dnn]` gives a `libdartcv.so` of 27 MB that depends on nothing
  but the C and C++ runtime libraries.
* **Same dartcv4 version on both sides.** The Dart code in the app and
  `libdartcv.so` have to come from the same dartcv4 version, so the version
  is pinned in `pubspec.yaml` and `deploy.sh` passes it to the build script.
* **The native assets manifest works in flutter-pi.** An `absolute` entry
  as shown above is all it takes; no `LD_LIBRARY_PATH` and no changes to
  flutter-pi.
* **`detectAsync` is not asynchronous.** The `...Async` functions of dartcv4
  do their work on the calling thread and only deliver the result through a
  callback. Called from the user interface, a detection blocks it for its
  whole duration. This app therefore runs the detector in its own isolate
  ([lib/face_detector.dart](lib/face_detector.dart)).
* **An image can be lent to another isolate by address.** A `cv.Mat` lives
  in native memory, so the detector isolate wraps the same image with
  `cv.Mat.fromPointer(Pointer.fromAddress(address), attach: false)` instead
  of receiving a copy. The sender keeps the image alive until the answer
  arrives.

### Camera frames and OpenCV

* **No copy of the camera frame.** `CameraFrame.pointer` of dart_picam is
  the address of the RGBA pixels:
  `cv.Mat.fromBuffer(height, width, cv.MatType.CV_8UC4, frame.pointer.cast())`.
  Such a `Mat` is only valid until the frame is released.
* **Downscale first.** Resizing the 640x480 frame to 320x240 and converting
  it to BGR takes about 1 ms and gives the detector an image of its own, so
  the frame can be released at once.

### Speed on a Raspberry Pi 4

| Detector | Image | Time per detection |
|---|---|---|
| YuNet (`FaceDetectorYN`) | 320x240 | 19 ms in a Dart program, 23 ms in this app |
| YuNet | 640x480 | 81 ms in a Dart program, 98 ms in this app |
| Haar cascade (`CascadeClassifier`) | 320x240 | 23 ms |

* At 320x240 the detector keeps up with the camera: 30 detections per
  second. At 640x480 it reaches 10 per second; the preview stays at 30 fps
  in both cases, because frames that arrive during a detection are simply
  not analysed.
* Detecting on every frame keeps three of the four cores busy. The app uses
  about 135 MB of memory, 15 MB more than the plain camera example, and
  that stays constant.
* YuNet was the better choice in these tests: in 600 frames of a room
  without people the Haar cascade reported three faces, YuNet none.
* **Raspberry Pi 3 Model B+:** a detection on 320x240 takes 92 ms, so the
  app reaches 10 detections per second there, with the preview at 28 to
  29 fps on a 1920x1080 display. Building `libdartcv.so` takes about five
  minutes.
* A wider detector image finds smaller, more distant faces. Start the app
  with `PICAM_DEMO_DETECT_WIDTH=640` to try it.

### What was not tested

The detector was checked with a photo (see the self test), on a Pi 4
without display and on a Pi 3 with an HDMI display. A live face the right
way up in front of the camera is still to be seen. YuNet does not find
faces that are upside down in the image.

## Self test without a display

```bash
cd flutter_pi_face_detection
curl -fsSL -o /tmp/face.jpg https://raw.githubusercontent.com/opencv/opencv/4.x/samples/data/lena.jpg
PICAM_DEMO_SELFTEST=/tmp/screen.png PICAM_DEMO_TEST_IMAGE=/tmp/face.jpg \
  ./flutter-pi --release --dummy-display --dummy-display-size "1280,720" .
```

The app runs for a few seconds, looks for faces in the given photo, saves
a screenshot of itself with the result drawn in, and exits:

```
SELFTEST: camera ov5647 2592x1944, OpenCV 4.12.0
SELFTEST: preview at 30.0 fps, 30.0 detections per second on 320x240, 23.3 ms each, 0 face(s) in view
SELFTEST: test image /tmp/face.jpg: 1 face(s) [Face(41%, 36%, 29% x 40%, score 0.91)]
SELFTEST: screenshot /tmp/screen.png 1280x720
SELFTEST: preview at 30.0 fps, 30.0 detections per second
SELFTEST: PASSED
```

## Troubleshooting

* **`error while loading shared libraries: libgstapp-1.0.so.0`**: the
  GStreamer packages of step 1 are missing.
* **`Couldn't resolve native function ... in 'package:dartcv4/dartcv.dart' :
  No asset with id 'package:dartcv4/dartcv.dart' found`**, shown by the app:
  `NativeAssetsManifest.json` in the bundle directory has no entry for
  dartcv4, or its path is wrong. `rsync` of a new build overwrites the file;
  run `deploy.sh` instead, or write it again.
* **`libpicam.so was not found`**: run `tool/deploy.sh` of dart_picam first,
  then `deploy.sh` here.
* **Everything is gone after a reboot**: on a Pi with a read-only root file
  system (overlay), files and packages installed later live in memory. Deploy
  again; `libdartcv.so` is rebuilt, which takes a few minutes.
* **No faces are found**: lower the minimum score, bring more light, or use
  a wider detector image for distant faces.

## Files

* [lib/main.dart](lib/main.dart): the page, statistics and self test
* [lib/camera_view.dart](lib/camera_view.dart): preview with the faces
  painted on top
* [lib/face_detector.dart](lib/face_detector.dart): the detector and its
  isolate
* [tool/build_dartcv.sh](tool/build_dartcv.sh): builds `libdartcv.so` on
  the Pi
* [tool/fetch_model.sh](tool/fetch_model.sh): downloads the model
* [deploy.sh](deploy.sh): everything above in one step
