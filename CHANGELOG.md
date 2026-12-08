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
