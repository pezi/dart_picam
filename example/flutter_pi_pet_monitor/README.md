# flutter_pi_pet_monitor

Watch for cats and dogs and keep a local activity timeline.

Mount the camera facing a pet bed or doorway. Choose a minimum confidence
and leave the app running. The green boxes show cats and dogs detected by
[EfficientDet-Lite0](https://github.com/tensorflow/tfhub.dev/blob/master/assets/docs/tensorflow/models/efficientdet/lite0/detection/1.md).

The monitor tracks the strongest detection of each species. It logs an
arrival, movement of the box centre by more than 8% in normalized image
coordinates, continued presence once a minute and a departure after ten
seconds without a sighting. Movement events are at least three seconds apart.
The timeline shows the latest eight events and reloads them on startup.
The full timestamped log is in `~/pet_activity/activity.log`.

This is a species-level activity log. Several pets of one species share
a track. Camera movement, occlusion and detector errors can create false
events. The app stores text events only. The self test uses a separate log.

## Deploy and run

Use 64-bit Raspberry Pi OS and follow the [dart_picam setup](../../README.md).
Install `libtensorflow-lite2.20.0` on Raspberry Pi OS Trixie or set
`PICAM_DEMO_TFLITE` to a compatible shared library exposing the C API.
Deployment downloads and verifies the model. The Pi runs inference locally.
See [model setup and tests](../picam_demo_kit#local-vision-models).

From the repository root with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_pet_monitor/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_pet_monitor
./flutter-pi --release .
```

Use `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180` for
an upside-down mount. Set `PICAM_DEMO_DIR` to override the output folder.

## Camera self test

Run in the bundle directory with the camera available

```sh
PICAM_DEMO_DIR=/tmp/pet_monitor PICAM_DEMO_SELFTEST=/tmp/pet_monitor.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

The test saves screenshots, checks the controls and exits. See
[picam_demo_kit](../picam_demo_kit) for the virtual touchscreen.
