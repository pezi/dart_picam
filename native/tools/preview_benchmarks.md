# Preview optimisation trials on dart_picam 0.4.2

Median wall time in ms per frame on 64-bit Raspberry Pi OS with GCC 14.2,
C++20 and -O3. Five rounds per size, at least 125 ms per sample. Each
case reused a synthetic, tightly packed I420 input and RGBA output.
The conversion used limited-range BT.709. The boards were lightly loaded
and reported no throttling. The Zero 2 W had no active Flutter preview
during this run, unlike the earlier compiler flag trials.

| Board and operation | 640×360 | 640×480 | 1280×720 | 1920×1080 |
|---|---:|---:|---:|---:|
| Zero 2 W current NEON | 0.909 | 1.251 | 4.111 | 9.229 |
| Two rows sharing chroma arithmetic | 1.735 | 2.302 | 6.959 | 14.483 |
| Profile-guided conversion | 0.906 | 1.250 | 4.106 | 9.223 |
| libyuv H420ToABGR | 0.904 | 1.213 | 3.710 | 8.338 |
| Two threads | 0.573 | 0.811 | 2.794 | 6.275 |
| Four threads | 0.540 | 0.902 | 2.966 | 6.642 |
| Separate RGBA memcpy | 0.722 | 1.042 | 3.210 | 7.277 |
| Pi 4 current NEON | 0.438 | 0.582 | 1.797 | 4.027 |
| Two rows sharing chroma arithmetic | 0.399 | 0.565 | 1.830 | 3.872 |
| Profile-guided conversion | 0.445 | 0.594 | 1.810 | 4.045 |
| libyuv H420ToABGR | 0.399 | 0.531 | 1.633 | 3.641 |
| Two threads | 0.225 | 0.318 | 1.262 | 2.852 |
| Four threads | 0.196 | 0.324 | 1.329 | 3.046 |
| Separate RGBA memcpy | 0.276 | 0.408 | 1.393 | 2.981 |

- Persistent workers split the frame into even row bands with the calling
  thread participating. At 1080p two threads used 12.52 ms of aggregate CPU
  on the Zero and 5.70 ms on the Pi 4. Four used 25.82 and 12.17 ms.
  Test contention with Flutter and recording before enabling workers.
- The paired-row, threaded and profile-guided prototypes matched the current
  converter byte for byte. GCC training used 20 conversions per size.
  Debian libyuv 0.0.1904.20250204 differed by 0.97 RGB levels on average
  and up to 14 on random input including out-of-range values.
- The copy row measures memcpy alone. Session::convertPreview writes to
  the native pool and Dart views it with asTypedList. Flutter decoding
  has its own copy whose actual duration was not measured.

## Preview sizing

A separate camera-provided 640×360 stream incurs only the small frame's
conversion cost here. For USB input the existing software scaler plus
conversion took 5.91 ms on the Zero and 1.86 ms on the Pi 4 from 720p.
A smaller output can therefore increase processing time.

For 1080p to 640×360 a second trial alternated the generic scaler and a
fixed 3×3 box average on each plane, five batches of 15 frames each.
Each output sample used (sum + 4) / 9 with integer division.

| Scale plus convert | Current | Fixed 3×3 |
|---|---:|---:|
| Zero 2 W | 33.130 | 4.335 |
| Pi 4 | 11.484 | 1.556 |

The scaled I420 bytes matched on this input. Prioritise this exact ratio
and test padded strides, cropping and real USB frames before rollout.
These temporary prototypes measured isolated kernels. Camera capture,
USB decoding, display, dynamic resolution switching and recording were
outside the timings. The separate bench_convert.sh tests compiler flags only.

## Integrated implementation

The following measurements supersede the prototype estimates for the
implemented paths. Each row compares 0.4.2 with the new converter or
scaler using the same synthetic full-range BT.601 input. Times are median
ms per frame across five batches of 15, with rotating order. All RGBA
bytes matched. The scaling times include conversion at the smaller size.

| Operation | Zero 2 W before | After | Pi 4 before | After |
|---|---:|---:|---:|---:|
| 720p conversion | 4.146 | 2.794 | 1.792 | 1.258 |
| 1080p conversion | 9.286 | 6.257 | 4.014 | 2.875 |
| 720p to 426×240 | 14.812 | 4.829 | 4.973 | 1.497 |
| 1080p to 640×360 | 33.028 | 10.252 | 11.091 | 3.195 |

On the Pi 4 the Microsoft LifeCam HD-3000 delivered 7.5 fps with a
426×240 preview from 720p in both builds. Both hardware recordings
contained 40 frames in 5.2 seconds with zero encoder drops. The IMX219
delivered about 30 fps at 1080p in both builds. Faster conversion did
not increase camera throughput in these runs.

