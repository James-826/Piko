#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
app="${PIKO_OUTPUT:-Piko.app}"
dest="$app/Contents"
mkdir -p .build/Piko.iconset "$dest/MacOS" "$dest/Resources"
swiftc -swift-version 5 -target "$(uname -m)-apple-macosx14.0" -O Sources/*.swift App/Main.swift -o ".build/Piko"
swiftc -swift-version 5 Sources/Art.swift Scripts/Icon.swift -o .build/icon
.build/icon
iconutil -c icns .build/Piko.iconset -o "$dest/Resources/Piko.icns"
cp App/Info.plist "$dest/Info.plist"
cp .build/Piko "$dest/MacOS/Piko"
codesign --force --sign - "$app"
