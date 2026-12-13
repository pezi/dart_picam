#!/bin/sh
# Called from the app directory. Validate the cache and every new download.
set -eu
case "$1" in
  objects)
    url='https://storage.googleapis.com/download.tensorflow.org/models/tflite/task_library/object_detection/rpi/lite-model_efficientdet_lite0_detection_metadata_1.tflite'
    hash=2e04c53bfeac0ac2a30c057c7e2a777594ce39baaac35a92f74fb1e8c4fc4e0b ;;
  pose)
    url='https://tfhub.dev/google/lite-model/movenet/singlepose/lightning/tflite/float16/4?lite-format=tflite'
    hash=0fac2226112d0371903ca86e3853cec24ef603a0b2f96f589b180f0ebdd135ab ;;
  *) exit 2 ;;
esac
check() {
  if command -v sha256sum >/dev/null 2>&1; then
    actual=$(sha256sum "$1")
  else
    actual=$(shasum -a 256 "$1")
  fi
  [ "${actual%% *}" = "$hash" ]
}
mkdir -p assets
model=assets/model.tflite
if [ -f "$model" ] && check "$model"; then exit 0; fi
tmp=$(mktemp "$model.XXXXXX")
trap 'rm -f "$tmp"' EXIT
curl -fsSL --retry 3 "$url" -o "$tmp"
check "$tmp" || { echo "Invalid $1 model checksum" >&2; exit 1; }
mv "$tmp" "$model"
