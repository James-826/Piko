#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
app="Piko.app"
test -x "$app/Contents/MacOS/Piko"
plutil -lint "$app/Contents/Info.plist"
codesign --verify --deep --strict "$app"
test -s "$app/Contents/Resources/Piko.icns"
"$app/Contents/MacOS/Piko" --smoke-test
