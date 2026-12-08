#!/bin/sh
# Builds libdartcv.so, the native library of the dartcv4 package (OpenCV for
# Dart), on the Raspberry Pi.
#
#   tool/build_dartcv.sh [dartcv4 version] [work directory]
#
# Run it on the Pi, or from the development machine without copying it:
#   ssh user@raspberry sh -s -- 2.3.3 < tool/build_dartcv.sh
#
# The result is <work directory>/libdartcv-<version>.so; the default work
# directory is ~/dartcv_build. A second run with the same version does nothing.
#
# Why this script: dartcv4 compiles its library in a build hook, which
# flutterpi_tool would run on the development machine for linux-arm64. That
# needs a cross toolchain. On the Pi the same hook works out of the box, and
# with a prebuilt OpenCV it takes about two minutes.
#
# Needs: a Dart SDK 3.10 or newer, cmake, make, g++, curl. About 400 MB of
# disk space are used, 30 MB of them for the library.
set -e

VERSION="${1:-2.3.3}"
WORK="${2:-$HOME/dartcv_build}"
# Static OpenCV built by the author of dartcv4. 4.12 is the oldest OpenCV
# dartcv4 2.3 builds against; its own default, 4.13, is compiled from source,
# which takes far longer on a Raspberry Pi.
OPENCV_RELEASE="${OPENCV_RELEASE:-4.12.0.0}"
OPENCV_DIR="${OPENCV_DIR:-$HOME/opencv-prebuilt}"
OPENCV_URL="https://github.com/rainyl/opencv.full/releases/download/$OPENCV_RELEASE/libopencv-linux-arm64.tar.gz"

LIB="$WORK/libdartcv-$VERSION.so"
if [ -s "$LIB" ]; then
  echo "$LIB is already built"
  exit 0
fi

if [ "$(uname -m)" != "aarch64" ]; then
  echo "This script is for a 64-bit Raspberry Pi OS (aarch64), not $(uname -m)." >&2
  exit 1
fi

DART="$(command -v dart || true)"
for sdk in /opt/dart-sdk "$HOME/dart-sdk"; do
  if [ -z "$DART" ] && [ -x "$sdk/bin/dart" ]; then
    DART="$sdk/bin/dart"
  fi
done
if [ -z "$DART" ]; then
  echo "No Dart SDK found. Install one (3.10 or newer): https://dart.dev/get-dart" >&2
  exit 1
fi
for tool in cmake make g++ curl tar; do
  if ! command -v "$tool" >/dev/null; then
    echo "$tool is missing. Install the build tools with:" >&2
    echo "  sudo apt install -y cmake make g++ curl" >&2
    exit 1
  fi
done

# 1. OpenCV, prebuilt
if [ ! -f "$OPENCV_DIR/lib/cmake/opencv4/OpenCVConfig.cmake" ]; then
  echo "Downloading OpenCV $OPENCV_RELEASE (about 100 MB) to $OPENCV_DIR ..."
  mkdir -p "$OPENCV_DIR"
  curl -fsSL --retry 3 "$OPENCV_URL" | tar xz -C "$OPENCV_DIR"
fi

# 2. A minimal Dart program that uses dartcv4. Running it runs the build hook
#    of dartcv4, which compiles the library against the OpenCV from step 1.
PROJECT="$WORK/project"
mkdir -p "$PROJECT/bin"
cat > "$PROJECT/pubspec.yaml" <<PUBSPEC
name: dartcv_build
description: Builds the native library of dartcv4.
publish_to: none

environment:
  sdk: ^3.10.0

dependencies:
  dartcv4: $VERSION

hooks:
  user_defines:
    dartcv4:
      # everything the face detection needs; core is always included
      include_modules:
        - imgproc
        - imgcodecs
        - objdetect
        - dnn
      linux:
        opencv_dir: $OPENCV_DIR/lib/cmake/opencv4
PUBSPEC
cat > "$PROJECT/bin/dartcv_build.dart" <<'MAIN'
import 'package:dartcv4/dartcv.dart' as cv;

void main() {
  print('libdartcv works: OpenCV ${cv.openCvVersion()}');
}
MAIN

echo "Building libdartcv.so for dartcv4 $VERSION, this takes a few minutes ..."
(
  cd "$PROJECT"
  "$DART" pub get
  "$DART" run bin/dartcv_build.dart
)

# 3. The hook leaves the library in its install directory.
BUILT="$(find "$PROJECT/.dart_tool" -path '*/install/lib/libdartcv.so' | head -n 1)"
if [ -z "$BUILT" ]; then
  echo "The build finished, but libdartcv.so was not found below $PROJECT/.dart_tool." >&2
  exit 1
fi
cp "$BUILT" "$LIB"
echo "built $LIB"
