#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="${1:-build/Paste Desk.app}"
resources="$app/Contents/Resources"
mkdir -p "$resources" "$app/Contents/MacOS" .build/swift-cache
cp Info.plist "$app/Contents/Info.plist"
cp index.html "$resources/index.html"
./node_modules/.bin/esbuild App.jsx --bundle --alias:react-native=react-native-web \
    --target=safari16 --minify --legal-comments=linked --outfile="$resources/app.js"
arch="$(uname -m)"
swiftc -O -target "$arch-apple-macosx13.0" -module-cache-path .build/swift-cache \
    -framework AppKit -framework WebKit -framework ImageIO -framework UniformTypeIdentifiers \
    PasteDesk.swift -o "$app/Contents/MacOS/PasteDesk"
swiftc -target "$arch-apple-macosx13.0" -module-cache-path .build/swift-cache \
    -framework AppKit AppIcon.swift -o .build/MakeAppIcon
.build/MakeAppIcon "$resources/AppIcon.icns"
/usr/bin/xattr -dr com.apple.FinderInfo "$app" 2>/dev/null || true
/usr/bin/codesign --force --sign - "$app"
