# flutter_pi_colour_inspector

Sample RGB, HEX and HSV at a touch and see the colour name and complement.

Tap the image to move the sampling point. The crosshair marks the centre.
The two swatches show the sampled colour and its complement, with HEX codes.
The panel also shows RGB values (0–255), hue in degrees and saturation
and value as percentages.

* **1×1** reads one pixel. **5×5** and **11×11** average the patch to reduce
  noise. At the edges the patch is clipped to the image.
* **Freeze** keeps the same frame while you compare different points.
  **Resume** samples the live stream every third frame.

The name is an approximate hue family. The complement rotates hue by 180°
with the same saturation and value. Neutral colours remain neutral.
Lighting, exposure and camera white balance affect the readings.

The self test compares a single tapped sample against the RGBA bytes of
the frozen camera frame, then resumes live sampling.

## Deploy and run

Use 64-bit Raspberry Pi OS and the [dart_picam setup](../../README.md).
From the repository root on the development machine with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_colour_inspector/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_colour_inspector
./flutter-pi --release .
```

Use `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180`
for an upside-down mount.

## Self test

With the camera attached and the app closed, run in the bundle directory

```sh
PICAM_DEMO_DIR=/tmp PICAM_DEMO_SELFTEST=/tmp/colour_inspector.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

This saves screenshots in `/tmp`. For taps through the Linux input system,
see [the virtual touchscreen](../picam_demo_kit).
