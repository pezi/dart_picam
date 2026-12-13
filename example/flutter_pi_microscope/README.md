# flutter_pi_microscope

Inspect details with 1–8× digital zoom, freeze, calibrated measurements and numbered pins.

Use a close-focusing lens or a macro adapter and light the subject from the side.
Digital zoom enlarges the pixels the camera supplies. Make sure the smallest
detail is in focus before zooming. The CSI preview requests 1280 × 960 at
15 fps. USB cameras use a 640 × 480 request.

1. Select **1×**, **2×**, **4×** or **8×**. Drag the enlarged image to pan.
2. **Freeze** the image. Choose **Measure** and tap the two ends of a
   feature. The initial units are image pixels.
3. For millimetres, put a ruler at the same height as the subject.
   Choose **Calibrate**, select 1, 5, 10 or 50 mm and tap both ends of
   that span. Use a long span for better accuracy. Calibration clears
   existing marks. The scale survives **Resume** and changes of digital
   zoom. Calibrate again after changing the optics, distance or camera angle.
4. **Pin** adds numbered annotations. **Undo** cancels a pending point
   or removes the latest mark. **Save PNG** writes the entire frozen
   image and annotations to `~/microscope` or `PICAM_DEMO_DIR`.
   **Resume** clears the marks. Save before resuming.

The self test uses two taps for a 10 mm reference and measures half that
span at 2×, then adds pins, undoes one and exports a PNG. It checks the
geometry of the displayed image. Verify physical accuracy against a ruler.

## Deploy and run

Use 64-bit Raspberry Pi OS and the [dart_picam setup](../../README.md).
From the repository root on the development machine with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_microscope/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_microscope
./flutter-pi --release .
```

Use `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180`
for an upside-down mount.

## Self test

With the camera attached and the app closed, run in the bundle directory

```sh
PICAM_DEMO_DIR=/tmp PICAM_DEMO_SELFTEST=/tmp/microscope.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

This saves screenshots in `/tmp`. For taps through the Linux input system,
see [the virtual touchscreen](../picam_demo_kit).
