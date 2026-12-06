#!/bin/sh
# Copies the package to a Raspberry Pi and builds libpicam.so there.
#
#   tool/deploy.sh [user@host] [remote directory]
#
# Defaults: $PICAM_HOST or pi@raspberrypi.local, and ~/dart_picam.
set -e
cd "$(dirname "$0")/.."

HOST="${1:-${PICAM_HOST:-pi@raspberrypi.local}}"
DIR="${2:-dart_picam}"

rsync -a \
  --exclude .dart_tool --exclude .git --exclude native/build --exclude build \
  --exclude pubspec.lock --exclude '.DS_Store' \
  --exclude 'example/flutter_pi_camera/build' \
  --exclude 'example/flutter_pi_camera/.dart_tool' \
  --exclude 'example/flutter_pi_camera/.fvm' \
  ./ "$HOST:$DIR/"

ssh "$HOST" "cd $DIR && sh native/build.sh"
