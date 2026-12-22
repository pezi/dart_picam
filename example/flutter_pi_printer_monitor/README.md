# flutter_pi_printer_monitor

Aim the camera at the print bed. Choose an interval from 1 second to
5 minutes, then tap **Start time-lapse**. The first photo is immediate.
**Take snapshot** adds an extra frame. **Last snapshot** lets you review
the latest photo while the browser continues showing live video.

Tap **Finish & save AVI** to export a 10 fps Motion JPEG movie. Each session
has its own `~/printer_monitor/print_…/` directory with the original
`step_…jpg` files and `print.avi`. Leave room for both copies. The shared
AVI writer has a 2 GB limit, where the film ends; all photos are kept. Use a
longer interval for multi-day prints.
A failed export can be retried before starting the next session.

The read-only browser shows elapsed time, session state, photo count and
the most recent progress image (`/progress.jpg`, available after the first
photo). Recording is controlled locally. No connection to printer firmware
is required and the app does not estimate remaining print time.

## Browser access

Open the address shown on the Pi, normally `http://raspberrypi.local:8081/`.
Tap **Show login** for username `camera` and a new six-character password
each launch. Use the uppercase letters and digits exactly as displayed.
To use a persistent password, set `PICAM_DEMO_PASSWORD` to a value of at
least six characters before starting the app.
The server binds to all IPv4 interfaces by default. Override the address and
port with `PICAM_DEMO_BIND` and `PICAM_DEMO_PORT`.

HTTP Basic authentication applies to every route. **Use a trusted LAN only.**
Plain HTTP exposes credentials and images to anyone who can read the traffic.
For private remote access, start the app on the Pi with
`PICAM_DEMO_BIND=127.0.0.1 ./flutter-pi --release .` and run the following
on your laptop, then visit `http://127.0.0.1:8081/`.

```sh
ssh -N -L 127.0.0.1:8081:127.0.0.1:8081 user@raspberry
```

Dart serves the page, MJPEG at `/stream.mjpg`, a fresh JPEG at
`/snapshot.jpg` and status at `/status.json`. Up to four streams share a
640 × 480 encoder. For higher frame rates install the optional system library
with `sudo apt install libturbojpeg0` on the Pi. The app uses the Dart
`image` package if the library is absent or `PICAM_DEMO_JPEG=dart` is set.

## Deploy and run

Use 64-bit Raspberry Pi OS and follow the [dart_picam setup](../../README.md).
From the repository root with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_printer_monitor/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_printer_monitor
./flutter-pi --release .
```

Set `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180` for
an upside-down mount. Set `PICAM_DEMO_DIR` to override the output folder.

## Camera self test

Run in the bundle directory with the camera available

```sh
PICAM_DEMO_DIR=/tmp/printer_monitor PICAM_DEMO_SELFTEST=/tmp/printer_monitor.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

The test starts a short print session, checks read-only access on loopback,
takes timed and manual photos, exports the movie and checks its header.
See [picam_demo_kit](../picam_demo_kit) for the virtual touchscreen.
