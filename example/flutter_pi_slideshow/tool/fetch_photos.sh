#!/bin/sh
# Downloads the ten photos of the slideshow from Unsplash into assets/photos,
# cropped to 1920x1080. They are free to use under the Unsplash License
# (https://unsplash.com/license) but not part of this repository. The
# photographers are listed in lib/photos.dart and in the README.
set -e
cd "$(dirname "$0")/.."

mkdir -p assets/photos
n=0
for id in \
  1506744038136-46273834b3fb \
  1501785888041-af3ef285b470 \
  1523712999610-f77fbcfc3843 \
  1464822759023-fed622ff2c3b \
  1532274402911-5a369e4c4bb5 \
  1511884642898-4c92249e20b6 \
  1537819191377-d3305ffddce4 \
  1516687401797-25297ff1462c \
  1494500764479-0c8f2919a3d8 \
  1470071459604-3b5ec3a7fe05
do
  n=$((n + 1))
  file="assets/photos/$(printf '%02d' "$n").jpg"
  if [ -s "$file" ]; then
    continue
  fi
  curl -fsSL --retry 3 -o "$file.tmp" \
    "https://images.unsplash.com/photo-$id?w=1920&h=1080&fit=crop&q=80&fm=jpg"
  mv "$file.tmp" "$file"
  echo "downloaded $file"
done
echo "$n photos in assets/photos"
