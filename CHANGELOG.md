## 0.5.2

* CMake now detects NEON on native 32-bit ARM Linux builds and enables it
  for pixel conversion when the CPU and compiler support it. Use
  `PICAM_ARM_NEON` to override detection for a target board.
* Added Picam Studio (`dart run example/camera_web.dart`), a Dart web server
  for camera selection, live preview, camera controls, JPEG photos, silent
  MP4 recording and downloads. It listens on port 8080 without a login.
  Use it only on a trusted network.
* Documented setup, performance and limitations for the NanoPi NEO Air
  with the FriendlyARM OV5640 and libcamera 0.8.0. Tested Picam Studio
  on this board at 640×480 and 1280×720.

Rebuild `libpicam.so` to use automatic NEON detection. The native ABI
remains at version 3.

## 0.5.1

* Fixed manual colour gains that came back after `whiteBalance = auto` when
  the camera restarted, e.g. for a photo. A new session starts with automatic
  white balance, as it does with automatic exposure. The first photo after the
  switch waits until the colours have settled, usually two to three seconds.
* Fixed photos with an `exposureTime` of several seconds, which failed with
  "the camera delivered no frame".
* `isRunning`, `isRecording` and the other state getters no longer wait for a
  photo or mode switch in progress. `openAsync` reads the description of the
  camera outside the calling isolate too.
* When `configure()`, `flip()`, `captureSequence()`, `startRecording()` or
  `frames()` cannot switch the camera to a new configuration, the previous one
  is restored and a running preview goes on.
* Unplugging a USB camera is reported on `PiCamera.errors` as
  `PicamErrorCode.noCamera` and ends the `frames()` stream with that error. A
  photo in progress fails at once.
* MP4 files longer than 13 hours have the right duration.
* Building `libpicam.so` on a board with 512 MB, such as the Zero 2 W, no longer
  runs out of memory.
* Example apps: previews start again after a failure; the motion camera keeps
  disk space free and deletes broken clips; the scanner finds pages at any
  angle; a mail error no longer blocks the photobooth; films end at the 2 GB
  limit of AVI; the web server slows down password guessing; and more.
* README: performance and tests of the demos in a Flutter Linux window.
* The hardware tests run on Linux only. New tests cover the fixes above, and a
  GitHub workflow runs those that need no camera.
* Tested on a Pi 4 with an IMX219 and three USB webcams, a Pi 3 B+ with an
  IMX219 and a Zero 2 W with an OV5647.

**Rebuild `libpicam.so` to get the fixes.** Run
`dart run dart_picam:build_native` on the Pi and replace the library in
each app bundle. The native ABI remains at version 3.

## 0.5.0

* Added optional GPU preview on flutter-pi. EGL imports YUV420 DMA-BUFs
  and the GPU converts them to RGBA for a Flutter `Texture`. Apps can
  request CPU frames at the same time for image analysis.
* Reused up to four output textures and moved GPU rendering outside the
  session lock so preview queries and mode changes can proceed during a draw.
* Updated the camera demo to fall back to RGBA and retry GPU preview
  after transient failures. Set `PICAM_TEXTURE_LOG=1` for diagnostics or
  `PICAM_DISABLE_TEXTURE=1` to force CPU preview.
* Parallelised HD CPU conversion and optimised 3× downscaling. The new
  opt-in `PiCamera.adaptivePreview` halves preview dimensions when a
  consumer repeatedly falls behind and restores them when it catches up.
  Recording resolution stays unchanged.
* Added native regression tests for CPU-only and GPU-enabled builds.
  Tested the demo on a Pi 4, Pi 3 B+ and Zero 2 W.

**Rebuild `libpicam.so` for the preview improvements.** For GPU preview,
install `libegl-dev libgles-dev libdrm-dev` first. Run
`dart run dart_picam:build_native` on the Pi and replace the library in
each app bundle. The native ABI remains at version 3.

## 0.4.2

* Fixed a Pi camera retaining manual shutter speed and analogue gain after
  it was closed and reopened in the same process. A new session starts with
  automatic exposure and gain unless the app sets them explicitly.
* Added a hardware regression test for reopening the camera and documented
  Adafruit Zero Spy Camera performance on the Raspberry Pi Zero 2 W.
* Added guidance on updating libcamera after a build failure with 0.7.2.
  The Zero 2 W tests passed with 0.8.0.

**Rebuild `libpicam.so` to get the exposure fix.** Run
`dart run dart_picam:build_native` on the Pi and replace the library in
each app bundle. The native ABI remains at version 3.

## 0.4.1

* Fixed USB webcam previews that stayed at a smaller native size when
  recording started. If the requested preview fits within the video,
  `frames()` now delivers it at the requested size during recording.
