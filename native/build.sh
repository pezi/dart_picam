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
# A compiler needs up to 300 MB: with four at once a board with 512 MB, such as
# the Zero 2 W, runs out of memory.
JOBS="$(awk -v cpus="$(nproc)" '/^MemTotal/ { n = int($2 / 400000) }
  END { if (n < 1) n = 1; print (n < cpus ? n : cpus) }' /proc/meminfo)"
cmake --build build -j"$JOBS"
echo "built $(pwd)/build/libpicam.so"
