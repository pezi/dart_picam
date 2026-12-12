# flutter_pi_slideshow

A slideshow for [flutter-pi](https://github.com/ardera/flutter-pi) that is
controlled by hand movements. Ten landscape photos from
[Unsplash](https://unsplash.com) fill the screen; the small live picture of
the Raspberry Pi camera in the lower left corner (dart_picam) is watched by
OpenCV ([dartcv4](https://pub.dev/packages/dartcv4)) for motion.

| Hand movement | Key | Effect |
|---|---|---|
| swipe left | → | next photo |
| swipe right | ← | previous photo |
| swipe up | space, ↑ | pause or resume the automatic advance (every 8 s) |

The camera picture is mirrored, so the hand moves in it the way you see it.
The yellow line in it is the movement being followed; a green arrow shows a
recognised swipe. After a swipe the camera is ignored for one second, so
that the hand can go back.

Photos change with a fragment shader: a soft, wavy edge wipes across the
screen in the direction of the swipe, the old photo zooms away and the edge
glows ([shaders/transition.frag](shaders/transition.frag)).

## 🏗️ Getting it running

The setup is the one of
[flutter_pi_face_detection](../flutter_pi_face_detection/README.md), which
describes it in detail: packages and a Dart SDK on the Pi, flutterpi_tool on
the development machine. Then:

```bash
# in the root of dart_picam: copies the package and builds libpicam.so
tool/deploy.sh user@raspberry

# in this directory; PICAM_CPU=pi3 for a Raspberry Pi 3, the default is pi4
./deploy.sh user@raspberry

ssh user@raspberry
cd flutter_pi_slideshow
./flutter-pi --release .
```

`deploy.sh` downloads the photos (`tool/fetch_photos.sh`), builds the app,
copies it to the Pi together with `libpicam.so` and `libdartcv.so`, and
writes the native assets manifest. `libdartcv.so` is built on the Pi by the
script of the face detection example, if it is not there yet.

On a Raspberry Pi 3 start it with a transition at half the resolution:

```bash
PICAM_DEMO_SHADER_SCALE=0.5 ./flutter-pi --release .
```

## Settings

Environment variables for `./flutter-pi`:

| Variable | Default | Meaning |
|---|---|---|
| `PICAM_DEMO_MIRROR` | `1` | `0`: do not mirror the camera picture |
| `PICAM_DEMO_ROTATE` | `0` | `180`: the camera is mounted upside down |
| `PICAM_DEMO_CAMERA` | `0` | number of the camera, e.g. `1` for a USB webcam beside a Pi camera |
| `PICAM_DEMO_INTERVAL` | `8` | seconds between photos, `0` switches the automatic advance off |
| `PICAM_DEMO_DISTANCE` | `0.3` | how far a swipe has to go, as a share of the picture |
| `PICAM_DEMO_MIN_AREA` | `0.015` | share of the picture that has to move to be noticed |
| `PICAM_DEMO_SHADER_SCALE` | `1` | resolution of the transition; `0.5` is faster and a little softer |
| `PICAM_DEMO_SHADER` | `1` | `0`: plain slide and cross-fade without the shader |

If left and right are swapped for your camera position, change
`PICAM_DEMO_MIRROR`; if up is down, set `PICAM_DEMO_ROTATE=180`.

## Troubleshooting

* **The screen stays dark and flutter-pi prints `drmModeAtomicCommit:
  Invalid argument`**: the console screen blanking (`consoleblank=` in
  `/boot/firmware/cmdline.txt`) had switched the display off. Seen on the
  Pi 3: the first start after that shows nothing, a second start works.
* Everything else: see the
  [face detection example](../flutter_pi_face_detection/README.md#troubleshooting).

## 🔬 How the hand is found

No neural network: the app looks for *movement*, not for hands.

1. Every camera frame (320x240, 30 per second) is wrapped in a `cv.Mat`
   without a copy, reduced to 160x120, converted to grey and blurred.
2. `absDiff` with the frame before and `threshold` leave the pixels that
   changed. `moments` gives their number and their centre.
   ([lib/motion_detector.dart](lib/motion_detector.dart))
3. The centres of successive frames form a track. When it covers 30 % of
   the picture within 0.8 s, clearly more in one direction than in the
   other, it is a swipe. Movements that are too small (noise), too large
   (light switched on, camera moved), too slow or interrupted are ignored.
   ([lib/swipe_tracker.dart](lib/swipe_tracker.dart), plain Dart with unit
   tests)

This takes 1.3 to 1.5 ms per frame on a Raspberry Pi 3, so it runs for
every frame on the main isolate.

The limits follow from the method: anything that moves across the picture
is a swipe, also a person walking past. The hand should cover a good part of
the picture, 20 to 50 cm in front of the camera.

## Measurements

Raspberry Pi 3 Model B+, IMX219 camera, 1920x1080 HDMI display, Flutter
3.50.2, flutterpi_tool 0.14.0:

| | Frames per second | Time to draw a frame |
|---|---|---|
| one photo with the camera picture | 30 | 14 to 24 ms |
| transition, shader at full resolution | 16 | 45 ms |
| transition, shader at half resolution | 31 | 30 ms |
| transition without shader | not counted | 31 ms |

The camera picture stays at 30 fps in all cases.

On a Raspberry Pi 4 Model B the self test passes as well. No display was
attached there, and the dummy display of flutter-pi does not wait for a
screen: drawing took 1.6 ms for a photo and 2.5 to 4.6 ms in the
transition at full resolution, which says how long the Pi 4 needs, not how
many frames a screen would show.

### What was not tested

* Swipes of a real hand. The self test checks the OpenCV part with
  synthetic frames of a moving disc and the swipe logic with unit tests;
  the distance and area thresholds are first guesses.
* A Raspberry Pi 4 with a screen.
* The look on the physical screen: only screenshots taken by the app
  itself were seen.

## Self test

```bash
cd flutter_pi_slideshow
PICAM_DEMO_SELFTEST=/tmp/slide.png ./flutter-pi --release .
```

The app measures the camera picture and the motion detector, sends synthetic
swipes through OpenCV, changes photos with them, saves three screenshots
(`slide.png`, `slide_transition.png`, `slide_next.png`), watches the live
camera for ten seconds and exits:

```
SELFTEST: camera imx219 3280x2464, OpenCV 4.12.0, transition shader
SELFTEST: showing one photo: 30.0 fps, 62 frames, build 0.5 ms, raster 14.0 ms (worst 14.1 ms)
SELFTEST: camera picture at 30.0 fps, motion detection 1.31 ms per frame
SELFTEST: synthetic swipes: Swipe.left, Swipe.right, Swipe.up, down: null
SELFTEST: transition back in 0.94 s, 30.8 fps: 44 frames, build 1.8 ms, raster 29.5 ms (worst 53.7 ms)
SELFTEST: 0 swipe(s) from the live camera in 10 s (0 expected if nothing moves in front of it), camera picture at 30.0 fps
SELFTEST: PASSED
```

The unit tests of the swipe logic run on the development machine with
`flutter test`.

## Photos

All photos are from Unsplash and free to use under the
[Unsplash License](https://unsplash.com/license). They are downloaded by
`tool/fetch_photos.sh` at 1920x1080 and are not part of this repository.

| # | Photographer | Photo |
|---|---|---|
| 1 | Bailey Zindel | <https://unsplash.com/photos/NRQV-hBF10M> |
| 2 | Pietro De Grandi | <https://unsplash.com/photos/T7K4aEPoGGk> |
| 3 | Johannes Plenio | <https://unsplash.com/photos/RwHv7LgeC7s> |
| 4 | Kalen Emsley | <https://unsplash.com/photos/Bkci_8qcdvQ> |
| 5 | Mark Harpur | <https://unsplash.com/photos/K2s_YE031CA> |
| 6 | pine watt | <https://unsplash.com/photos/2Hzmz15wGik> |
| 7 | John Fowler | <https://unsplash.com/photos/03Pv2Ikm5Hk> |
| 8 | Aniket Deole | <https://unsplash.com/photos/T-tOgjWZ0fQ> |
| 9 | Ken Cheung | <https://unsplash.com/photos/KonWFWUaAuk> |
| 10 | v2osk | <https://unsplash.com/photos/1Z2niiBPg5A> |

## Files

* [lib/main.dart](lib/main.dart): the page, keys, automatic advance, self test
* [lib/slideshow.dart](lib/slideshow.dart): photos and the transition
* [lib/motion_detector.dart](lib/motion_detector.dart): motion with OpenCV
* [lib/swipe_tracker.dart](lib/swipe_tracker.dart): motion to swipes
* [lib/camera_corner.dart](lib/camera_corner.dart): the small camera picture
* [lib/photos.dart](lib/photos.dart): the list of photos
* [shaders/transition.frag](shaders/transition.frag): the transition
