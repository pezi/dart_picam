# flutter_pi_motion_camera

A camera that records by itself, for
[flutter-pi](https://github.com/ardera/flutter-pi): OpenCV watches the
live picture of the Raspberry Pi camera from dart_picam, and when
something moves an H.264 video is recorded until it is quiet again. For a
bird feeder, a door, a 3D printer.

* **Watching / Recording / Standby** and a bar that shows how much of the
  picture moves, with a mark where a recording starts.
* **Sensitivity**: low, medium, high (5 %, 2 %, 0.8 % of the picture).
* **Clips** are listed with a still picture, time, length and size. A tap
  shows the still picture large, with *Delete*.

A clip is three files in `~/motion_clips`: `clip_<date_time>.mp4`
(1280x720, 30 fps), `.jpg` (the frame that started it, 640x480) and
`.json` (start, length, frames).

## How it decides

* **Motion** is the share of pixels that differ between two successive
  frames, after shrinking to 160x120, grey and blur
  ([lib/motion_detector.dart](lib/motion_detector.dart), the detector of
  [flutter_pi_slideshow](../flutter_pi_slideshow)). It takes 2 ms per
  frame on a Raspberry Pi 3, so every frame is looked at.
* **A recording starts** after three frames in a row with enough motion,
  and **ends** when nothing moved for 4 seconds, or after 60 seconds
  ([lib/motion_trigger.dart](lib/motion_trigger.dart), pure Dart with unit
  tests). For 2 seconds after a recording motion is ignored.
* **At most 200 clips** are kept, and 200 MB of the disk stay free; older
  clips are deleted for that, so that an unattended camera does not fill the
  disk. When other files fill it, no clip is deleted and nothing is recorded.

It reacts to anything that changes the picture: also to light that is
switched on, to a cloud passing the sun, and to noise in a dark room at
high sensitivity.

## 🏗️ Getting it running

Tested on a Raspberry Pi 3 Model B+ with an IMX219 camera and a 1920x1080
HDMI display, built with Flutter 3.50.2 and flutterpi_tool 0.14.0 on a Mac;
later also on a Raspberry Pi 4 Model B without a display and with two USB
webcams, see the self test.
The setup is the one of
[flutter_pi_face_detection](../flutter_pi_face_detection): packages and a
Dart SDK on the Pi for `libdartcv.so`.

```bash
# in the root of dart_picam: copies the package and builds libpicam.so
tool/deploy.sh user@raspberry

# in this directory; PICAM_CPU=pi3 for a Raspberry Pi 3, the default is pi4
./deploy.sh user@raspberry
```

On the Pi:

```bash
cd flutter_pi_motion_camera
./flutter-pi --release .
```

| Variable | Meaning | Default |
|---|---|---|
| `PICAM_DEMO_QUIET` | seconds without motion that end a clip | 4 |
| `PICAM_DEMO_MAX_LENGTH` | longest clip in seconds | 60 |
| `PICAM_DEMO_MAX_CLIPS` | clips kept | 200 |
| `PICAM_DEMO_MIN_FREE_MB` | megabytes of the disk that stay free, `0` for no limit | 200 |
| `PICAM_DEMO_ROTATE` | `180` for a camera mounted upside down | off |
| `PICAM_DEMO_CAMERA` | number of the camera, e.g. `1` for a USB webcam beside a Pi camera | `0` |
| `PICAM_DEMO_DIR` | where the clips are saved | `~/motion_clips` |

## Good to know

* **The clip starts after the motion**, not before it: the first recording
  began 139 ms after the third moving frame, later ones 45 ms, because the
  camera stays in its video mode. What happened before is not in the clip;
  only the still picture shows the moment itself.
* **The videos are not played on the screen.** The app has no video
  player; copy the files and play them elsewhere.
* The live picture keeps its 30 fps while recording.

## Self test

```bash
cd flutter_pi_motion_camera
PICAM_DEMO_SELFTEST=/tmp/mc.png PICAM_DEMO_QUIET=2 PICAM_DEMO_DIR=/tmp/mc \
  ./flutter-pi --release .
```

Nobody moves in front of the camera on command. The self test therefore
tells the app that 20 % of the picture moves, and checks what follows; the
detector is checked with drawn pictures:

```
SELFTEST: camera imx219, OpenCV 4.12.0, a clip ends after 2 s without motion
SELFTEST: ok: live picture at 30.0 fps, motion detection 1.99 ms per frame
SELFTEST: ok: OpenCV: a disc that stays gives 0.0, one that moves 14.8 % of the picture around x 0.45
SELFTEST: ok: motion starts a recording after 139 ms; still picture 640x480
SELFTEST: ok: it ends 2233 ms after the motion: 7.5 s, 225 frames, 4.2 MB
SELFTEST: ok: the live picture ran on: 30.0 fps
SELFTEST: ok: second recording after 45 ms: 3.0 s, 90 frames, 1.7 MB
SELFTEST: ok: tap on a clip opens it
SELFTEST: ok: Delete removes the clip and its three files
SELFTEST: ok: in standby motion starts nothing
SELFTEST: ok: watching again, sensitivity high: 0.8 % of the picture
SELFTEST: the room for 5 s: at most 0.00 % of the picture moved, no recording
SELFTEST: PASSED
```

The second clip was copied to a Mac, where ffprobe read it as H.264,
1280x720, 90 frames in 3.0 s, and ffmpeg decoded it without errors.

The test also passes on the Raspberry Pi 4: motion detection takes 1.0 ms
per frame there, the first recording began 98 ms after the motion and the
second 31 ms; both clips were decoded on a Mac without errors. With
`PICAM_DEMO_SELFTEST_TOUCH` its five taps came from a virtual touch screen
through flutter-pi and arrived at their places, see
[picam_demo_kit](../picam_demo_kit).

With a USB webcam (`PICAM_DEMO_CAMERA=1`; a Logitech C270 and a Microsoft
LifeCam HD-3000) the test passes too. Live picture and clips have the
15 fps these webcams chose, and the first recording began 0.17 and 0.28 s
after the motion.

## What was not tested

* **A recording started by real motion.** In the test the camera looked at
  a ceiling where nothing moved. That the detector sees real movement is
  known from the slideshow example, but the thresholds here are first
  guesses.
* Hours of watching, many clips, the limit of 200 clips, a full disk.
* A finger on a real touch screen: none was connected. The taps came from
  the self test or from a virtual touch screen.
* Pi cameras other than the IMX219, and a Raspberry Pi 5.

## Files

* [lib/main.dart](lib/main.dart): the screen and the recording
* [lib/motion_detector.dart](lib/motion_detector.dart): motion with OpenCV
* [lib/motion_trigger.dart](lib/motion_trigger.dart): when to start and
  stop
* [lib/clips.dart](lib/clips.dart): the files of a clip
* [lib/self_test.dart](lib/self_test.dart): the self test
* [../picam_demo_kit](../picam_demo_kit): live picture, buttons, self test
  driver and deploy script shared by the examples
