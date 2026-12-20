#!/usr/bin/env bash
# Regenerates launcher icons for both apps from brand/*.png (run from repo root).
set -euo pipefail
B=brand
gen() { # app full fg bgcolor
  local app=$1 full=$2 fg=$3 bg=$4 res=apps/$1/android/app/src/main/res
  for p in mdpi:48:108 hdpi:72:162 xhdpi:96:216 xxhdpi:144:324 xxxhdpi:192:432; do
    IFS=: read d s f <<<"$p"
    mkdir -p $res/mipmap-$d
    magick $B/$full -resize ${s}x${s} -depth 8 $res/mipmap-$d/ic_launcher.png
    magick $B/$fg -resize ${f}x${f} -depth 8 $res/mipmap-$d/ic_launcher_foreground.png
  done
  mkdir -p $res/mipmap-anydpi-v26 $res/values
  cat > $res/mipmap-anydpi-v26/ic_launcher.xml <<X
<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
    <monochrome android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
X
  cat > $res/values/ic_launcher_background.xml <<X
<?xml version="1.0" encoding="utf-8"?>
<resources><color name="ic_launcher_background">$bg</color></resources>
X
  local ios=apps/$1/ios/Runner/Assets.xcassets/AppIcon.appiconset
  if [ -d "$ios" ]; then
    for f in $ios/*.png; do
      local w; w=$(magick identify -format %w "$f")
      magick $B/$full -resize ${w}x${w} -background "$bg" -alpha remove -alpha off -depth 8 "$f"
    done
  fi
  local web=apps/$1/web
  if [ -d "$web/icons" ]; then
    for s in 192 512; do magick $B/$full -resize ${s}x${s} -depth 8 $web/icons/Icon-$s.png; magick $B/$full -resize ${s}x${s} -depth 8 $web/icons/Icon-maskable-$s.png; done
    magick $B/$full -resize 32x32 -depth 8 $web/favicon.png
  fi
}
gen student icon-1024.png icon-fg-1024.png '#F1F2F6'
gen admin admin-icon-1024.png admin-icon-fg-1024.png '#0B0B0D'
