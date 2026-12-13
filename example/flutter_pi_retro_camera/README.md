# flutter_pi_retro_camera

Apply four live palettes with adjustable pixel size and save a PNG.

Select **Handheld** for a four-colour ordered dither, **Pixel art** for
a limited RGB palette, **Mono** for monochrome, or **Vintage** for a
warm faded print. Choose a block width of 1, 3, 6 or 12 pixels.
**Save PNG** writes the filtered camera frame to `~/retro_camera`.

The app samples one pixel per block and fills the block with its converted
colour. Handheld uses a 4 × 4 Bayer threshold matrix. Edge blocks are
clipped to the frame.

## Deploy and run

Use 64-bit Raspberry Pi OS and follow the [dart_picam setup](../../README.md).

From the repository root with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_retro_camera/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_retro_camera
./flutter-pi --release .
```

Use `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180` for
an upside-down mount. Set `PICAM_DEMO_DIR` to override the output folder.

## Camera self test

Run in the bundle directory with the camera available

```sh
PICAM_DEMO_DIR=/tmp/retro_camera PICAM_DEMO_SELFTEST=/tmp/retro_camera.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

The test saves screenshots, checks the controls and exits. See
[picam_demo_kit](../picam_demo_kit) for the virtual touchscreen.
