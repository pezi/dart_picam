## 0.1.0

* Initial version.
* Native library `libpicam.so`: C ABI over libcamera for Dart FFI.
* Camera information: model, sensor size, sensor modes, controls.
* Photos as JPEG, to a file or into memory; numbered sequences.
* H.264 videos with the hardware encoder, as MP4 or raw H.264.
* Live RGBA frame stream, e.g. for flutter-pi.
* Controls: brightness, contrast, saturation, sharpness, exposure, gain,
  white balance, zoom, flip, focus.
* flutter-pi example app with live preview.
