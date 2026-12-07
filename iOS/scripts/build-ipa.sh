#!/bin/bash
# Build an unsigned Release IPA for iPhone/iPad (sign it when installing, e.g. with an Apple ID tool).
# Output: build/YMtranslate-<version>.ipa
set -euo pipefail
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
cd "$(dirname "${BASH_SOURCE[0]}")/.."
mkdir -p build
xcodegen generate -q
xcodebuild -project YMtranslate.xcodeproj -target YMtranslate -sdk iphoneos -arch arm64 -configuration Release \
  SYMROOT=build/sym OBJROOT=build/obj build CODE_SIGNING_ALLOWED=NO > build/device-build.log 2>&1 \
  || { grep -E "error:" build/device-build.log | sort -u; echo "Build failed: build/device-build.log"; exit 1; }
rm -rf build/ipa && mkdir -p build/ipa/Payload
ditto build/sym/Release-iphoneos/YMtranslate.app build/ipa/Payload/YMtranslate.app
xcrun strip -rSTx build/ipa/Payload/YMtranslate.app/YMtranslate || true
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" build/ipa/Payload/YMtranslate.app/Info.plist)"
OUT="$(pwd)/build/YMtranslate-$VERSION.ipa"
rm -f "$OUT"
(cd build/ipa && zip -qry "$OUT" Payload)
echo "$OUT"
