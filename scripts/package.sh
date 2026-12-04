#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
app="$PWD/dist/Notepad++Mac.app"
mkdir -p "$app/Contents/MacOS"
cp .build/release/Notepad++Mac "$app/Contents/MacOS/Notepad++Mac"
cp packaging/Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"
echo "Created $app"
