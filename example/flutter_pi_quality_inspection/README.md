# flutter_pi_quality_inspection

Highlight missing or misplaced components against a stored reference.

Clamp the camera and put a known good part in a repeatable fixture.
Use even lighting. Choose **Set reference** and insert the next part.
Switch between **Live**, **Reference** and **Compare**. Red tiles indicate
changes. **Save PNG** records the visual comparison. Replacing a reference
requires a second tap to confirm.

The app compares 8 × 8 tiles, sampling every second pixel on each axis.
It averages the largest RGB channel difference in each tile. Low, medium
and high tolerance use thresholds of 18, 35 and 60 out of 255. The reported
percentage is the fraction of changed tiles. The reference is stored as
packed RGBA in `~/part_inspection/reference.rgba` and reloaded on startup.
Comparison PNGs share the same directory.

The part must return to the same position. Changes in lighting, focus or
alignment also trigger the overlay. Small defects may be missed. Validate
with known good and bad samples before using the results.

## Deploy and run

Use 64-bit Raspberry Pi OS and follow the [dart_picam setup](../../README.md).

From the repository root with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_quality_inspection/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_quality_inspection
./flutter-pi --release .
```

Use `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180` for
an upside-down mount. Set `PICAM_DEMO_DIR` to override the output folder.

## Camera self test

Run in the bundle directory with the camera available

```sh
PICAM_DEMO_DIR=/tmp/quality_inspection PICAM_DEMO_SELFTEST=/tmp/quality_inspection.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

The test saves screenshots, checks the controls and exits. See
[picam_demo_kit](../picam_demo_kit) for the virtual touchscreen.
