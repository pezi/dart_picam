# picam_demo_kit

What the newer flutter-pi example apps of dart_picam have in common, as a
small package they use by path. It is not published and not an example
itself.

| | |
|---|---|
| `DemoApp` | opens the camera (turned by 180° with `PICAM_DEMO_ROTATE=180`) and shows the page of the app, or why the camera could not be opened |
| `LivePicture`, `LiveView` | Flutter texture preview, CPU fallback, optional frame processing and snapshots |
| `InspectionPage`, `InspectionState` | camera view with zoom, panning, frozen frames, touch coordinates and overlays |
| `StudioState`, `TrailState` | render RGBA effects, stack light trails and save PNGs with annotations |
| `VisionState`, `ModelInput` | local TensorFlow Lite worker, square input mapping and timed inference |
| `CameraServer`, `WebCameraState` | authenticated HTTP panel and shared MJPEG encoder in `package:picam_demo_kit/camera_web.dart` |
| `FramePlayer` | plays JPEG files as a film and leaves frames out when the device is too slow |
| `MjpegAviWriter`, `exportAvi`, `readAviHeader`, `jpegSize` | writes JPEG images as a Motion JPEG video in an AVI file, in pure Dart |
| `DemoButton`, `DemoChoice`, `DemoPanel`, `DemoText`, `DemoColors`, `unitOf` | the look of the apps; sizes are in units of 1/720 of the screen height |
| `SelfTest` | lets an app use itself: touch events at the places of its widgets through Flutter's hit test, checks with a log line each, screenshots, exit code. The taps can also come from a touch screen, see below |
| `demoEnv`, `demoInt`, `demoDirectory`, … | the `PICAM_DEMO_…` settings |
| `tool/deploy_app.sh` | builds an app with flutterpi_tool and copies it to the Pi, with `libpicam.so` and, if needed, `libdartcv.so` |
| `tool/virtual_touch.py` | a touch screen without hardware for the self tests, see below |

Used by [flutter_pi_camera_controls](../flutter_pi_camera_controls),
[flutter_pi_timelapse](../flutter_pi_timelapse),
[flutter_pi_stop_motion](../flutter_pi_stop_motion),
[flutter_pi_motion_camera](../flutter_pi_motion_camera),
[flutter_pi_scanner](../flutter_pi_scanner) and
[flutter_pi_code_reader](../flutter_pi_code_reader),
[flutter_pi_photobooth](../flutter_pi_photobooth) and
[flutter_pi_slideshow](../flutter_pi_slideshow).

## GPU and CPU previews

For GPU preview, install `libegl-dev libgles-dev libdrm-dev` on the Pi,
rebuild `libpicam.so` from dart_picam 0.5.0 or later and copy it into
the app bundle. Minimal Raspberry Pi OS installations may also need
`fontconfig fonts-dejavu-core` for text. Run with `PICAM_TEXTURE_LOG=1`
to check texture submissions or `PICAM_DISABLE_TEXTURE=1` to test CPU fallback.

* `LiveView` displays the camera texture with the requested crop, mirroring,
  colour filter and overlays. If attachment or import fails, it displays
  RGBA frames and retries after 2, 4 and 8 seconds.
* `LivePicture.onFrame` requests CPU pixels for analysis or streaming.
  Leave it unset for display-only previews. `snapshot()` requests a frame
  on demand for freezing or saving. The caller disposes the returned image.
* A `render` callback can return `frame.pixels` unchanged for live preview.
  Return a separate RGBA buffer for edited pixels. The kit displays those
  pixels through Flutter's image decoder until live preview resumes.
  This preserves effects such as delayed playback, masks and light trails.
* The GPU frame rate counts texture submissions. It does not measure screen
  refresh or the speed of CPU analysis.

The inspection tools are
[flutter_pi_microscope](../flutter_pi_microscope),
[flutter_pi_magnifier](../flutter_pi_magnifier),
[flutter_pi_negative_scanner](../flutter_pi_negative_scanner),
[flutter_pi_parcel_measure](../flutter_pi_parcel_measure) and
[flutter_pi_colour_inspector](../flutter_pi_colour_inspector).

The [IP camera](../flutter_pi_ip_camera) and [printer monitor](../flutter_pi_printer_monitor)
share the web panel and one worker isolate per app. Each viewer requests the
next JPEG when ready. With no viewers or pending snapshots the encoder stays idle.
The [video doorbell](../flutter_pi_video_doorbell) and
[weather camera](../flutter_pi_weather_camera) use dart_periphery for GPIO and I²C.

`flutter test` checks the AVI writer, pixel sampling and limits on panning.
A film written by the AVI writer on a Raspberry Pi was also read by
ffprobe and decoded by ffmpeg without errors.

## Self tests with taps from a touch screen

A self test sends its touch events to Flutter directly. That shows that
the buttons react at their places, but not that the events of a touch
screen arrive there.

