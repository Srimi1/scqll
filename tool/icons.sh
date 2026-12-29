#!/bin/sh
set -eu
for file in macos/Runner/Assets.xcassets/AppIcon.appiconset/*.png ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png android/app/src/main/res/mipmap-*/ic_launcher.png; do
  width=$(sips -g pixelWidth "$file" | awk '/pixelWidth/ {print $2}')
  rsvg-convert -w "$width" -h "$width" tool/icon.svg -o "$file"
done
launch=ios/Runner/Assets.xcassets/LaunchImage.imageset
for scale in 1 2 3; do
  suffix="@${scale}x"
  if [ "$scale" = 1 ]; then suffix=""; fi
  rsvg-convert -w "$((144 * scale))" tool/launch_seed.svg -o "$launch/LaunchImage$suffix.png"
done
rsvg-convert -w 192 tool/icon.svg -o assets/studio/rollfold.png
