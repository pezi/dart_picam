#!/bin/sh
# Downloads the YuNet face detection model (MIT license, OpenCV Zoo) into
# assets/. The file is small (230 KB) but not part of this repository.
set -e
cd "$(dirname "$0")/.."

MODEL=face_detection_yunet_2023mar.onnx
URL="https://github.com/opencv/opencv_zoo/raw/main/models/face_detection_yunet/$MODEL"

mkdir -p assets
if [ -s "assets/$MODEL" ]; then
  echo "assets/$MODEL is already there"
  exit 0
fi
curl -fsSL --retry 3 -o "assets/$MODEL.tmp" "$URL"
mv "assets/$MODEL.tmp" "assets/$MODEL"
echo "downloaded assets/$MODEL"
