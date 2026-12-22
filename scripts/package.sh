#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/release .build/module-cache
swiftc -O -whole-module-optimization -module-cache-path .build/module-cache \
    Editor/*.swift -o .build/release/Notepad++Mac
app="$PWD/dist/Notepad++Mac.app"
mkdir -p "$app/Contents/MacOS"
cp .build/release/Notepad++Mac "$app/Contents/MacOS/Notepad++Mac"
cp packaging/Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"
echo "Created $app"
