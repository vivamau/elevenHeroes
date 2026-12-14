#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
output=${1:?Provide an output .icns path}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
icons="$work/ElevenHeroes.iconset"
mkdir "$icons"
for size in 16 32 128 256 512; do
  for scale in 1 2; do
    suffix=""
    if [[ $scale == 2 ]]; then suffix="@2x"; fi
    sips -z "$((size * scale))" "$((size * scale))" docs/crest.png \
      --out "$icons/icon_${size}x${size}${suffix}.png" >/dev/null
  done
done
iconutil -c icns "$icons" -o "$output"
