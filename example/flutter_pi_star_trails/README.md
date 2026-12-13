# flutter_pi_star_trails

Stack bright night-sky pixels with shutter, gain and duration controls.

Use a stable mount and focus on distant lights before pointing the camera
at the sky. Select the shutter time per frame and sensor gain, then choose
5, 15 or 60 minutes or **Open** for a manual finish. Tap **Start** to stack.
Watch the elapsed time, processed frame count and timed progress. Use
**Finish** to stop early, then **Save PNG** to write to `~/star_trails`.

The app keeps the maximum of each colour channel. CSI cameras request
1280 × 960 at 5 fps, dropping to 1 fps for a 950 ms exposure. USB cameras
request 640 × 480 and may lack manual controls. Sensor limits can shorten
exposures. Stacking also retains clouds, hot pixels and moving lights.
The active stack stays in memory until saved. During a short test on the
Pi 3 B+ with an IMX219, camera metadata reported 949.973 ms for the 950 ms
setting. A full outdoor star-trail session remains untested.

## Deploy and run

Use 64-bit Raspberry Pi OS and follow the [dart_picam setup](../../README.md).

From the repository root with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_star_trails/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_star_trails
./flutter-pi --release .
```

Use `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180` for
an upside-down mount. Set `PICAM_DEMO_DIR` to override the output folder.

## Camera self test

Run in the bundle directory with the camera available

```sh
PICAM_DEMO_DIR=/tmp/star_trails PICAM_DEMO_SELFTEST=/tmp/star_trails.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

The test saves screenshots, checks the controls and exits. See
[picam_demo_kit](../picam_demo_kit) for the virtual touchscreen.
