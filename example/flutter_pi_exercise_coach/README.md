# flutter_pi_exercise_coach

Estimate body pose and count squats or curls with a live skeleton overlay.

Keep one person in view, with the working limb visible from the side.
Select **Squat** to track a knee or **Curl** to track an elbow. **Reset** starts
a new count. The side panel shows the angle and movement phase.

[MoveNet SinglePose Lightning](https://www.tensorflow.org/hub/tutorials/movenet)
returns 17 joint positions. The app draws joints with confidence of at
least 0.28. It tracks one side through the sequence extended (at least
150°), bent (at most 100°), then extended. Three consecutive misses cancel
the incomplete repetition. These thresholds describe the counting logic.
Camera angle, occlusion and fast movements affect the count.

The Pi self test runs the network on camera frames, then exercises the
counter with a known angle sequence. The optional pose photo checks the
skeleton. No full exercise session was used as ground truth.

## Deploy and run

Use 64-bit Raspberry Pi OS and follow the [dart_picam setup](../../README.md).
Install `libtensorflow-lite2.20.0` on Raspberry Pi OS Trixie or set
`PICAM_DEMO_TFLITE` to a compatible shared library exposing the C API.
Deployment downloads and verifies the model. The Pi runs inference locally.
See [model setup and tests](../picam_demo_kit#local-vision-models).

From the repository root with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_exercise_coach/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_exercise_coach
./flutter-pi --release .
```

Use `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180` for
an upside-down mount.

## Camera self test

Run in the bundle directory with the camera available

```sh
PICAM_DEMO_DIR=/tmp/exercise_coach PICAM_DEMO_SELFTEST=/tmp/exercise_coach.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

The test saves screenshots, checks the controls and exits. See
[picam_demo_kit](../picam_demo_kit) for the virtual touchscreen.
