# flutter_pi_gauge_reader

Read one moving needle on a circular dial and plot its position over time.
The app works locally on the Raspberry Pi with a 640 × 480 camera preview.
It uses Dart for needle detection and needs no model download.

## Deploy and run

Follow the [dart_picam setup](../../README.md) for 64-bit Raspberry Pi OS.
With `flutterpi_tool` installed, run these commands from the repository root.

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_gauge_reader/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_gauge_reader
./flutter-pi --release .
```

To try the chart without an instrument, start the same bundle with
`PICAM_DEMO_SAMPLE=1 ./flutter-pi --release .`. The app opens the camera
as usual and substitutes an animated thermometer image for its pixels.
The sample starts calibrated for 0–100 °C and logs every ten seconds.
Its settings and logs live in a separate `sample/` subdirectory.

## Calibrate a dial

1. Mount the camera straight in front of one dial. Fill most of the view
   with the dial, keep the full scale visible and avoid reflections.
2. Tap **Freeze & calibrate**. Tap the pivot, the tick for the lowest
   value and then the tick for the highest value. Use 2×, 4× or 8× and
   drag to pan for precise placement. **Undo** removes the last point.
3. Choose the direction of increasing values. The white arc should follow
   the scale from the blue mark to the orange one. For a dial that goes
   all the way around, select **Full turn** and mark only the pivot and
   the zero point.
4. Tap **Next**. Tap **Min** or **Max** to enter a signed decimal on the
   keypad. Select the unit and **dark**, **light** or **red** for the needle.
   For an electricity meter dial numbered 0 through 9, use **Full turn**,
   range 0–10 and the appropriate direction. The reading wraps back to zero.
5. Tap **Start**. Check the green line against the actual needle at several
   known values. Recalibrate whenever the camera or dial moves.

Use `PICAM_DEMO_CAMERA=1` for the second camera or `PICAM_DEMO_ROTATE=180`
for an upside-down mount. Use a different `PICAM_DEMO_DIR` per instrument.

## Readings and history

The first stable reading is logged immediately. The default interval is
one minute. Choose **10 s**, **1 min**, **1 h** or **Manual**. **Log now**
adds a stable reading at any time and restarts the interval. Leave the app
running to sample automatically. If a reading is uncertain when due, the
app waits for the next stable reading.

The chart plots up to 300 recent values by timestamp in local time. Tap or
drag across the plot to inspect a sample. Tap the selected point again to
return to the latest sample. Lines connect logged observations across gaps.

The app restores calibration and interval from `~/gauge_reader/dial.json`
and recent history from `readings_<id>.csv`. Each CSV contains UTC timestamps,
values and units. The file grows as readings are added. Starting a new
calibration creates a separate log and leaves the previous CSV intact.

## How it works and limits

The detector samples rays half a degree apart, from 22% to 78% of the
marked radius. It looks for a dark, light or red line with contrast on
both sides. It rejects weak and competing directions, then uses the median
of three consecutive detections within five degrees. **No stable reading**
means the current value is unavailable.

The scale must have evenly spaced divisions. A long counterweight, another
needle, glare, scale markings or an inaccurate pivot can cause missed or
incorrect readings. The reader measures a single dial position. It does
not combine multiple dials, count rotations or recognise printed numbers.
Treat readings as estimates and verify them against the instrument.

## Tests

Run `flutter test` in this directory. The tests cover simulated needles,
reversed scales, wraparound, noise, missing and ambiguous needles,
logging, the keypad and chart interaction.

On the Pi, run the camera self-test from the deployed bundle directory.

```sh
PICAM_DEMO_DIR=/tmp/gauge_reader PICAM_DEMO_SELFTEST=/tmp/gauge.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

The test checks the live camera preview, then uses known synthetic dial
images to test touch calibration, detection and logging. It saves PNG
screenshots and writes test data in a separate `test/` subdirectory.
