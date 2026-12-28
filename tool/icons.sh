#!/bin/sh
set -eu
for file in ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png android/app/src/main/res/mipmap-*/ic_launcher.png; do
  width=$(sips -g pixelWidth "$file" | awk '/pixelWidth/ {print $2}')
  rsvg-convert -w "$width" -h "$width" tool/icon.svg -o "$file"
done
