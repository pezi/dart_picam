# flutter_pi_plant_monitor

Log projected leaf area, growth and leaf colour over time.

Mount the camera above one plant with a plain neutral backdrop.
Keep lighting, framing and distance steady. **Highlight leaves** shows the
green and yellow-green pixels included in the estimate. Adjust the setup
until the mask mostly covers the leaves.

Select **Manual**, **Hourly** or **Daily**. The app defaults to daily on launch.
**Log now** takes a reading immediately. Leave the app running for automatic
sampling. After restart the last reading is used to calculate when the next
one is due. There is no background service.

The chart shows the last 300 samples in order with a mean-colour strip.
The change is in percentage points since the oldest displayed sample.
`~/plant_growth/growth.csv` contains local ISO time, percent coverage,
and mean leaf red, green and blue on each line. Keep separate folders for
different plants. The app skips malformed readings.

This measures visible colour coverage in the image. Overlapping leaves,
non-green foliage, green backgrounds, white balance and shadows can skew
the result. The tests use known pixels, simulated dates and disk round trips.
Long-term physical growth has not been validated.

## Deploy and run

Use 64-bit Raspberry Pi OS and follow the [dart_picam setup](../../README.md).

From the repository root with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_plant_monitor/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_plant_monitor
./flutter-pi --release .
```

Use `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180` for
an upside-down mount. Set `PICAM_DEMO_DIR` to override the output folder.

## Camera self test

Run in the bundle directory with the camera available

```sh
PICAM_DEMO_DIR=/tmp/plant_monitor PICAM_DEMO_SELFTEST=/tmp/plant_monitor.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

The test saves screenshots, checks the controls and exits. See
[picam_demo_kit](../picam_demo_kit) for the virtual touchscreen.
