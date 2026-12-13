# flutter_pi_photo_finish

Build a finish-line strip from timestamped columns of successive frames.

Mount the camera side-on. Tap the picture to put the yellow line on the
finish line. Start just before the first crossing and tap **Finish** after
the last one. The strip also stops when it fills. Each column contains one
vertical slice from the camera, with time advancing to the right.

Tap the strip to read the time relative to the first captured column.
Timestamps come from camera frames. Skipped frames produce larger time
gaps even though the columns are adjacent. At 30 fps the 640 columns span
about 21 seconds. The precision is limited to the captured frames.

**Save PNG** exports the strip to `~/photo_finish`, without the cursor.
Unused columns remain black. The time lookup is available until **New race**
or exit. This is a demonstration for informal timing.

## Deploy and run

Use 64-bit Raspberry Pi OS and follow the [dart_picam setup](../../README.md).

From the repository root with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_photo_finish/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_photo_finish
./flutter-pi --release .
```

Use `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180` for
an upside-down mount. Set `PICAM_DEMO_DIR` to override the output folder.

## Camera self test

Run in the bundle directory with the camera available

```sh
PICAM_DEMO_DIR=/tmp/photo_finish PICAM_DEMO_SELFTEST=/tmp/photo_finish.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

The test saves screenshots, checks the controls and exits. See
[picam_demo_kit](../picam_demo_kit) for the virtual touchscreen.
