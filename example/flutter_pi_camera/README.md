# flutter_pi_camera

A camera app for [flutter-pi](https://github.com/ardera/flutter-pi) built
with dart_picam: live preview, photo and record buttons, brightness,
greyscale and mirror controls.

The preview is the `PicamPreview` widget in
[lib/picam_preview.dart](lib/picam_preview.dart); copy it into your own app.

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

`deploy.sh` does steps 2 to 4.

### Flutter version

flutterpi_tool only works with the Flutter versions it was released for.
Version 0.13.0 supports Flutter 3.47.x and cannot be activated with Flutter
3.50, so this project is pinned to 3.47.9 with [fvm](https://fvm.app)
(`.fvmrc`). Activate and run the tool with that version first on the `PATH`:

```bash
fvm install 3.47.9
export PATH="$HOME/fvm/versions/3.47.9/bin:$HOME/.pub-cache/bin:$PATH"
flutter pub global activate flutterpi_tool
flutterpi_tool build --arch=arm64 --cpu=pi4 --release
```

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
