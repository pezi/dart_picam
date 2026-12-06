#!/bin/sh
# Builds libpicam.so and picam_cli into native/build.
#
# Run this on the Raspberry Pi. It needs:
#   sudo apt install -y cmake g++ pkg-config libcamera-dev libjpeg-dev
set -e
cd "$(dirname "$0")"

if ! pkg-config --exists libcamera; then
  echo "libcamera development files are missing. Install them with:" >&2
  echo "  sudo apt install -y cmake g++ pkg-config libcamera-dev libjpeg-dev" >&2
  exit 1
fi

cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build -j"$(nproc)"
echo "built $(pwd)/build/libpicam.so"
