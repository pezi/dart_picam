# flutter_pi_negative_scanner

Convert film negatives into full-resolution positive JPEGs with colour and exposure controls.

Place the negative over an even diffuse white light. Keep the camera parallel
to the film, focus on the grain and include a clear strip of unexposed film.

1. Switch between **Negative** and **Positive** to check framing.
2. **Capture** takes a full-resolution JPEG. Tap the unexposed film edge
   in either view. Its average colour over a 9 × 9 preview patch becomes
   the film base. Avoid black borders, sprocket holes and direct backlight.
3. Adjust the positive in half-stop steps from −2 to +2 EV.
   **Reset colour** restores a neutral white film base.
4. **Save positive** writes the result at the original resolution to
   `~/film_scans` or `PICAM_DEMO_DIR`. **Next negative** discards the
   in-memory negative and keeps the settings for the next frame.

For each channel, the output is `255 × (1 − input / base) × 2^EV`, clipped
to the display range. This is a simple colour correction in JPEG space.
Exposure adjusts the positive digitally. It cannot recover clipped detail.
Flutter previews the matrix on a smaller image, and OpenCV applies it to
the full JPEG in a worker isolate.

The self test checks known BGR samples, takes a camera photo, adjusts it
and verifies the dimensions of the exported positive. Film colour accuracy
depends on the light source and film stock.

## Deploy and run

Use 64-bit Raspberry Pi OS and the [dart_picam setup](../../README.md).
Follow the [OpenCV setup](../flutter_pi_face_detection) for the Dart SDK
and native dependencies on the Pi. The deploy script reuses the matching
`libdartcv.so` when available.
From the repository root on the development machine with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_negative_scanner/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_negative_scanner
./flutter-pi --release .
```

Use `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180`
for an upside-down mount.

## Self test

With the camera attached and the app closed, run in the bundle directory

```sh
PICAM_DEMO_DIR=/tmp PICAM_DEMO_SELFTEST=/tmp/negative_scanner.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

This saves screenshots in `/tmp`. For taps through the Linux input system,
see [the virtual touchscreen](../picam_demo_kit).
