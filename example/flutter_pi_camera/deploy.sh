#!/bin/sh
# Builds the app for flutter-pi and copies it to the Raspberry Pi.
#
#   ./deploy.sh [user@host] [remote directory]
#
# Needs flutterpi_tool (flutter pub global activate flutterpi_tool) here and
# libpicam.so built on the Pi (tool/deploy.sh in the package root does that).
# flutterpi_tool must run with the Flutter version of .fvmrc, for example:
#   PATH="$HOME/fvm/versions/3.47.9/bin:$HOME/.pub-cache/bin:$PATH" ./deploy.sh
set -e
cd "$(dirname "$0")"

HOST="${1:-${PICAM_HOST:-pi@raspberrypi.local}}"
DIR="${2:-flutter_pi_camera}"
PACKAGE_DIR="${PICAM_REMOTE_PACKAGE:-dart_picam}"

flutterpi_tool build --arch=arm64 --cpu=pi4 --release

# the bundle contains the app, the Flutter engine and the flutter-pi binary
rsync -a ./build/flutter-pi/pi4-64/ "$HOST:$DIR/"
# the app loads libpicam.so from its bundle directory
ssh "$HOST" "cp $PACKAGE_DIR/native/build/libpicam.so $DIR/"

echo "Start it on the Pi with:  cd ~/$DIR && ./flutter-pi --release ."
