# flutter_pi_camera

A camera app for [flutter-pi](https://github.com/ardera/flutter-pi) built
with dart_picam: live preview, photo and record buttons, brightness,
greyscale and mirror controls.

The preview is the `PicamPreview` widget in
[lib/picam_preview.dart](lib/picam_preview.dart); copy it into your own app.

The widget tries a DMA-BUF texture after the first frame. Its FPS badge
counts texture submissions or decoded CPU images. To compare the paths
run with `PICAM_TEXTURE_LOG=1` or `PICAM_DISABLE_TEXTURE=1`. Install
`libegl-dev libgles-dev libdrm-dev` before building the native library
to include texture support.

## 🏗️ Installation

On the Raspberry Pi:

1. Build `libpicam.so` as described in the README of dart_picam.
2. Install the GStreamer libraries the prebuilt flutter-pi binary links to:

   ```bash
   sudo apt install -y libgstreamer1.0-0 libgstreamer-plugins-base1.0-0
   ```

On the development machine:

1. Install [flutterpi_tool](https://pub.dev/packages/flutterpi_tool):
   `flutter pub global activate flutterpi_tool`
2. Build the app. The result in `build/flutter-pi/pi4-64` contains the app,
   the Flutter engine and a `flutter-pi` binary:

   ```bash
   flutterpi_tool build --arch=arm64 --cpu=pi4 --release
   ```

3. Copy it to the Pi, with SSH key login enabled:

   ```bash
   rsync -a ./build/flutter-pi/pi4-64/ user@raspberry:flutter_pi_camera/
   ```

4. Copy `libpicam.so` into the app directory on the Pi. dart_picam looks for
   it next to the `flutter-pi` binary:

   ```bash
   ssh user@raspberry "cp dart_picam/native/build/libpicam.so flutter_pi_camera/"
   ```

5. Start the app:

   ```bash
   ssh user@raspberry "cd flutter_pi_camera && ./flutter-pi --release ."
   ```

`deploy.sh` does steps 2 to 4. For a Raspberry Pi 3 run it with
`PICAM_CPU=pi3`, which builds with `--cpu=pi3`.

Photos and videos are saved to `~/picam_captures` on the Pi.

## Self test without a display

```bash
cd flutter_pi_camera
PICAM_DEMO_SELFTEST=/tmp/screen.png ./flutter-pi --release \
  --dummy-display --dummy-display-size "1280,720" .
```

The app shows the stream for a few seconds, saves a screenshot of itself,
takes a photo, records a short video, prints `SELFTEST:` lines with the
measured frame rates and exits.
