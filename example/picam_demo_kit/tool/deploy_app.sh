#!/bin/sh
# Builds an example app for flutter-pi, copies it to the Raspberry Pi and
# adds the native libraries it needs there. Called by the deploy.sh of the
# apps, in their directory:
#
#   ../picam_demo_kit/tool/deploy_app.sh <dartcv: yes|no> [user@host] [remote directory]
#
# Needs flutterpi_tool (flutter pub global activate flutterpi_tool) here
# and libpicam.so built on the Pi (tool/deploy.sh in the package root).
# With dartcv, the first run also builds libdartcv.so on the Pi, with the
# script of the face detection example.
set -e
DARTCV="$1"
HOST="${2:-${PICAM_HOST:-pi@raspberrypi.local}}"
DIR="${3:-$(basename "$(pwd)")}"
PACKAGE_DIR="${PICAM_REMOTE_PACKAGE:-dart_picam}"
# pi4 or pi3, see flutterpi_tool build --help
CPU="${PICAM_CPU:-pi4}"

# 1. the app
flutter pub get
flutterpi_tool build --arch=arm64 --cpu="$CPU" --release
rsync -a "./build/flutter-pi/$CPU-64/" "$HOST:$DIR/"

# 2. libpicam.so, loaded by dart_picam from the bundle directory
ssh "$HOST" "cp $PACKAGE_DIR/native/build/libpicam.so $DIR/"

if [ "$DARTCV" = yes ]; then
  # 3. libdartcv.so, built on the Pi from the dartcv4 version of the app
  DARTCV_VERSION="$(awk '/^  dartcv4:/{f=1} f&&/version:/{gsub(/"/,"",$2); print $2; exit}' pubspec.lock)"
  ssh "$HOST" sh -s -- "$DARTCV_VERSION" < ../flutter_pi_face_detection/tool/build_dartcv.sh
  ssh "$HOST" "cp dartcv_build/libdartcv-$DARTCV_VERSION.so $DIR/libdartcv.so"

  # 4. dartcv4 finds its library through the native assets manifest of the
  #    bundle. The build wrote an empty one, because the build hook of
  #    dartcv4 was skipped (see pubspec.yaml).
  ssh "$HOST" "cd $DIR && printf '%s' '{\"format-version\":[1,0,0],\"native-assets\":{\"linux_arm64\":{\"package:dartcv4/dartcv.dart\":[\"absolute\",\"'\"\$(pwd)\"'/libdartcv.so\"]}}}' > NativeAssetsManifest.json"
fi

echo "Start it on the Pi with:  cd ~/$DIR && ./flutter-pi --release ."
