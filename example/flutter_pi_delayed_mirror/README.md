# flutter_pi_delayed_mirror

Replay a mirrored live view with a selectable delay of 1, 3, 5 or 7 seconds.

Choose a delay and use **Mirror** to reverse the image horizontally.
The app shows live video while the history fills, then shows the frame at
or just before the target time. The side panel reports the playback state.

A timestamped queue keeps at most 82 frames. At the requested 320 × 240
resolution the queue holds at most about 24 MiB of RGBA data. The camera
requests 10 fps and faster inputs are subsampled. Delay precision depends
on frame spacing. In two short tests on a Pi 3 B+, frame age at the first
check of the 1 s setting was 1.0 s and 1.4 s. The 3 s setting gave 3.0 s
in both tests. Frames stay in memory and are discarded as they age.

## Deploy and run

Use 64-bit Raspberry Pi OS and follow the [dart_picam setup](../../README.md).

From the repository root with `flutterpi_tool` installed, run

```sh
tool/deploy.sh user@raspberry
PICAM_CPU=pi3 example/flutter_pi_delayed_mirror/deploy.sh user@raspberry
```

Omit `PICAM_CPU=pi3` for the default Pi 4 build. On the Pi run

```sh
cd ~/flutter_pi_delayed_mirror
./flutter-pi --release .
```

Use `PICAM_DEMO_CAMERA=1` for a second camera or `PICAM_DEMO_ROTATE=180` for
an upside-down mount.

## Camera self test

Run in the bundle directory with the camera available

```sh
PICAM_DEMO_DIR=/tmp/delayed_mirror PICAM_DEMO_SELFTEST=/tmp/delayed_mirror.png \
  ./flutter-pi --dummy-display --dummy-display-size 800,480 --release .
```

The test saves screenshots, checks the controls and exits. See
[picam_demo_kit](../picam_demo_kit) for the virtual touchscreen.
