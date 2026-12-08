#!/bin/sh
# Builds the app for flutter-pi, copies it to the Raspberry Pi and adds the
# two native libraries it needs there: libpicam.so and libdartcv.so.
#
#   ./deploy.sh [user@host] [remote directory]
#
# Needs flutterpi_tool (flutter pub global activate flutterpi_tool) here
# and libpicam.so built on the Pi (tool/deploy.sh in the package root).
# The first run also builds libdartcv.so on the Pi, with the script of the
# face detection example.
set -e
cd "$(dirname "$0")"

HOST="${1:-${PICAM_HOST:-pi@raspberrypi.local}}"
DIR="${2:-flutter_pi_slideshow}"
PACKAGE_DIR="${PICAM_REMOTE_PACKAGE:-dart_picam}"
# pi4 or pi3, see flutterpi_tool build --help
CPU="${PICAM_CPU:-pi4}"

# 1. the photos, assets of the app
tool/fetch_photos.sh

# 2. the app
flutter pub get
flutterpi_tool build --arch=arm64 --cpu="$CPU" --release
rsync -a "./build/flutter-pi/$CPU-64/" "$HOST:$DIR/"

# 3. libpicam.so, loaded by dart_picam from the bundle directory
ssh "$HOST" "cp $PACKAGE_DIR/native/build/libpicam.so $DIR/"

# 4. libdartcv.so, built on the Pi from the dartcv4 version of this app
DARTCV_VERSION="$(awk '/^  dartcv4:/{f=1} f&&/version:/{gsub(/"/,"",$2); print $2; exit}' pubspec.lock)"
ssh "$HOST" sh -s -- "$DARTCV_VERSION" < ../flutter_pi_face_detection/tool/build_dartcv.sh
ssh "$HOST" "cp dartcv_build/libdartcv-$DARTCV_VERSION.so $DIR/libdartcv.so"

# 5. dartcv4 finds its library through the native assets manifest of the
#    bundle. The build wrote an empty one, because the build hook of dartcv4
#    was skipped (see pubspec.yaml).
ssh "$HOST" "cd $DIR && printf '%s' '{\"format-version\":[1,0,0],\"native-assets\":{\"linux_arm64\":{\"package:dartcv4/dartcv.dart\":[\"absolute\",\"'\"\$(pwd)\"'/libdartcv.so\"]}}}' > NativeAssetsManifest.json"

echo "Start it on the Pi with:  cd ~/$DIR && ./flutter-pi --release ."
