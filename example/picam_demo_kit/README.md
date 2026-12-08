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
| `SelfTest` | lets an app use itself: touch events at the places of its widgets through Flutter's hit test, checks with a log line each, screenshots, exit code |
| `demoEnv`, `demoInt`, `demoDirectory`, … | the `PICAM_DEMO_…` settings |
| `tool/deploy_app.sh` | builds an app with flutterpi_tool and copies it to the Pi, with `libpicam.so` and, if needed, `libdartcv.so` |

Used by [flutter_pi_camera_controls](../flutter_pi_camera_controls),
[flutter_pi_timelapse](../flutter_pi_timelapse),
[flutter_pi_stop_motion](../flutter_pi_stop_motion),
[flutter_pi_motion_camera](../flutter_pi_motion_camera) and
[flutter_pi_scanner](../flutter_pi_scanner).

`flutter test` checks the AVI writer. A film written by it on a Raspberry
Pi was also read by ffprobe and decoded by ffmpeg without errors.
