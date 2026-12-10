# flutter_pi_camera_controls

A control panel for the Raspberry Pi camera on
[flutter-pi](https://github.com/ardera/flutter-pi), made for a touch
screen. It shows what the controls of dart_picam do while you move them:

* **Exposure**: automatic with compensation and metering mode, or manual
  with shutter time (logarithmic slider) and gain. Manual starts from what
  the automatic had chosen.
* **White balance**: the presets of the camera, or red and blue gain by
  hand, starting from the gains of the automatic.
* **Picture**: brightness, contrast, saturation, sharpness, zoom.
* **Live picture** with a brightness histogram and the report of the camera
  for the current frame: shutter time, gain, lux, colour temperature,
  colour gains.
* **Photo** takes a full-resolution photo with the current settings into
  `~/picam_captures`; **Reset** returns to the defaults.

The slider ranges for shutter and gain come from the camera
(`CameraInfo.controls`). The panel scrolls when it is taller than the
screen.

## 🏗️ Getting it running

Tested on a Raspberry Pi 3 Model B+ with an IMX219 camera and a 1920x1080
HDMI display, built with Flutter 3.50.2 and flutterpi_tool 0.14.0 on a Mac.
The setup on the Pi is the one of
[flutter_pi_camera](../flutter_pi_camera); OpenCV is not needed.

```bash
# in the root of dart_picam: copies the package and builds libpicam.so
tool/deploy.sh user@raspberry

# in this directory; PICAM_CPU=pi3 for a Raspberry Pi 3, the default is pi4
./deploy.sh user@raspberry
```

On the Pi:

```bash
cd flutter_pi_camera_controls
./flutter-pi --release .
```

| Variable | Meaning | Default |
|---|---|---|
| `PICAM_DEMO_ROTATE` | `180` for a camera mounted upside down | off |
| `PICAM_DEMO_CAMERA` | number of the camera, e.g. `1` for a USB webcam beside a Pi camera | `0` |
| `PICAM_DEMO_DIR` | where photos are saved | `~/picam_captures` |

## Good to know

* **The shutter time is limited by the frame rate.** The live picture runs
  at 30 fps, so the camera does not expose longer than 1/30 s, whatever the
  slider says; the report under the picture shows the real value.
* **Saturation 0 is not perfectly grey** on this camera: the colour
  difference between the channels dropped from 28 to 6 (of 255), not to 0.
* **Photos above 2048 pixels** are shown smaller by Flutter on a Raspberry
  Pi 3, whose GPU has no larger textures. The files have the full size.

## Self test

```bash
cd flutter_pi_camera_controls
PICAM_DEMO_SELFTEST=/tmp/controls.png PICAM_DEMO_DIR=/tmp ./flutter-pi --release .
```

The app moves its sliders with touch events and checks in the live picture
and in the reports of the camera that each setting has its effect. On the
Raspberry Pi 3, in a dim room:

```
SELFTEST: camera imx219
SELFTEST: ok: live picture at 29.5 fps, brightness 76 of 255
SELFTEST: ok: brightness slider at 0.89: picture 76 -> 254
SELFTEST: ok: saturation slider at 0.00: colour 28.3 -> 6.0 (0 is grey)
SELFTEST: ok: reset: brightness 75 again
SELFTEST: ok: manual exposure starts at 1/30 s, gain 9.8
SELFTEST: ok: shutter set to 394 us, the camera reports 390 us
SELFTEST: ok: longer shutter (66000 us): picture 1 -> 74
SELFTEST: ok: gain 1.0 (the camera reports 1.00): picture 74 -> 9
SELFTEST: ok: automatic exposure again: brightness 64
SELFTEST: ok: manual white balance red 4.00 blue 0.50: share of red in the picture 0.47 -> 0.99
SELFTEST: ok: automatic white balance again: share of red 0.48
SELFTEST: ok: zoom 2.5x accepted by the camera
SELFTEST: ok: photo /tmp/photo_20261208_150425.jpg, 3.8 MB, 3280x2464
SELFTEST: ok: the live picture continues after the photo
SELFTEST: PASSED
```

## What was not tested

* A finger on a touch screen: none was connected. The self test sends
  touch events through Flutter's normal hit test.
* Exposure compensation, metering modes, the white balance presets,
  contrast and sharpness are set without a check of their effect; zoom was
  seen in a screenshot, not measured.
* Autofocus: the IMX219 has a fixed lens, so the app has no focus controls.
* A Raspberry Pi 4 and other cameras.

## Files

* [lib/main.dart](lib/main.dart): the panel
* [lib/frame_stats.dart](lib/frame_stats.dart): histogram and colour of a
  frame
* [lib/self_test.dart](lib/self_test.dart): the self test
* [../picam_demo_kit](../picam_demo_kit): live picture, buttons, self test
  driver and deploy script shared by the examples
