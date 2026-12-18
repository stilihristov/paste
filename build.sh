#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="${1:-build/Paste.app}"
# Sign on a local volume before copying to a folder that might be synced.
stage="$(mktemp -d "${TMPDIR:-/tmp}/paste-build.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
build_app="$stage/Paste.app"
resources="$build_app/Contents/Resources"
mkdir -p "$resources" "$build_app/Contents/MacOS" .build/swift-cache
cp Info.plist "$build_app/Contents/Info.plist"
cp index.html "$resources/index.html"
cp -R cursors "$resources/cursors"
./node_modules/.bin/esbuild App.jsx --bundle --alias:react-native=react-native-web \
    --target=safari16 --minify --legal-comments=linked '--external:/cursors/*' --outfile="$resources/app.js"
./node_modules/.bin/esbuild DetectorWorker.js --bundle --target=safari16 --minify \
    --legal-comments=external --outfile="$stage/detector-worker.js"
node wrap-worker.mjs "$stage/detector-worker.js" "$resources/detector.js"
cp "$stage/detector-worker.js.LEGAL.txt" "$resources/detector.js.LEGAL.txt"
mkdir -p "$resources/model"
cp model/model.json model/weights.bin model/LICENSE model/NOTICE "$resources/model/"
arch="$(uname -m)"
cp Paste.swift "$stage/main.swift"
swiftc -O -target "$arch-apple-macosx13.0" -module-cache-path .build/swift-cache \
    -framework AppKit -framework WebKit -framework ImageIO -framework UniformTypeIdentifiers -framework QuickLookThumbnailing \
    SQLite.swift "$stage/main.swift" -o "$build_app/Contents/MacOS/Paste"
swiftc -target "$arch-apple-macosx13.0" -module-cache-path .build/swift-cache \
    -framework AppKit AppIcon.swift -o .build/MakeAppIcon
.build/MakeAppIcon PasteIcon.svg "$resources/AppIcon.icns"
/usr/bin/codesign --force --sign - "$build_app"
/usr/bin/codesign --verify --strict "$build_app"
mkdir -p "$(dirname "$app")"
/usr/bin/ditto --noextattr "$build_app" "$app"
