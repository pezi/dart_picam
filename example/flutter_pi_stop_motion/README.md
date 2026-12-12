# flutter_pi_stop_motion

A stop-motion animator for a touch screen on
[flutter-pi](https://github.com/ardera/flutter-pi), with the Raspberry Pi
camera from dart_picam. Take a photo, move the figures a little, take the
next one:

* **The previous photo shines through the live picture** (onion skin), so
  you see how far things were moved. The layers button switches it off.
* **Film strip** with all photos; **Undo** removes the last one.
* **Play** shows the film on the screen at 6, 8, 12 or 24 frames per
  second.
* **Save film** writes the photos as `film.avi`; **New** starts another
  film after a second tap.

Photos and film are saved in `~/stopmotion/<date_time>/`.

The film is Motion JPEG in an AVI file, written by the app itself; see
[flutter_pi_timelapse](../flutter_pi_timelapse#-the-film-is-motion-jpeg-in-an-avi-file)
for why, which players read it and how to make an MP4 of it.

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
cd flutter_pi_stop_motion
./flutter-pi --release .
```

| Variable | Meaning | Default |
|---|---|---|
| `PICAM_DEMO_PHOTO_SIZE` | size of the photos and the film | `1280x720` |
| `PICAM_DEMO_ROTATE` | `180` for a camera mounted upside down | off |
| `PICAM_DEMO_CAMERA` | number of the camera, e.g. `1` for a USB webcam beside a Pi camera | `0` |
| `PICAM_DEMO_DIR` | where the films are saved | `~/stopmotion` |

## Good to know

* The live picture has the shape of the photos, so the previous photo lies
  exactly on it. On a screen of another shape both are cropped the same
  way.
* A photo takes 0.3 s on the Raspberry Pi 3 and 0.23 to 0.32 s on the
  Raspberry Pi 4; the live picture stays at 30 fps with the previous photo
  over it. A USB webcam is restarted for every photo: 1.3 s with a
  Microsoft LifeCam HD-3000, 2.3 s with a Logitech C270.
* Undo deletes the file of the photo. *New* does not delete anything: the
  photos of the old film stay in their directory.
* Photos that were removed leave gaps in the file numbers; the film
  contains the photos of the strip, in its order.
* Exposure and white balance are automatic for every photo, so the
  brightness can change a little from photo to photo.

## Self test

```bash
cd flutter_pi_stop_motion
PICAM_DEMO_SELFTEST=/tmp/sm.png PICAM_DEMO_DIR=/tmp/sm ./flutter-pi --release .
```

```
SELFTEST: camera imx219, photos 1280x720
SELFTEST: ok: live picture at 30.0 fps, nothing over it yet
SELFTEST: ok: 5 photos of 1280x720, the camera needed 302, 291, 293, 291, 291 ms
SELFTEST: ok: the last photo lies over the live picture
SELFTEST: ok: live picture with the photo over it at 30.0 fps
SELFTEST: ok: tap on the layers button takes it away
SELFTEST: ok: Undo removes photo 5 and deletes its file
SELFTEST: ok: the next photo gets a new file name
SELFTEST: ok: tap on Play starts the film
SELFTEST: ok: the film of 5 photos at 6 fps played: 5 shown, 0 left out; the live picture is back
SELFTEST: ok: film /tmp/sm/20261208_151159/film.avi: 5 frames, 6.0 fps, 1280x720, 1.2 MB
SELFTEST: ok: one tap on New only asks
SELFTEST: ok: the second tap starts a new film; the old photos stay on the disk
SELFTEST: PASSED
```

The film of a run was copied to a Mac, where ffprobe read it as Motion
JPEG, 1280x720, five frames, and ffmpeg decoded it without errors.

The test also passes on the Raspberry Pi 4, with the IMX219 camera and
with each of the two webcams (`PICAM_DEMO_CAMERA=1`; their live picture
has 15 fps). With `PICAM_DEMO_SELFTEST_TOUCH` its 14 taps came from a
virtual touch screen through flutter-pi and arrived at their places, see
[picam_demo_kit](../picam_demo_kit).

## What was not tested

* A finger on a real touch screen: none was connected. The taps came from
  the self test or from a virtual touch screen.
* Whether the previous photo really lies pixel for pixel on the live
  picture: nothing was moved in front of the camera, and a still scene
  looks right either way.
* Films of more than five photos, and scrolling a long film strip.
* Pi cameras other than the IMX219, and a Raspberry Pi 5.

## Files

* [lib/main.dart](lib/main.dart): the app
* [lib/self_test.dart](lib/self_test.dart): the self test
* [../picam_demo_kit](../picam_demo_kit): live picture, film writer, film
  player, buttons, self test driver and deploy script shared by the
  examples
