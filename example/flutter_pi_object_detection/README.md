# flutter_pi_object_detection

Detect everyday objects locally with labelled boxes and confidence scores.

Point the camera at an object and choose a minimum confidence. **Freeze**
holds the current image and runs detection on that exact frame. **Resume**
returns to live detection. The side panel lists the five strongest results.

The detector uses [EfficientDet-Lite0](https://github.com/tensorflow/tfhub.dev/blob/master/assets/docs/tensorflow/models/efficientdet/lite0/detection/1.md).
It recognizes COCO categories, so some items will have no label or a wrong
one. At 25% the test image produced both a correct dog box and a spurious
frisbee box over the tail. Raise the threshold to trade sensitivity for
fewer false positives. Fast-moving objects may outrun the live overlay.

## Deploy and run

Use 64-bit Raspberry Pi OS and follow the [dart_picam setup](../../README.md).
Install `libtensorflow-lite2.20.0` on Raspberry Pi OS Trixie or set
`PICAM_DEMO_TFLITE` to a compatible shared library exposing the C API.
Deployment downloads and verifies the model. The Pi runs inference locally.
See [model setup and tests](../picam_demo_kit#local-vision-models).

From the repository root with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_object_detection/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_object_detection
./flutter-pi --release .
```

Use `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180` for
an upside-down mount.

## Camera self test

Run in the bundle directory with the camera available

```sh
PICAM_DEMO_DIR=/tmp/object_detection PICAM_DEMO_SELFTEST=/tmp/object_detection.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

The test saves screenshots, checks the controls and exits. See
[picam_demo_kit](../picam_demo_kit) for the virtual touchscreen.
