# flutter_pi_scanner

A document scanner for a touch screen on
[flutter-pi](https://github.com/ardera/flutter-pi), with the Raspberry Pi
camera from dart_picam and OpenCV
([dartcv4](https://pub.dev/packages/dartcv4)):

1. **Live picture.** OpenCV looks for a page and draws its outline.
2. **Scan** takes a photo at the full resolution of the sensor, finds the
   page in it, cuts it out and makes it a rectangle, also when the camera
   looks at it at an angle.
3. **Review.** The result in *Colour*, *Grey* (contrast stretched) or
   *Black & white* (every pixel against its neighbourhood, which removes
   shadows); then *Save* or *Discard*.

Scans are saved as JPEG in `~/scans`. Without a page in the picture the
whole photo is saved, and the app says so.

## How the page is found

[lib/document_finder.dart](lib/document_finder.dart), on a copy of the
picture 320 pixels wide (640 for the photo):

1. grey, blur, Canny edges, dilate to close gaps;
2. the largest outline that `approxPolyDP` reduces to four corners, is
   convex and covers at least 12 % of the picture;
3. if the edges give none: the border between bright and dark (Otsu
   threshold), but only when both sides differ by at least 60 of 255 — a
   bright page on a dark table;
4. a page must lie inside the picture and have corners between 50 and
   130 degrees.

Rule 3 and 4 came from a test: without them a brighter patch of a white
ceiling was marked as a page.

The page is then mapped to a rectangle with `getPerspectiveTransform` and
`warpPerspective`; its size comes from the longer of the opposite edges.
The outermost pixels are cut off, where the table shows through.

The app works best with a page that contrasts with what it lies on, and
that is completely in the picture.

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
cd flutter_pi_scanner
./flutter-pi --release .
```

| Variable | Meaning | Default |
|---|---|---|
| `PICAM_DEMO_PHOTO_SIZE` | size of the photo, e.g. `1920x1440` | the sensor |
| `PICAM_DEMO_ROTATE` | `180` for a camera mounted upside down | off |
| `PICAM_DEMO_CAMERA` | number of the camera, e.g. `1` for a USB webcam beside a Pi camera | `0` |
| `PICAM_DEMO_DIR` | where the scans are saved | `~/scans` |

## 🔬 Measured

| | Raspberry Pi 3 Model B+ | Raspberry Pi 4 Model B |
|---|---|---|
| Live picture (640x480) | 30 fps | 30 fps |
| Looking for the page in a frame (every third frame) | 5 ms | 4 ms |
| Photo of 3280x2464 | 1.1 s | 0.5 s |
| Scan of that photo without a page (decode, search, JPEG) | 0.8 s | 0.4 s |
| Scan of a 1600x1200 photo with a page (decode, search, straighten, JPEG) | 0.2 s | 0.08 s |

## Self test

```bash
cd flutter_pi_scanner
PICAM_DEMO_SELFTEST=/tmp/scan.png PICAM_DEMO_DIR=/tmp/scans ./flutter-pi --release .
```

There is no page under the camera on command. The page finder is checked
with a drawn photo, a white page with dark lines seen at an angle on a
dark table, which goes the way of a real photo. Then the camera scans what
it sees:

```
SELFTEST: camera imx219, OpenCV 4.12.0
SELFTEST: ok: live picture at 30.0 fps, looking for a page takes 4.8 ms (every third frame)
SELFTEST: the camera sees no page in the live picture
SELFTEST: ok: drawn photo of 1600x1200: page found, corners at most 0.33 % of the picture off, in 193 ms
SELFTEST: ok: straightened to 940x728 (expected about 940x728)
SELFTEST: ok: the dark table is gone: mean brightness 221 of 255 (the photo had 116)
SELFTEST: ok: tap on Black & white scans the same photo again: mean brightness 232, 52 KB instead of 52 KB
SELFTEST: ok: Discard deletes the file and returns to the live picture
SELFTEST: ok: photo in 1133 ms, scan in 758 ms: no page, the whole photo, 3280x2464, 1.7 MB
SELFTEST: ok: Save keeps /tmp/scans/scan_20261208_152210.jpg
SELFTEST: ok: the live picture runs again
SELFTEST: PASSED
```

The test also passes on the Raspberry Pi 4, with the IMX219 camera and
with two USB webcams (`PICAM_DEMO_CAMERA=1`): a Logitech C270 takes its
photo of 1280x960 in 2.3 s, a Microsoft LifeCam HD-3000 one of 1280x800 in
1.7 s. With `PICAM_DEMO_SELFTEST_TOUCH` the five taps of the test came from
a virtual touch screen through flutter-pi and arrived at their places, see
[picam_demo_kit](../picam_demo_kit).

## What was not tested

* **A real page.** Everything about finding a page was tested with the
  drawn photo, which is cleaner than a real one: even light, sharp edges,
  no shadow of the camera, no curled paper. How well real pages are found,
  and how often something else is taken for a page, is not known.
* The search by brightness (step 3 above): the drawn page was found by its
  edges.
* Whether text in a scan is readable: at 3280x2464 an A4 page that fills
  the picture has about 280 pixels per inch; the IMX219 has a fixed focus
  and is not sharp at short distances.
* A finger on a real touch screen: none was connected. The taps came from
  the self test or from a virtual touch screen.
* Pi cameras other than the IMX219, and a Raspberry Pi 5.

## Files

* [lib/main.dart](lib/main.dart): the two screens
* [lib/document_finder.dart](lib/document_finder.dart): finding,
  straightening and saving the page, in a background isolate
* [lib/self_test.dart](lib/self_test.dart): the self test
* [../picam_demo_kit](../picam_demo_kit): live picture, buttons, self test
  driver and deploy script shared by the examples
