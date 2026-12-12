# flutter_pi_photobooth

A photobooth for a touch screen on
[flutter-pi](https://github.com/ardera/flutter-pi), with the Raspberry Pi
camera from dart_picam:

1. **Start.** The live picture fills the screen, mirrored. The guest picks
   one of five looks (each shown as a small live picture) and one photo or
   four.
2. **Countdown.** 3, 2, 1, "Smile!", flash. With four photos this repeats,
   and the photos taken so far appear in the corner.
3. **Review.** The photo, or the sheet of 2x2 photos, with *Send by e-mail*,
   *Take it again* and *Done*.
4. **E-mail.** The address is typed on an on-screen keyboard and the photo
   is sent as an attachment.

After 60 seconds without a touch the booth returns to the start and forgets
the address.

The layout is for landscape screens and scales with the screen height; it
was looked at in 800x480 and 1920x1080.

## 🏗️ Getting it running

Tested on a Raspberry Pi 3 Model B+ with an IMX219 camera, Raspberry Pi OS
based on Debian 13 (64-bit) and an HDMI display, built with Flutter 3.50.2
and flutterpi_tool 0.14.0 on a Mac; later also on a Raspberry Pi 4 Model B
without a display. There the self test passed with two USB webcams too
(`PICAM_DEMO_CAMERA=1`): their photos are 1280x720 and take 1.3 s
(Microsoft LifeCam HD-3000) or 2 s (Logitech C270), so a sheet of four is
ready after 17 or 21 s.

The setup is the one of
[flutter_pi_face_detection](../flutter_pi_face_detection): packages and a
Dart SDK on the Pi, flutterpi_tool on the development machine. OpenCV
(dartcv4) is used here to apply the look to the photo and to build the
sheet. Then:

```bash
# in the root of dart_picam: copies the package and builds libpicam.so
tool/deploy.sh user@raspberry

# in this directory; PICAM_CPU=pi3 for a Raspberry Pi 3, the default is pi4
./deploy.sh user@raspberry
```

Start it on the Pi:

```bash
cd flutter_pi_photobooth
./flutter-pi --release .
```

Without a mail account the booth works, and *Send by e-mail* is switched
off.

## ✉️ The mail account

The photos are sent through an SMTP server with an account of yours. Copy
[mail.example.json](mail.example.json) to `~/.config/photobooth/mail.json`
on the Pi and fill it in:

```bash
mkdir -p ~/.config/photobooth
cp mail.example.json ~/.config/photobooth/mail.json
chmod 600 ~/.config/photobooth/mail.json
```

| Entry | Meaning | Default |
|---|---|---|
| `host` | SMTP server | required |
| `port` | its port | 587, or 465 with `ssl` |
| `ssl` | `true`: encrypted from the first byte (port 465). `false`: STARTTLS (port 587) | `false` |
| `username`, `password` | the login; many providers want an app password here | none |
| `from` | address of the sender | `username` |
| `fromName` | name of the sender | Photobooth |
| `subject`, `text` | of the mail | English defaults |
| `timeoutSeconds` | time limit for sending | 40 |
| `allowInsecure` | `true` sends without encryption if the server offers none. Only for tests | `false` |

The password is in this file in plain text: keep it readable for the user
of the booth only, and use an account made for this purpose. The file is
read when the app starts.

To try the booth without an account, a mail server that accepts everything
and delivers nothing is included. With a Dart SDK and this directory on the
Pi:

```bash
dart run tool/fake_smtp.dart 2525 /tmp     # saves the attachments in /tmp
```

and as `mail.json`:

```json
{"host": "127.0.0.1", "port": 2525, "allowInsecure": true, "from": "booth@example.com"}
```

## ⌨️ The keyboard

flutter-pi has no on-screen keyboard, so the app brings its own, made for
e-mail addresses ([lib/email_keyboard.dart](lib/email_keyboard.dart), no
dependencies besides Flutter):

* lower-case letters, digits and `@ . - _ +`, in five rows of large keys
* endings typed with one tap: providers such as `@gmail.com` before the
  `@`, top-level domains such as `.com` after it (up to four at a time)
* keys that make no sense at the current position are dimmed: a second
  `@`, two dots in a row, `_` in the domain
* a key acts when the finger goes down, several fingers can type at once,
  and backspace repeats while it is held
* *Send* lights up when the address is complete

Addresses with capital letters work as typed in lower case; addresses with
other characters (umlauts, `!`, `'`) cannot be entered.

Existing packages were looked at first: flutter_onscreen_keyboard 0.4.7,
virtual_keypad 1.11.2 and virtual_keyboard_multi_language 1.1.2 allow
custom layouts, but are general keyboards with their own look and text
fields, and none says it was used on flutter-pi.

## Settings

Environment variables for `./flutter-pi`:

| Variable | Meaning | Default |
|---|---|---|
| `PICAM_DEMO_PHOTO_SIZE` | size of the photos | `1920x1080` |
| `PICAM_DEMO_PREVIEW_WIDTH` | width of the live picture | 640 |
| `PICAM_DEMO_ROTATE` | `180` for a camera mounted upside down | off |
| `PICAM_DEMO_CAMERA` | number of the camera, e.g. `1` for a USB webcam beside a Pi camera | `0` |
| `PICAM_DEMO_MIRROR` | `0`: live picture not mirrored | mirrored |
| `PICAM_DEMO_COUNTDOWN` | seconds before a photo | 3 |
| `PICAM_DEMO_IDLE` | seconds without a touch until the booth resets | 60 |
| `PICAM_DEMO_DIR` | where the photos are saved | `~/photobooth` |
| `PICAM_DEMO_MAIL` | the mail settings | `~/.config/photobooth/mail.json` |
| `PICAM_DEMO_ENDINGS` | one-tap endings, separated by commas | `@gmail.com,@outlook.com,@icloud.com,@gmx.at,.com,.at,.de,.net,.org` |
| `PICAM_DEMO_LAYOUT` | `qwertz` exchanges z and y | qwerty |

The live picture has the shape of the photo, so with the default the photo
shows what a 16:9 screen showed. On a screen of another shape the live
picture is cropped at the sides.

## Good to know

* **The photo is not mirrored.** The live picture is, like a mirror; the
  photo shows the guests as others see them, with readable writing.
* **Photos stay on the Pi**, in `~/photobooth`, also those that were not
  sent. *Take it again* deletes the photo, *Done* keeps it. Nothing
  deletes old photos.
* **Addresses are not stored** and not written to the log. They do pass
  through your mail server.
* **Looks** are colour matrices ([lib/filters.dart](lib/filters.dart)).
  The live picture uses them through Flutter's `ColorFilter.matrix`, the
  photo through OpenCV's `transform`, so both show the same colours.
* **Screen blanking.** If the console blanks the display (`consoleblank`),
  see the troubleshooting of
  [flutter_pi_slideshow](../flutter_pi_slideshow#troubleshooting).

## 🔬 Measured

IMX219 camera, photos of 1920x1080. The Raspberry Pi 3 had a 1920x1080
HDMI display, the Raspberry Pi 4 none (`--dummy-display` of flutter-pi):

| | Raspberry Pi 3 Model B+ | Raspberry Pi 4 Model B |
|---|---|---|
| Live picture (640x360) with the five small ones | 30 fps | 30 fps |
| The camera takes a photo, live picture running | 0.4 s (0.8 s once) | 0.25 to 0.35 s |
| Look and JPEG for one photo | 0.2 s | 0.1 s |
| Looks, sheet and JPEG for four photos | 0.7 s | 0.3 s |
| From the shutter button to the review, one photo | 4.8 s, 3 s of it countdown | 4.1 s |
| The same for four photos | 13.8 s | 13.0 s |
| Sending a photo to a mail server on the Pi itself | 2.8 s (410 KB) | 1.3 s (330 KB) |
| Memory in use on the Pi while the app runs | about 400 MB of 904 MB | not measured |

## What was not tested

* **A finger on a real touch screen.** None was connected. The self test
  below sends its touch events through Flutter's normal hit test. On the
  Raspberry Pi 4 its 35 taps, the typed address among them, also came from
  a virtual touch screen (`PICAM_DEMO_SELFTEST_TOUCH`, see
  [picam_demo_kit](../picam_demo_kit)): flutter-pi delivers the events of
  a touch screen to the buttons and keys. How the booth feels, and how a
  particular panel behaves, is not known from that.
* **A real mail.** The mail went to the included test server, where the
  attachment was compared with the saved photo. No mail was sent to a real
  provider, so login, STARTTLS and delivery are untested here.
* Pi cameras other than the IMX219, and a Raspberry Pi 5.
* The failed-mail screen was not looked at on the Pi; the failures behind
  it are covered by the unit tests.

## Self test

```bash
cd flutter_pi_photobooth
PICAM_DEMO_SELFTEST=/tmp/booth.png PICAM_DEMO_IDLE=8 PICAM_DEMO_DIR=/tmp/booth \
  ./flutter-pi --release .
```

The app uses itself: it taps a look and the shutter, waits for the photo,
types an address on the keyboard, sends the mail to a test server inside
the app, takes a sheet of four, deletes it with *Take it again*, and waits
for the idle reset. It saves a screenshot of every screen
(`/tmp/booth_start.png`, `_filter`, `_countdown`, `_review`, `_email`,
`_sent`, `_strip_countdown`, `_strip`) and exits with 0 if all went well:

```
SELFTEST: camera imx219, OpenCV 4.12.0, live picture 640x360, photos 1920x1080
SELFTEST: ok: live picture at 30.0 fps
SELFTEST: ok: tap on a look selects it
SELFTEST: ok: tap on the shutter starts the countdown
SELFTEST: photo after 4806 ms (3 s countdown, camera 405 ms, look and JPEG 214 ms)
SELFTEST: ok: photo saved: /tmp/booth/photo_20261208_142752.jpg, 417263 bytes, 1920x1080
SELFTEST: ok: tap on "Send by e-mail" opens the keyboard
SELFTEST: ok: typed "selftest.1@example.net" with the keyboard, the ending with one tap
SELFTEST: ok: mail sent in 2845 ms
SELFTEST: ok: its attachment is the saved photo, byte for byte
SELFTEST: sheet after 13.8 s (camera 393, 390, 409, 408 ms, looks, sheet and JPEG 689 ms), screen drawn at 24.9 fps meanwhile
SELFTEST: ok: sheet saved: /tmp/booth/photo_20261208_142821.jpg, 394496 bytes, 1992x1152
SELFTEST: ok: "Take it again" deletes the sheet and returns to the start
SELFTEST: ok: after 8 s without a touch the booth is back at the start, the address forgotten, the photo kept
SELFTEST: PASSED
```

Without a display add `--dummy-display --dummy-display-size "800,480"`.

The unit tests run on the development machine with `flutter test`: the
rules for addresses, the keyboard, and sending a mail to the test server.

## Files

* [lib/main.dart](lib/main.dart): opens the camera
* [lib/booth_page.dart](lib/booth_page.dart): the steps of the booth
* [lib/screens/](lib/screens): start, countdown, review, e-mail
* [lib/booth_camera.dart](lib/booth_camera.dart): the live picture
* [lib/filters.dart](lib/filters.dart): the looks
* [lib/photo_processor.dart](lib/photo_processor.dart): look, sheet and
  JPEG in a background isolate
* [lib/email_keyboard.dart](lib/email_keyboard.dart),
  [lib/email_address.dart](lib/email_address.dart): keyboard and its rules
* [lib/mail_sender.dart](lib/mail_sender.dart): settings and SMTP, with
  the [mailer](https://pub.dev/packages/mailer) package
* [lib/fake_smtp.dart](lib/fake_smtp.dart),
  [tool/fake_smtp.dart](tool/fake_smtp.dart): the test mail server
* [lib/selftest.dart](lib/selftest.dart): the self test
* [lib/settings.dart](lib/settings.dart): the environment variables
* [deploy.sh](deploy.sh): build and copy to the Pi
