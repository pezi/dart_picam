#!/bin/sh
# Builds the app for flutter-pi and copies it to the Raspberry Pi.
#
#   ./deploy.sh [user@host] [remote directory]
#
# Needs flutterpi_tool (flutter pub global activate flutterpi_tool) here and
# libpicam.so built on the Pi (tool/deploy.sh in the package root does that).
set -e
cd "$(dirname "$0")"

HOST="${1:-${PICAM_HOST:-pi@raspberrypi.local}}"
DIR="${2:-flutter_pi_camera}"
PACKAGE_DIR="${PICAM_REMOTE_PACKAGE:-dart_picam}"
# pi4 or pi3, see flutterpi_tool build --help
CPU="${PICAM_CPU:-pi4}"

flutterpi_tool build --arch=arm64 --cpu="$CPU" --release

# the bundle contains the app, the Flutter engine and the flutter-pi binary
rsync -a "./build/flutter-pi/$CPU-64/" "$HOST:$DIR/"
# the app loads libpicam.so from its bundle directory
ssh "$HOST" "cp $PACKAGE_DIR/native/build/libpicam.so $DIR/"

echo "Start it on the Pi with:  cd ~/$DIR && ./flutter-pi --release ."
