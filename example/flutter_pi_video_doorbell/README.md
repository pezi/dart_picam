# flutter_pi_video_doorbell

Show live video and save a 1280 × 960 JPEG when a visitor rings.
Tap the thumbnail or **Visitor history** to browse the local snapshots.
A new ring returns to live view. Files named `visitor_…jpg` stay in
`~/doorbell/` across restarts. Manage retention and disk space yourself.

## Button and notifications

Use a normally open push button between BCM GPIO17 and ground. The app uses
[dart_periphery](https://pub.dev/packages/dart_periphery) with the internal
pull-up enabled. A stable low for 50 ms triggers one event, with a three-second
cooldown. Set `PICAM_DEMO_GPIO` and `PICAM_DEMO_GPIO_CHIP` to change the line
and chip index (defaults 17 and 0). The app needs access to the GPIO device.
Use `PICAM_DEMO_GPIO=off` for touch only. **Ring bell** works without GPIO.

Optional notifications are off by default. Set `PICAM_DEMO_WEBHOOK` to your
own HTTPS endpoint to receive a JSON POST after a photo has been saved.
The body contains `event` ("doorbell"), `time` (UTC ISO 8601) and `photo`
(the filename only). The receiver should return a 2xx status. The app never
sends the image, follows redirects or deletes photos on a delivery failure.

## Deploy and run

Use 64-bit Raspberry Pi OS and follow the [dart_picam setup](../../README.md).
From the repository root with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_video_doorbell/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_video_doorbell
./flutter-pi --release .
```

Set `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180` for
an upside-down mount. Set `PICAM_DEMO_DIR` to override the output folder.

## Camera self test

Run in the bundle directory with the camera available

```sh
PICAM_DEMO_DIR=/tmp/video_doorbell PICAM_DEMO_SELFTEST=/tmp/video_doorbell.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

The test opens the configured GPIO input, simulates contact bounce and uses
the screen button to check capture, history and a local test webhook.
It ignores any configured notification URL.
See [picam_demo_kit](../picam_demo_kit) for the virtual touchscreen.
