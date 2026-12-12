# flutter_pi_code_reader

A kiosk that reads QR codes and barcodes, for a touch screen on
[flutter-pi](https://github.com/ardera/flutter-pi), with a camera from
dart_picam and [zxing_lib](https://pub.dev/packages/zxing_lib), the port of
ZXing to Dart:

1. **Live picture.** Hold a code in front of the camera. The code that was
   read is outlined, and the frame of the picture flashes green.
2. **Card.** What the code is and what it holds: a Wi-Fi network with name,
   security and password, a web address, a contact, an e-mail, a phone
   number, a text message, a place, a calendar entry, a product number, a
   book (ISBN), another link or plain text.
3. **Last scans.** The newest first; a tap shows one on the card again,
   *Clear* empties the list.

zxing_lib is pure Dart, so the app needs no native library besides
`libpicam.so`, and nothing is built on the Pi.

What a code holds is shown on the screen only. It is not saved and not
printed to the log.

## Which codes, and how to hold them

| Format | Looked for | Where and how |
|---|---|---|
| QR code | yes | anywhere in the picture, at any angle |
| PDF417 | yes | anywhere, lying roughly straight |
| Data Matrix | yes | the code has to cover the middle of the picture; not turned by about 45° |
| EAN-13, EAN-8, UPC-A, UPC-E | yes | across the middle of the picture, along one of its sides |
| Code 128, Code 93 | yes | as the product barcodes |
| Code 39, ITF, Codabar | yes | as the product barcodes; shown when two scans in a row agree |
| Aztec | only with `PICAM_DEMO_FORMATS` | in the middle of the picture, lying straight |

The corner marks in the live picture show the middle, the line the place a
barcode has to cross. A barcode may be held upright: after the lines from
left to right the reader tries the same from top to bottom.

The thinnest line of a code needs about two pixels in the picture, three
for a QR code. By calculation, an EAN-13 barcode in normal print (37 mm
wide, 0.33 mm per line) has two pixels per line at 17 cm from a Raspberry
Pi camera v2 (62° wide) at 1280x960. This was not tried with a real code.

## How it reads

* [lib/code_reader.dart](lib/code_reader.dart): every frame of the camera
  that the reader is free for is copied and scanned in an isolate of its
  own, so the live picture keeps its 30 frames per second while a scan
  takes 150 ms.
* zxing_lib looks for barcodes along 15 lines of the picture, and for the
  corner patterns of a QR code along one line in every few. A code is not
  read in every picture. Each scan therefore leaves out a few lines at the top
  of the picture, other ones in each of four scans, which moves the lines
  that are looked at. A code that is held in front of the camera is read in
  one of the next pictures.
* [lib/scan_log.dart](lib/scan_log.dart): a code that stays in front of the
  camera is one scan; it counts again when it was away for three seconds.
  Code 39, ITF and Codabar have no check that deserves the name, and a
  pattern in the picture is now and then taken for one of them: such a code
  is believed when the next scan reads it again.
* [lib/code_content.dart](lib/code_content.dart): the text of a code is
  taken apart by the parsers that come with zxing_lib.

### How often a code is read

Measured with drawn pictures of 1280x960, as a camera sees a code: on a
white label on a grey table, at a random place around the middle, 2.2 to
4.5 pixels per thinnest line (3 to 7 for a QR code), softened once or twice,
with noise. Barcodes turned by up to 6°, QR codes by any angle.

| Format | Read in the first scan | Read within four scans | Read wrongly |
|---|---|---|---|
| QR code | 51 of 60 | 54 of 60 | 0 |
| PDF417 | 54 of 60 | 54 of 60 | 0 |
| EAN, UPC | 45 of 60 | 51 of 60 | 0 |
| Code 128, Code 93 | 40 of 60 | 45 of 60 | 0 |
| Code 39, ITF, Codabar | 50 of 60 | 52 of 60 | 0 |

Data Matrix in the middle of the picture: 60 of 64 at 0° to 30°, 60° to
90° and 200°, 0 of 16 at 45° and 135°, and 0 of 8 away from the middle.
Aztec in the middle: 10 of 16 at 0° and 90°, 1 of 64 at other angles. That
is why Aztec is not looked for by default.

`flutter test` repeats a part of this with lower limits.

## 🏗️ Getting it running

Tested on a Raspberry Pi 4 Model B with an IMX219 camera and two USB
webcams, built with Flutter 3.50.3 and flutterpi_tool 0.14.0 on a Mac.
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
cd flutter_pi_code_reader
./flutter-pi --release .
```

| Variable | Meaning | Default |
|---|---|---|
| `PICAM_DEMO_SCAN_SIZE` | size of the picture that is shown and scanned; a smaller one is scanned faster, a larger one reads smaller codes | `1280x960` |
| `PICAM_DEMO_FORMATS` | the formats to look for, e.g. `qr,ean13,ean8,upca,upce`; fewer are faster. Names: `qr`, `datamatrix`, `aztec`, `pdf417`, `ean13`, `ean8`, `upca`, `upce`, `code128`, `code39`, `code93`, `itf`, `codabar` | all but `aztec` |
| `PICAM_DEMO_MIRROR` | `1` shows the picture as a mirror does, for a camera that looks at the person in front of the screen | off |
| `PICAM_DEMO_ROTATE` | `180` for a camera mounted upside down | off |
| `PICAM_DEMO_CAMERA` | number of the camera, e.g. `1` for a USB webcam beside a Pi camera | `0` |

## 🔬 Measured on a Raspberry Pi 4 Model B

| | Live picture | Scans per second | One scan |
|---|---|---|---|
| Pi camera, 1280x960, all formats but Aztec | 30 fps | 5.7 | 157 ms |
| Pi camera, 1280x960, `qr,ean13,ean8,upca,upce` | 30 fps | 9.7 | 87 ms |
| Pi camera, 640x480 | 30 fps | 15 | 49 ms |
| Pi camera, 1920x1080 | 24 fps | 3.6 | 256 ms |
| Logitech C270, 1280x960 | 15 fps | 5.2 | 155 ms |
| Microsoft LifeCam HD-3000, 1280x720 | 15 fps | 7.5 | 116 ms |

The time of a scan is its grey picture (13 ms at 1280x960) and the search,
in the reader isolate. A picture with a barcode in it is done after 15 to
30 ms, because barcodes are looked for first. Timed alone, without the
app, a picture of 1280x960 without a code takes 132 ms, 53 ms of them for
PDF417. The webcams ran at 15 fps in the light of that day.

## Self test

```bash
cd flutter_pi_code_reader
PICAM_DEMO_SELFTEST=/tmp/code.png ./flutter-pi --release .
```

There is no code in front of the camera on command. The reader is checked
with drawn pictures of codes, which go the way of a frame of the camera;
before and after, the camera is scanned as it is:

```
SELFTEST: camera imx219, looking for QR code, Data Matrix, PDF417, EAN-13, EAN-8, UPC-A, UPC-E, Code 128, Code 39, Code 93, ITF, Codabar
SELFTEST: ok: live picture of 1280x960 at 29.8 fps, 5.7 scans per second, 157 ms each
SELFTEST: the camera sees no code
SELFTEST: ok: QR code: read in scan 1 of its picture as "Wi-Fi network", 67 ms
SELFTEST: ok: the card shows the Wi-Fi network with its name, security and password
SELFTEST: ok: QR code: read in scan 2 of its picture as "Web address", 100 ms
SELFTEST: ok: QR code: read in scan 1 of its picture as "Contact", 99 ms
SELFTEST: ok: Data Matrix: read in scan 1 of its picture as "Text", 70 ms
SELFTEST: ok: PDF417: read in scan 1 of its picture as "Text", 121 ms
SELFTEST: ok: EAN-13: read in scan 1 of its picture as "Product number", 24 ms
SELFTEST: ok: EAN-13: read in scan 1 of its picture as "Book (ISBN)", 31 ms
SELFTEST: ok: EAN-8: read in scan 2 of its picture as "Product number", 15 ms
SELFTEST: ok: UPC-A: read in scan 1 of its picture as "Product number", 30 ms
SELFTEST: ok: UPC-E: read in scan 1 of its picture as "Product number", 14 ms
SELFTEST: ok: Code 128: read in scan 1 of its picture as "Text", 14 ms
SELFTEST: ok: Code 93: read in scan 1 of its picture as "Text", 23 ms
SELFTEST: ok: Code 39: read in scan 2 of its picture as "Text", 23 ms
SELFTEST: ok: ITF: read in scan 2 of its picture as "Text", 21 ms
SELFTEST: ok: Codabar: read in scan 2 of its picture as "Text", 14 ms
SELFTEST: ok: EAN-13 held upright: read in scan 1 of its picture as "Product number", 128 ms
SELFTEST: ok: the decoder failed 0 times in 49 scans
SELFTEST: ok: the same code again is read and is not a new scan: 16 scans in the list
SELFTEST: ok: a tap on the third scan of the list shows it on the card
SELFTEST: ok: Clear empties the list and the card
SELFTEST: ok: the camera is scanned again: 29.9 fps, 6.0 scans per second
SELFTEST: PASSED
```

With `PICAM_DEMO_SELFTEST_CAMERA=30` the test then waits 30 seconds for
codes held in front of the camera. It prints the format, the kind and the
length of what it read, not the content.

`flutter test` on the development machine checks the reader with the same
drawn pictures, the content kinds and the rules of the list.

## What was not tested

* **A real code in front of the camera.** Every reading in the numbers
  above is of a drawn picture, which is cleaner than a real one: flat,
  evenly lit, no glare, no fold, no finger over the code. How well printed
  codes and codes on a phone screen are read is not known.
* A code seen at a slant, a curved one (a bottle) and a damaged one.
* A finger on a touch screen and a real display: the app ran with the dummy
  display of flutter-pi at 1280x720 and 800x480. With
  `PICAM_DEMO_SELFTEST_TOUCH` the taps of the self test came from a virtual
  touch screen through flutter-pi and arrived at their places (see
  [picam_demo_kit](../picam_demo_kit)); no real panel was connected.
* A Raspberry Pi 3 and a Pi 5. The scans are done by one core, so a Pi 3
  will scan less often.

## Files

* [lib/main.dart](lib/main.dart): the screen
* [lib/code_reader.dart](lib/code_reader.dart): the decoder and its isolate
* [lib/scan_log.dart](lib/scan_log.dart): which code is a new scan
* [lib/code_content.dart](lib/code_content.dart): what a code holds
* [lib/test_codes.dart](lib/test_codes.dart): draws codes as a camera sees
  them, with the writers of zxing_lib
* [lib/self_test.dart](lib/self_test.dart): the self test
* [../picam_demo_kit](../picam_demo_kit): live picture, buttons, self test
  driver and deploy script shared by the examples