With `PICAM_DEMO_SELFTEST_TOUCH=20` a self test leaves its taps to the
touch screen: it prints where to tap and waits up to 20 seconds for each.
`tool/virtual_touch.py` is a touch screen for that. It creates a
multi-touch device with the kernel (uinput), follows the log of the app and
taps at these places. Its events take the way of a finger: through
libinput, flutter-pi and the Flutter engine.

```bash
# on the Pi, in the directory of an app; /dev/uinput needs root
: > /tmp/app.log
sudo python3 ~/dart_picam/example/picam_demo_kit/tool/virtual_touch.py /tmp/app.log &
PICAM_DEMO_SELFTEST=/tmp/shot.png PICAM_DEMO_SELFTEST_TOUCH=20 \
  ./flutter-pi --release . > /tmp/app.log 2>&1
```

```
SELFTEST: touch: tap "clear" now, at 1202,299 of 1280x720; waiting 20 seconds
SELFTEST: touch: a finger was at 1203,299
SELFTEST: ok: Clear empties the list and the card
```

On a Raspberry Pi 4 without a display (`--dummy-display`) the self tests
of the original six apps and of
[flutter_pi_photobooth](../flutter_pi_photobooth), which has the same
switch, passed this way: 86 taps, each at most one pixel from its place,
among them the address typed on the keyboard of the photobooth. Without
the script the same tests fail, as they should. It was not a finger and
not a real panel: how a particular touch screen behaves is not known from
this.

## Inspection app checks

All five inspection apps passed their self tests on a Raspberry Pi 3 B+
with an IMX219, using a dummy display at 800 × 480 with Flutter taps and
at 1280 × 720 with the virtual touchscreen. The microscope and magnifier
received 1280 × 960 frames. The film scanner exported a 3280 × 2464 JPEG.
The parcel app measured a rotated synthetic 240 × 120 mm rectangle as
241 × 120 mm after calibration with a synthetic A4 sheet.

These tests cover the camera, rendering, touch controls and calculations.
Physical calibration, real film and a physical touchscreen remain untested.

## Local vision models

[Object detection](../flutter_pi_object_detection) and the
[pet monitor](../flutter_pi_pet_monitor) share
[EfficientDet-Lite0](https://github.com/tensorflow/tfhub.dev/blob/master/assets/docs/tensorflow/models/efficientdet/lite0/detection/1.md).
The [exercise coach](../flutter_pi_exercise_coach) uses
[MoveNet SinglePose Lightning](https://www.tensorflow.org/hub/tutorials/movenet).
Each deploy script runs `tool/fetch_vision.sh` from the app directory. The
script checks the SHA-256 of both the cache and any new download. It replaces
`assets/model.tflite` only after a successful check. These model files are
excluded from Git. Run the fetch script first if building manually.

On Raspberry Pi OS Trixie the tested package is
`libtensorflow-lite2.20.0`. Use `sudo apt install libtensorflow-lite2.20.0`
if it is missing. On another distribution set `PICAM_DEMO_TFLITE` to an
absolute path to a shared library exporting the TensorFlow Lite C API.

The UI sends a 320 × 320 or 192 × 192 RGB input to one worker isolate.
The worker owns the interpreter and runs it with two threads. The app
skips inputs while inference is busy. The preview keeps running and shows
the most recent results. All inference runs on the Pi. Camera frames stay
on the device during normal use.

The camera self tests can also check an image of known content. Download
the corresponding public TensorFlow test photo on the Pi and pass its
absolute path in `PICAM_DEMO_TEST_IMAGE` alongside `PICAM_DEMO_SELFTEST`.

| Apps | Test image | Check |
|---|---|---|
| Object detection, pet monitor | [Labrador](https://storage.googleapis.com/download.tensorflow.org/example_images/YellowLabradorLooking_new.jpg) | a dog is detected |
| Exercise coach | [Pose](https://raw.githubusercontent.com/tensorflow/tfjs-models/master/pose-detection/test_data/pose.jpg) | at least eight joints pass the confidence threshold |

On a Pi 3 B+ with the IMX219, one observed live inference took about
700 ms for the object detector and 270 ms for pose. These are sample
latencies for the model worker. The Labrador photo scored 85%
for dog. All 17 joints cleared the threshold on the pose photo.

## Processing frames

`LivePicture.render` receives a borrowed frame just before Flutter decodes
it. Return a tightly packed RGBA image of the same dimensions. Copy any
pixels you need to keep. `StudioState` connects this hook and provides a
PNG export of the processed preview. `onFrame` still receives the raw data.

The [example list](../../README.md#creative-cameras-and-motion) links to
each app and its self test. The tests use real preview frames with synthetic
checks where a particular scene is required. The unit tests for colour,
timing-independent calculations and geometry run with `flutter test` in
the relevant example directory.
