# flutter_pi_parcel_measure

Measure the length and width of a flat parcel on a calibrated surface using OpenCV.

Fix the camera directly overhead, parallel to the measuring plane.
Use a plain mat that contrasts with both the reference and the parcel.
Keep all four edges visible and avoid shadows.

1. Place an A4, A5 or A6 sheet on the mat and select its actual size.
   The paper sizes have similar proportions, so the app cannot tell them apart.
2. Tap **Find reference**. Check the green outline before choosing **Set scale**.
   Retry if the outline follows something else.
3. Replace the sheet with one flat rectangular parcel. Tap **Measure**
   and check that all four edges match. **Next parcel** keeps the scale.
   **Reset scale** starts calibration again.

OpenCV thresholds the image, finds external contours of both polarities
and fits a rotated rectangle to the largest suitable contour. It rejects
clipped outlines, low contrast and irregular shapes. The reference scales
from the two sides must agree within 4%.

The result estimates length and width at the calibrated plane. A raised
top face appears larger, so put the reference at that same height. A single
view cannot determine thickness. Recalibrate whenever the camera moves.
Check a known object before relying on the measurements.

The self test analyses a real frame, then uses a synthetic A4 reference
and a rotated 240 × 120 mm rectangle of opposite contrast. It also checks
that a mismatched reference shape is rejected.

## Deploy and run

Use 64-bit Raspberry Pi OS and the [dart_picam setup](../../README.md).
Follow the [OpenCV setup](../flutter_pi_face_detection) for the Dart SDK
and native dependencies on the Pi. The deploy script reuses the matching
`libdartcv.so` when available.
From the repository root on the development machine with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_parcel_measure/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_parcel_measure
./flutter-pi --release .
```

Use `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180`
for an upside-down mount.

## Self test

With the camera attached and the app closed, run in the bundle directory

```sh
PICAM_DEMO_DIR=/tmp PICAM_DEMO_SELFTEST=/tmp/parcel_measure.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

This saves screenshots in `/tmp`. For taps through the Linux input system,
see [the virtual touchscreen](../picam_demo_kit).
