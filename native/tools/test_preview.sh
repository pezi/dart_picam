#!/bin/sh
# Build both library variants and run the native tests without a camera.
set -eu
cd "$(dirname "$0")/.."
for mode in OFF ON; do
  dir="build/test-$mode"
  cmake -S . -B "$dir" -DBUILD_TESTING=ON -DPICAM_TEXTURE="$mode"
  if [ "$mode" = ON ] && ! grep -q '^GRAPHICS_FOUND:INTERNAL=1$' "$dir/CMakeCache.txt"; then
    echo 'GPU regression build needs egl, glesv2 and libdrm development packages' >&2
    exit 1
  fi
  cmake --build "$dir" -j "${JOBS:-2}"
  (cd "$dir" && ctest --output-on-failure)
done
