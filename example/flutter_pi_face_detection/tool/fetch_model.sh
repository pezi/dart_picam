#!/bin/sh
# Downloads the YuNet face detection model (MIT license, OpenCV Zoo on
# Hugging Face) into assets/. The file is small (230 KB) but not part of
# this repository.
set -e
cd "$(dirname "$0")/.."

MODEL=face_detection_yunet_2023mar.onnx
URL="https://huggingface.co/opencv/face_detection_yunet/resolve/main/$MODEL"
SHA256=8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4

# Prints the SHA-256 of a file.
sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d ' ' -f 1
  else
    shasum -a 256 "$1" | cut -d ' ' -f 1
  fi
}

mkdir -p assets
if [ -f "assets/$MODEL" ]; then
  # a file that is already there is checked too: it may be damaged, or what
  # an earlier download got instead of the model
  if [ "$(sha256_of "assets/$MODEL")" = "$SHA256" ]; then
    echo "assets/$MODEL is already there"
    exit 0
  fi
  echo "assets/$MODEL is not the expected file, downloading it again"
fi
curl -fsSL --retry 3 -o "assets/$MODEL.tmp" "$URL"

SUM=$(sha256_of "assets/$MODEL.tmp")
if [ "$SUM" != "$SHA256" ]; then
  rm -f "assets/$MODEL.tmp"
  echo "the downloaded $MODEL is not the expected file" >&2
  echo "  expected SHA-256 $SHA256" >&2
  echo "  got              $SUM" >&2
  exit 1
fi

mv "assets/$MODEL.tmp" "assets/$MODEL"
echo "downloaded assets/$MODEL"
