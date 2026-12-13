# flutter_pi_light_painting

Paint with moving light and see the accumulated photograph live.

Use a tripod, dim the room and choose **Keep**, **Slow fade** or **Fast fade**.
Tap **Start**, move a light through the scene and tap **Finish**. **Save PNG**
exports the result to `~/light_painting`. Save before starting a new exposure.

The accumulator keeps the brightest value per channel. The fading modes
subtract 2 or 8 per processed frame from each previous channel before
taking the maximum. This gives a live trail without storing the whole
sequence. Bright static areas can wash out the effect.

## Deploy and run

Use 64-bit Raspberry Pi OS and follow the [dart_picam setup](../../README.md).

From the repository root with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_light_painting/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_light_painting
./flutter-pi --release .
```

Use `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180` for
an upside-down mount. Set `PICAM_DEMO_DIR` to override the output folder.

## Camera self test

Run in the bundle directory with the camera available

```sh
PICAM_DEMO_DIR=/tmp/light_painting PICAM_DEMO_SELFTEST=/tmp/light_painting.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

The test saves screenshots, checks the controls and exits. See
[picam_demo_kit](../picam_demo_kit) for the virtual touchscreen.
