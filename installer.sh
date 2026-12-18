#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
stage="$(mktemp -d "${TMPDIR:-/tmp}/paste-installer.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
version="$(plutil -extract CFBundleShortVersionString raw Info.plist)"
name="Paste-$version-$(uname -m)"
mkdir -p build "$stage/disk"
bash build.sh "$stage/disk/Paste.app"
ln -s /Applications "$stage/disk/Applications"
hdiutil create -quiet -volname "Paste $version" -srcfolder "$stage/disk" \
  -fs HFS+ -format UDZO "$stage/$name.dmg"
hdiutil verify -quiet "$stage/$name.dmg"
mv "$stage/$name.dmg" "build/$name.dmg"
echo "Created build/$name.dmg"
