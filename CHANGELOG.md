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
