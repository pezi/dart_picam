# flutter_pi_air_drawing

Draw over live video by moving a coloured marker.

Use a bright marker or a coloured fingertip cover against a contrasting
background. Tap the tip to sample its colour. Select an ink colour and
tap **Draw**. Hide the marker or use **Lift pen** between strokes. **Undo
stroke**, **Clear** and **Save PNG** manage the drawing. Output goes to
`~/air_drawing`. The white tracking cursor is excluded from saved pictures.

The tracker uses the largest connected patch of matching channel ratios
on a reduced grid. It rejects very dark pixels, tiny patches and regions
covering a fifth of the frame or more. A jump greater than 18% in normalized
coordinates starts another stroke. Clear the canvas after 12,000 points.

## Deploy and run

Use 64-bit Raspberry Pi OS and follow the [dart_picam setup](../../README.md).

From the repository root with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_air_drawing/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_air_drawing
./flutter-pi --release .
```

Use `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180` for
an upside-down mount. Set `PICAM_DEMO_DIR` to override the output folder.

## Camera self test

Run in the bundle directory with the camera available

```sh
PICAM_DEMO_DIR=/tmp/air_drawing PICAM_DEMO_SELFTEST=/tmp/air_drawing.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

The test saves screenshots, checks the controls and exits. See
[picam_demo_kit](../picam_demo_kit) for the virtual touchscreen.