* Added Raspberry Pi 4 measurements for the FriendlyARM and Trust webcams
  and documented video playback on flutter-pi.

The preview fix is in Dart. You can keep `libpicam.so` from 0.4.0 (ABI 3).

## 0.4.0

**Upgrade required.** Run `dart run dart_picam:build_native` on the Pi and
replace the copy of `libpicam.so` in each updated app bundle. The new
recording functions require ABI 3.

* Pause and resume a recording in one file. Video and sound omit paused
  time while the preview continues. Check `isRecordingPaused` and
  `recordingHasFrames` for the current state.
* Save a JPEG at video resolution with `takePhoto()` or `capturePhoto()`,
  including while paused. Leave `size` unset to use the actual frame size.
* Set and clear the autofocus region on cameras with autofocus windows.
  Check `CameraInfo.supportsFocusPoint` before using `setFocusPoint()` and
  `resetFocusPoint()`.

The Pi 4 tests covered both H.264 encoders and audio on a Logitech C270
and a Microsoft LifeCam HD-3000. Autofocus window placement was tested
in software. Physical lens movement remains unverified.

## 0.3.5

* Added a migration guide and architecture diagram for existing Flutter
  `camera` apps that use [camera_picam](https://pub.dev/packages/camera_picam)
  to run on the Raspberry Pi with flutter-pi.
* Added a [German guide to all 33 flutter-pi camera apps](https://github.com/pezi/dart_picam/blob/main/example/README.de.md).

## 0.3.4

* Fixed the missing README header image on pub.dev by linking directly to
  the image on GitHub.

## 0.3.3
* The [analog gauge reader](example/flutter_pi_gauge_reader) example
  tracks a needle on a calibrated dial and plots readings from a local CSV log.

## 0.3.2

Rebuild `libpicam.so` to get the recording fixes. The native ABI stays at
version 2.

* `frames(fps: ...)` now respects an explicit `PiCamera.frameRate` when
  reusing a running preview. A conflicting request reports
  `PicamErrorCode.busy`. Set `frameRate` to `null` before requesting a
  different rate.
* Raw H.264 recordings now fail if the encoder sends only headers or
  never sends the first slice of a picture.
* Invalid or empty OpenH264 output now raises an encoder error, even if
  the first frame fails. Frames the encoder deliberately skips still
  count towards `RecordingStats.dropped`.

The 22 new [flutter-pi examples](README.md#more-apps-for-a-touch-screen)
bring the total to 32. Each has a setup guide and deployment script.

* Inspect and measure with a digital microscope, reading magnifier,
  negative scanner, parcel measurement tool and colour inspector.
* Run object detection, pet monitoring and exercise coaching locally,
  track plant growth and compare parts against a reference image.
* Try light painting, a delayed mirror, retro camera effects, a kaleidoscope,
  green screen, photo finish, air drawing and star trails.
* Stream live MJPEG to a browser with the IP camera and 3D printer monitor.
  The printer monitor also saves progress photos and exports a time-lapse.
* Capture visitor photos with a GPIO doorbell or overlay BME680 readings
  and 24-hour weather trends on photographs with the weather camera.

## 0.3.1

Fixes after a code review. The native library keeps ABI version 2; rebuild
`libpicam.so` to get the native fixes.

* `PiCamera.errors` reports the failures of a recording without a listener
  on `frames()` too. Before, nothing arrived unless the frame stream was
  listened to.
* `recordVideo()` stops only the recording it started. Before, one that was
  stopped early could stop a later recording when its time was over.
* `startRecording()` keeps the `sensorMode` and `bufferCount` of a video
  configuration set with `configure()`.
* `frames(fps: ...)` on a camera that is already running restarts it with
  that frame rate; before, the rate was ignored. During a recording with
  another rate it fails with `PicamErrorCode.busy`.
* `dispose()` completes with an error when the recording in progress could
  not be finished (the camera is released all the same). Before, it
  reported success.
* A video with more picture area than 1920x1080 is encoded in software
  when the encoder is chosen automatically. The hardware encoder refused
  such sizes or wrote a damaged video (1920x1152).
* A raw H.264 recording without a single frame fails with "no video data
  was recorded", as an MP4 recording does. Before, it gave an empty file.
* A failing software encoder is reported on `PiCamera.errors` and by
  `stopRecording()`, and the frames it leaves out count in
  `RecordingStats.dropped`.
* With two webcams of the same model, a camera no longer gets the
  microphone of the other one when its own is missing.
* A camera object kept from before `Picam.reset()` cannot act on a camera
  opened later: native handles are never reused.
* `open()` and `openAsync()` release the camera when its description cannot
  be read; a photo is freed when the camera cannot switch back afterwards.
* `libpicam.so` builds on 32-bit ARM with NEON; the first frames of two
  webcams starting together no longer race.
* Examples: the motion camera lists and deletes only its own
  `clip_*.mp4` files, not other videos in its directory; the camera example
  leaves "Stop" when stopping fails; "Finish now" of the time lapse does
  not wait for the next photo; the face detection model is checked against
  its SHA-256 also when it is already there.
  The camera controls example shows its panel with a camera that does not
  report its exposure (a USB webcam); before, it failed there.
* New flutter-pi example app `flutter_pi_code_reader`: reads QR codes and
  barcodes in the live picture with the pure Dart package zxing_lib and
  shows what they hold.
* The self tests of the touch-screen examples can take their taps from a
  touch screen (`PICAM_DEMO_SELFTEST_TOUCH`).
  `example/picam_demo_kit/tool/virtual_touch.py` is one without hardware;
  the seven apps with taps in their self test pass with it on a Raspberry
  Pi 4.

## 0.3.0

* Sound for video recordings: `VideoOptions(audio: AudioOptions())` records
  a microphone as an Opus track into the MP4 file, in step with the picture.
  Without a device name it is the microphone built into the USB webcam.
* `Picam.microphones` lists the microphones; `CameraInfo.microphone` is the
  one that belongs to a camera.
* `RecordingStats.audioDuration` and `audioGaps`. A microphone lost during
  a recording is reported on `PiCamera.errors` with the new
  `PicamErrorCode.audio`; the video goes on without sound.
* An outdated `libpicam.so` is reported as such ("rebuild it") even when it
  lacks functions this version needs.
* Sound needs `libasound2-dev` and `libopus-dev` when `libpicam.so` is
  built; without them the library is built without sound.
* Software H.264 encoder (OpenH264) for systems without the hardware
  encoder, such as the Raspberry Pi 5. It is used automatically when there
  is no hardware encoder; `VideoOptions.encoder` forces one of the two and
  `RecordingStats.encoder` tells which was used. Needs `libopenh264-dev`
  when `libpicam.so` is built. Not yet tested on a Raspberry Pi 5.
* `CameraInfo.hasH264Encoder` now means "recording is possible" (hardware
  or software encoder); `hasHardwareH264Encoder` and
  `hasSoftwareH264Encoder` tell them apart. The constructor of `CameraInfo`
  takes these two instead of `hasH264Encoder`.
* A video larger than 1920x1080 is possible with the software encoder.
* A webcam recording begins when the picture is flowing. Before, a webcam
  that pauses after its first frame (Logitech C270) gave a video starting
  with a still picture of one to three seconds.
* `picam_cli`: `video --audio [--mic DEVICE]`, `video --encoder hw|soft`
  and `mics`.
* The native library has ABI version 2: rebuild `libpicam.so`.

## 0.2.0

* USB webcams (UVC) through the same API as the Pi cameras: photos, live
  frame stream, flip and H.264/MP4 recording. The YUYV or Motion JPEG frames
  of the webcam are converted to YUV420 in `libpicam.so`.
* `CameraInfo.isUsb` tells a webcam from a camera on the CSI connector.
* A size the camera does not offer gives the largest one that fits; a
  smaller preview beside a recording is scaled in software.
* `SensorMode.toString` leaves out the bit depth for webcam formats.
* `picam_cli`: `--camera N`, `--hflip`, `--vflip`, and `--preview` for
  `frames`.
* The example apps open another camera than the first with
  `PICAM_DEMO_CAMERA`.
* Hardware tests for webcams in `test/hardware/webcam_test.dart`.

## 0.1.0

* Initial version.
* Native library `libpicam.so`: C ABI over libcamera for Dart FFI.
* Camera information: model, sensor size, sensor modes, controls.
* Photos as JPEG, to a file or into memory; numbered sequences.
* H.264 videos with the hardware encoder, as MP4 or raw H.264.
* Live RGBA frame stream, e.g. for flutter-pi.
* Controls: brightness, contrast, saturation, sharpness, exposure, gain,
  white balance, zoom, flip, focus.
* `CameraFrame.pointer` for native libraries that work on a frame without
  copying it, e.g. OpenCV.
* flutter-pi example app with live preview.
* flutter-pi example app with face detection (OpenCV through dartcv4).
* flutter-pi example app with a slideshow controlled by hand movements.
* flutter-pi example app with a photobooth for a touch screen that sends
  its photos by e-mail.
* flutter-pi example apps for a touch screen: camera controls, time-lapse,
  stop motion, motion camera and document scanner.
