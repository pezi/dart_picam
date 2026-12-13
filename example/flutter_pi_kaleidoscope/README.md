# flutter_pi_kaleidoscope

Create mirrored live patterns with a movable source point and rotation.

Select 4, 6, 8 or 12 mirrored segments. Tap the image to move the source
point in the camera frame, use **Rotate 30°** to turn the source wedge,
and **Centre source** to reset its position. **Save PNG** writes the
pattern to `~/kaleidoscope`.

The app folds polar angles into a single wedge. A precomputed table maps
each output pixel to its source. Touch controls rebuild the table. The
camera edges reflect, keeping all segments filled near corners.

## Deploy and run

Use 64-bit Raspberry Pi OS and follow the [dart_picam setup](../../README.md).

From the repository root with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_kaleidoscope/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_kaleidoscope
./flutter-pi --release .
```

Use `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180` for
an upside-down mount. Set `PICAM_DEMO_DIR` to override the output folder.

## Camera self test

Run in the bundle directory with the camera available

```sh
PICAM_DEMO_DIR=/tmp/kaleidoscope PICAM_DEMO_SELFTEST=/tmp/kaleidoscope.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

The test saves screenshots, checks the controls and exits. See
[picam_demo_kit](../picam_demo_kit) for the virtual touchscreen.
