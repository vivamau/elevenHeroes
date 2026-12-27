#!/bin/bash
# Composites the round pale badge used by the website's install section and the
# DMG's Finder file icon: a full-bleed circle in #e7ebd9 with the crest centered.
set -euo pipefail
cd "$(dirname "$0")/.."
output=${1:-docs/badge.png}
swift -module-cache-path "$PWD/.build/clang-cache" -e '
import AppKit
guard CommandLine.arguments.count == 3 else { exit(1) }
guard let crest = NSImage(contentsOfFile: CommandLine.arguments[1]) else { exit(1) }
let size = CGFloat(1024)
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
NSColor(red: 0xE7 / 255.0, green: 0xEB / 255.0, blue: 0xD9 / 255.0, alpha: 1).setFill()
NSBezierPath(ovalIn: NSRect(x: 0, y: 0, width: size, height: size)).fill()
// Crest occupies 54% of the badge width, centered — same proportion as the site.
let w = size * 0.54
crest.draw(in: NSRect(x: (size - w) / 2, y: (size - w) / 2, width: w, height: w))
image.unlockFocus()
guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
' docs/crest.png "$output"