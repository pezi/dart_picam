# picam_demo_kit

What the newer flutter-pi example apps of dart_picam have in common, as a
small package they use by path. It is not published and not an example
itself.

| | |
|---|---|
| `DemoApp` | opens the camera (turned by 180° with `PICAM_DEMO_ROTATE=180`) and shows the page of the app, or why the camera could not be opened |
| `LivePicture`, `LiveView` | the camera stream as images for Flutter, with a hook for every frame |
| `FramePlayer` | plays JPEG files as a film and leaves frames out when the device is too slow |
| `MjpegAviWriter`, `exportAvi`, `readAviHeader`, `jpegSize` | writes JPEG images as a Motion JPEG video in an AVI file, in pure Dart |
| `DemoButton`, `DemoChoice`, `DemoPanel`, `DemoText`, `DemoColors`, `unitOf` | the look of the apps; sizes are in units of 1/720 of the screen height |
| `SelfTest` | lets an app use itself: touch events at the places of its widgets through Flutter's hit test, checks with a log line each, screenshots, exit code. The taps can also come from a touch screen, see below |
| `demoEnv`, `demoInt`, `demoDirectory`, … | the `PICAM_DEMO_…` settings |
| `tool/deploy_app.sh` | builds an app with flutterpi_tool and copies it to the Pi, with `libpicam.so` and, if needed, `libdartcv.so` |
| `tool/virtual_touch.py` | a touch screen without hardware for the self tests, see below |

Used by [flutter_pi_camera_controls](../flutter_pi_camera_controls),
[flutter_pi_timelapse](../flutter_pi_timelapse),
[flutter_pi_stop_motion](../flutter_pi_stop_motion),
[flutter_pi_motion_camera](../flutter_pi_motion_camera),
[flutter_pi_scanner](../flutter_pi_scanner) and
[flutter_pi_code_reader](../flutter_pi_code_reader).

`flutter test` checks the AVI writer. A film written by it on a Raspberry
Pi was also read by ffprobe and decoded by ffmpeg without errors.

## Self tests with taps from a touch screen

A self test sends its touch events to Flutter directly. That shows that
the buttons react at their places, but not that the events of a touch
screen arrive there.

With `PICAM_DEMO_SELFTEST_TOUCH=20` a self test leaves its taps to the
touch screen: it prints where to tap and waits up to 20 seconds for each.
`tool/virtual_touch.py` is a touch screen for that. It creates a
multi-touch device with the kernel (uinput), follows the log of the app and
taps at these places. Its events take the way of a finger: through
libinput, flutter-pi and the Flutter engine.

```bash
# on the Pi, in the directory of an app; /dev/uinput needs root
: > /tmp/app.log
sudo python3 ~/dart_picam/example/picam_demo_kit/tool/virtual_touch.py /tmp/app.log &
PICAM_DEMO_SELFTEST=/tmp/shot.png PICAM_DEMO_SELFTEST_TOUCH=20 \
  ./flutter-pi --release . > /tmp/app.log 2>&1
```

```
SELFTEST: touch: tap "clear" now, at 1202,299 of 1280x720; waiting 20 seconds
SELFTEST: touch: a finger was at 1203,299
SELFTEST: ok: Clear empties the list and the card
```

On a Raspberry Pi 4 without a display (`--dummy-display`) the self tests
of the six apps above and of
[flutter_pi_photobooth](../flutter_pi_photobooth), which has the same
switch, passed this way: 86 taps, each at most one pixel from its place,
among them the address typed on the keyboard of the photobooth. Without
the script the same tests fail, as they should. It was not a finger and
not a real panel: how a particular touch screen behaves is not known from
this.