The Pi 4 adaptive preview test deliberately slowed polling and then
resumed rapid polling. The IMX219, LifeCam and Alcor USB camera all
switched from 720p to 640×360 and recovered. All three H.264 recordings
decoded at 1280×720 throughout. The Zero 2 W ran the native pixel and
pressure tests and timing comparison only.

## flutter-pi GPU preview

Measured the whole camera_picam example process with its default high
preset (1280×720 CSI preview), no Dart image listener, no recording and
an 800×480 dummy display. Each trial launched the release app, waited
four seconds and measured the change in user and system ticks in
`/proc/PID/stat` over ten seconds. 100% is one CPU core. The order was
CPU, GPU, GPU, CPU. Both CPU trials used `PICAM_DISABLE_TEXTURE=1`. The
GPU trials used `PICAM_TEXTURE_LOG=1` to confirm texture submission.

| Board | CPU preview | GPU preview |
|---|---:|---:|
| Pi 4, IMX219 | 91.1%, 76.7% | 17.3%, 10.9% |
| Zero 2 W, OV5647 | 199.5%, 215.2% | 24.3%, 25.8% |
| Pi 3 B+, IMX219 | 175.6%, 174.3%, 179.4% | 25.0%, 22.7%, 24.3% |

The Pi 3 B+ was measured later, with `dart_picam` 0.5.1, camera_picam 0.3.1
and three trials per path in the order CPU, GPU, GPU, CPU, CPU, GPU. It
reported no undervoltage.

These short samples measure CPU use only. They do not measure display
refresh, power draw or end-to-end latency. The GPU path includes a render
pass to a separate texture and waits for completion before recycling
the camera buffer. Image analysis callbacks also request CPU conversion.

The flutter-pi self-test verified moving preview screenshots, pause and
resume, photos, video and callbacks. The Microsoft LifeCam passed 53 checks
and the Zero Spy Camera passed 54. On the first IMX219 run the switch to
the Alcor webcam reached 4 fps, below the 5 fps test threshold. Both the
CPU control and the GPU repeat reached 8 fps and passed all 57 checks.

The direct VGA preview demo submitted 30 fps before, during and after a
three-second recording on both boards (89 recorded frames on the Pi 4,
88 on the Zero). A Pi 4 build with PICAM_TEXTURE=OFF also passed. The
Zero's plugin self-test still produced a 90-second MP4 despite two 2.5 s
delays. It also runs an image callback, captures stills and waits for
a screenshot before stopping. The test passed its functional checks but
does not bound recording duration. The reason for the delay remains open.

## Regression run with pooled textures

The following runs used an 800×480 dummy display, release flutter-pi
bundles and the same ARM64 library built on the Pi 4. The plugin self-test
requested two 2.5 s recording intervals separated by a pause. It took
snapshots, processed image callbacks, and saved the screenshot after
stopping. The test reads the MP4 movie header and checks the duration
against active wall time. A separate ffprobe pass decoded every frame.

| Camera | Active time | 720p MP4 | Decoded frames | VGA GPU outputs allocated |
|---|---:|---:|---:|---:|
| Pi 4, IMX219 | 5.12 s | 5.11 s | 153 | 2 |
| Pi 3 B+, IMX219 | 5.89 s | 5.44 s | 110 | 4 |
| Zero 2 W, OV5647 | 5.47 s | 5.06 s | 110 | 4 |

The Pi 3 B+ was measured again with `dart_picam` 0.5.1 on a cable that caused
no undervoltage. It is not known whether the supply voltage was sufficient
for the run in the table. Three runs with a 1280×720 dummy display had
5.56, 5.64 and 5.56 s of active time. Their MP4 files lasted 5.34, 5.35 and
5.24 s and held 133, 132 and 131 decoded frames.

The allocation counts come from separate runs of the direct VGA demo.
All three boards passed with both GPU and CPU-only builds. GPU submission
during recording measured 30, 30 and 29 fps respectively. In a separate
Pi 4 test build, forcing a single invalid EGL import on the 45th frame
produced EGL error 0x300c. The demo resumed RGBA delivery, attached a
new texture and returned to 30 fps.

The Pi 4 plugin test initially measured 4 fps immediately after switching
to the Alcor USB webcam. The CPU control and GPU repeat each measured
8 fps and passed the unchanged 5 fps threshold.

The LifeCam HD-3000 on the Pi 4 passed 55 checks. Its movie header
reported 4.69 s for 5.20 s active time. Switching from the LifeCam to
the Trust webcam delivered 7 fps.

In a separate Zero experiment, awaiting the screenshot before stopping
the recording added 4.56 s waiting for the frame and image, 0.51 s for
PNG data and 0.20 s for raw pixels. The resulting 10.33 s MP4 failed
the new 10 s limit as intended. This reproduced a delay but did not
reproduce the full 90 s observed earlier.
