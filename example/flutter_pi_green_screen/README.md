# flutter_pi_green_screen

Replace a green or blue screen with a photo or virtual scene.

Use a smooth, evenly lit background. Select green or blue and increase
key strength if the background still shows through. Compare using
**Show original**. The key uses excess green or blue relative to the other
channels with a soft transition.

Choose the built-in sunset or night sky, or point the camera at a location
and tap **Use scene as backdrop** before moving it back to the subject.
To load a JPEG or PNG from disk, set `PICAM_DEMO_BACKGROUND=/path/to/photo.jpg`
before launching. The photo is sized to the 640 × 480 preview. **Save PNG**
writes the composited frame to `~/green_screen`. Clothing close to the key
colour can become transparent.

## Deploy and run

Use 64-bit Raspberry Pi OS and follow the [dart_picam setup](../../README.md).

From the repository root with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_green_screen/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_green_screen
./flutter-pi --release .
```

Use `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180` for
an upside-down mount. Set `PICAM_DEMO_DIR` to override the output folder.

## Camera self test

Run in the bundle directory with the camera available

```sh
PICAM_DEMO_DIR=/tmp/green_screen PICAM_DEMO_SELFTEST=/tmp/green_screen.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

The test saves screenshots, checks the controls and exits. See
[picam_demo_kit](../picam_demo_kit) for the virtual touchscreen.
