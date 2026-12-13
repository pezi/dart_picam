# flutter_pi_magnifier

Enlarge text with contrast, inversion and a movable reading guide.

Mount the camera facing the page, then focus and light the text evenly.
The CSI preview requests 1280 × 960 at 15 fps. USB cameras use a
640 × 480 request.

* Select **1×**, **2×**, **4×** or **8×**. Drag to pan the enlarged page.
* **High contrast** converts the image to grey and triples the contrast
  around mid-grey. **Invert colours** works on its own or with high contrast.
* Select a guide height as a percentage of the view. Tap to move the
  clear band to a line of text, then drag the text underneath it. Select
  **Off** to remove the guide.
* **Freeze** holds the current image. Zoom, panning and filters keep working.
  **Resume** goes back to live reading.

The self test positions the guide at 4× with both filters on, freezes a
camera frame and resumes.

## Deploy and run

Use 64-bit Raspberry Pi OS and the [dart_picam setup](../../README.md).
From the repository root on the development machine with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_magnifier/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_magnifier
./flutter-pi --release .
```

Use `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180`
for an upside-down mount.

## Self test

With the camera attached and the app closed, run in the bundle directory

```sh
PICAM_DEMO_DIR=/tmp PICAM_DEMO_SELFTEST=/tmp/magnifier.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

This saves screenshots in `/tmp`. For taps through the Linux input system,
see [the virtual touchscreen](../picam_demo_kit).
