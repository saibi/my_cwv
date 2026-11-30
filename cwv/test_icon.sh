#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

icon_tmp=$(mktemp -d)
cleanup() {
  rm -f "$icon_tmp/make_icon" "$icon_tmp/icon.png" "$icon_tmp/repeat.png"
  rmdir "$icon_tmp"
}
trap cleanup EXIT

check_icon() {
  if ! sips -g pixelWidth -g pixelHeight -g space -g hasAlpha "$1" | awk '
    $1 == "pixelWidth:" { width = $2 }
    $1 == "pixelHeight:" { height = $2 }
    $1 == "space:" { space = $2 }
    $1 == "hasAlpha:" { alpha = $2 }
    END { exit !(width == 1024 && height == 1024 && space == "RGB" && alpha == "no") }
  '; then
    printf 'Expected a 1024x1024 RGB icon without alpha: %s\n' "$1" >&2
    return 1
  fi
}

swiftc -parse-as-library cwv/make_icon.swift -o "$icon_tmp/make_icon"
"$icon_tmp/make_icon" "$icon_tmp/icon.png"
"$icon_tmp/make_icon" "$icon_tmp/repeat.png"
check_icon cwv/CWV/Assets.xcassets/AppIcon.appiconset/icon.png
check_icon "$icon_tmp/icon.png"
cmp "$icon_tmp/icon.png" "$icon_tmp/repeat.png"
printf 'test_icon: OK\n'
