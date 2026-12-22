# flutter_pi_timelapse

A time-lapse studio for a touch screen on
[flutter-pi](https://github.com/ardera/flutter-pi), with the Raspberry Pi
camera from dart_picam:

1. **Setup.** Over the live picture: a photo every 1 s to 1 min, 30 to 600
   photos, and the speed of the film. The app says how long the recording
   takes and how long the film will be.
2. **Recording.** The last photo, a progress bar and the time left.
   *Finish now* ends it early and keeps what was taken.
3. **Film.** The photos play on the screen as the film. Another speed can
   be chosen afterwards; *New film* starts over.

Photos and film are saved in `~/timelapse/<date_time>/`: `frame-0001.jpg`,
… and `timelapse.avi`.

## 🎞️ The film is Motion JPEG in an AVI file

The H.264 encoder of dart_picam records the live camera, it cannot encode
photos. The film is therefore written by the app itself
([avi_writer.dart](../picam_demo_kit/lib/src/avi_writer.dart), pure Dart):
the JPEG photos are put into an AVI file as they are. That takes a moment
even for hundreds of photos and loses no quality, but the file is as large
as the photos together, and not every player reads it. VLC, mpv and ffmpeg
do. For an MP4, on a computer with ffmpeg:

```bash
ffmpeg -i timelapse.avi -c:v libx264 -pix_fmt yuv420p timelapse.mp4
```

A film can be 2 GB at most, about 3000 photos of 1920x1080, and ends there.

## 🏗️ Getting it running

Tested on a Raspberry Pi 3 Model B+ with an IMX219 camera and a 1920x1080
HDMI display, built with Flutter 3.50.2 and flutterpi_tool 0.14.0 on a Mac;
later also on a Raspberry Pi 4 Model B without a display and with two USB
webcams, see the self test.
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
cd flutter_pi_timelapse
./flutter-pi --release .
```

| Variable | Meaning | Default |
|---|---|---|
| `PICAM_DEMO_PHOTO_SIZE` | size of the photos and the film | `1920x1080` |
| `PICAM_DEMO_FRAMES` | an extra choice for the number of photos | none |
| `PICAM_DEMO_ROTATE` | `180` for a camera mounted upside down | off |
| `PICAM_DEMO_CAMERA` | number of the camera, e.g. `1` for a USB webcam beside a Pi camera | `0` |
| `PICAM_DEMO_DIR` | where the films are saved | `~/timelapse` |

## Good to know

* **Timing.** Photos are taken by the clock: a slow photo does not shift
  the following ones. On the Raspberry Pi 3 a photo of 1920x1080 takes
  0.37 s while the live picture runs, and six photos one second apart were
  at most 12 ms off. On the Raspberry Pi 4 a photo takes 0.25 to 0.35 s,
  and 30 photos one second apart were at most 99 ms off.
* **A USB webcam is slower**, because it is restarted for every photo: a
  photo takes 1.3 s with a Microsoft LifeCam HD-3000 and 2.6 s with a
  Logitech C270. With a shorter interval the photos follow each other
  without a pause, and the recording takes longer than announced. The
  photos are as large as the webcam allows, 1280x720 with these two.
* **Exposure and white balance are automatic** for every photo. When the
  light changes, the film can flicker. Fixed settings as in
  [flutter_pi_camera_controls](../flutter_pi_camera_controls) would avoid
  that; this app has no switch for it.
* **Disk space.** A photo of 1920x1080 had 0.4 to 0.7 MB here, and the
  film needs the same again. Nothing deletes old films.
* **Playing on the screen** decodes the photos at 640 pixels width. When
  the Pi is too slow for the chosen speed, photos are left out and the
  film keeps its speed; the AVI file has all of them.

## Self test

```bash
cd flutter_pi_timelapse
PICAM_DEMO_SELFTEST=/tmp/tl.png PICAM_DEMO_FRAMES=6 PICAM_DEMO_DIR=/tmp/tl \
  ./flutter-pi --release .
```

The app records a film of six photos with touch events, checks photos,
timing and the film, changes its speed, and records a second film that it
ends early:

```
SELFTEST: camera imx219, photos 1920x1080
SELFTEST: ok: live picture at 30.0 fps
SELFTEST: ok: chosen: a photo every second, 6 photos, 12 fps
SELFTEST: ok: tap on Start begins the recording
SELFTEST: ok: 6 photos saved, the first is 1920x1080, 639 KB
SELFTEST: ok: photos 374, 1368, 2362, 3374, 4371, 5378 ms after the start: at most 12 ms off the interval; the camera needed 374, 367, 361, 373, 370, 377 ms each
SELFTEST: ok: film /tmp/tl/20261208_150704/timelapse.avi: 6 frames, 12.0 fps, 1920x1080, 3.9 MB
SELFTEST: ok: the film plays on the screen: 36 frames shown, 2 left out in 3 s at 12 fps
SELFTEST: ok: tap on 24 fps writes the film again: 6 frames, 24.0 fps, 1920x1080, 3.9 MB
SELFTEST: ok: tap on New film returns to the setup
SELFTEST: ok: Finish now after 2 of 30 photos: 2 frames, 24.0 fps, 1920x1080, 1.3 MB
SELFTEST: PASSED
```

The film of this run was copied to a Mac, where ffprobe read it as Motion
JPEG, 1920x1080, six frames, and ffmpeg decoded it without errors.

On the Raspberry Pi 4 the test passed with films of 6 and of 30 photos.
With `PICAM_DEMO_SELFTEST_TOUCH` its nine taps came from a virtual touch
screen through flutter-pi and arrived at their places, see
[picam_demo_kit](../picam_demo_kit).

With a USB webcam (`PICAM_DEMO_CAMERA=1 PICAM_DEMO_PHOTO_SIZE=1280x720`)
the test passes with the LifeCam HD-3000. With the Logitech C270 one check
fails: the photos are 2.6 s apart instead of one second.

## What was not tested

* A finger on a real touch screen: none was connected. The taps came from
  the self test or from a virtual touch screen.
* A long recording: the longest one here had six photos. Hours of
  recording, a full disk and the 2 GB limit were not tried.
* Playing the film in players other than ffmpeg.
* Pi cameras other than the IMX219, and a Raspberry Pi 5.

## Files

* [lib/main.dart](lib/main.dart): the three screens and the recording
* [lib/self_test.dart](lib/self_test.dart): the self test
* [../picam_demo_kit](../picam_demo_kit): live picture, film writer, film
  player, buttons, self test driver and deploy script shared by the
  examples
