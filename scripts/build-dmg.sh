#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="dist/Eleven Heroes.app"
version=${1:-$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")}
[[ "$version" =~ ^[0-9]+(\.[0-9]+)*$ ]]
name="Eleven-Heroes-$version-macOS-universal"
work=$(mktemp -d)
mount="$work/mount"
mounted=false
cleanup() {
  if [[ $mounted == true ]]; then hdiutil detach "$mount" || return; fi
  rm -rf "$work"
}
trap cleanup EXIT
mkdir "$work/install" "$mount"
ditto "$app" "$work/install/Eleven Heroes.app"
ln -s /Applications "$work/install/Applications"
cp "$app/Contents/Resources/ElevenHeroes.icns" "$work/install/.VolumeIcon.icns"
hdiutil create -fs HFS+ -volname "Eleven Heroes" -srcfolder "$work/install" -format UDRW "$work/edit.dmg"
hdiutil attach -readwrite -nobrowse -mountpoint "$mount" "$work/edit.dmg"
mounted=true
SetFile -a C "$mount"
hdiutil detach "$mount"
mounted=false
hdiutil convert "$work/edit.dmg" -format UDZO -o "$work/$name.dmg"
hdiutil verify "$work/$name.dmg"
# The downloadable ZIP carries Finder's custom file icon in AppleDouble metadata.
swift -module-cache-path "$PWD/.build/clang-cache" -e '
import AppKit
let icon = NSImage(contentsOfFile: CommandLine.arguments[1])!
guard NSWorkspace.shared.setIcon(icon, forFile: CommandLine.arguments[2], options: []) else { exit(1) }
' docs/crest.png "$work/$name.dmg"
ditto -c -k --sequesterRsrc "$work/$name.dmg" "$work/$name-dmg.zip"
mv "$work/$name.dmg" "$work/$name-dmg.zip" dist/
