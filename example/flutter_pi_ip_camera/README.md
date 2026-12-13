# flutter_pi_ip_camera

View a live camera in a browser and adjust brightness, contrast and saturation.
Use **Reset controls** to restore the initial values and **Save snapshot**
to download a JPEG. Select JPEG quality on the Pi. The panel reports the
number of active streams and the number of frames encoded in the last second.
Camera control support depends on the device.

## Browser access

Open the address shown on the Pi, normally `http://raspberrypi.local:8080/`.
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
on your laptop, then visit `http://127.0.0.1:8080/`.

```sh
ssh -N -L 127.0.0.1:8080:127.0.0.1:8080 user@raspberry
```

Dart serves the page, MJPEG at `/stream.mjpg`, a fresh JPEG at
`/snapshot.jpg` and status at `/status.json`. Up to four streams share a
640 × 480 encoder. For higher frame rates install the optional system library
with `sudo apt install libturbojpeg0` on the Pi. The app uses the Dart
`image` package if the library is absent or `PICAM_DEMO_JPEG=dart` is set.

The panel sends `POST /control?name=brightness&value=0.25` with
`X-Picam-Control: 1`. The app accepts brightness from −1 to 1, contrast
and saturation from 0 to 2, and `reset` with value 0.

## Deploy and run

Use 64-bit Raspberry Pi OS and follow the [dart_picam setup](../../README.md).
From the repository root with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_ip_camera/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_ip_camera
./flutter-pi --release .
```

Set `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180` for
an upside-down mount.

## Camera self test

Run in the bundle directory with the camera available

```sh
PICAM_DEMO_DIR=/tmp/ip_camera PICAM_DEMO_SELFTEST=/tmp/ip_camera.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

The test uses a private loopback port and checks authentication,
control changes, reset, JPEG snapshots and MJPEG delivery.
See [picam_demo_kit](../picam_demo_kit) for the virtual touchscreen.
