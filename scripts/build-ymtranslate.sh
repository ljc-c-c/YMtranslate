#!/bin/bash
# Build YMtranslate (a modified Easydict, GPL-3.0) and install it to /Applications.
#
# Usage:  bash scripts/build-ymtranslate.sh [--no-install | --dmg]
#           --no-install  build, package and sign only; prints the staged app path.
#           --dmg         build a release DMG in build/: signed ad-hoc, so it carries no certificate
#                         identity (name or email); not installed.
#
# Requirements: Xcode, CocoaPods dependencies in Pods/ (checked in), and for local OCR models
# the ONNX Runtime 1.32.0 package: download Microsoft.ML.OnnxRuntime 1.32.0 from NuGet, unzip it
# to vendor/onnxruntime-1.32.0 in the repository root (git-ignored), or set ORT_DIR.
# The general OCR model (~17 MB recognition, downloaded once into vendor/ocr-models; ~5 MB detection,
# from windows/models) is bundled.
#
# What it does:
#   1. Release build with Xcode 26.3, ad-hoc signed (no Apple developer account needed).
#   2. Renames the app to YMtranslate (CFBundleName and CFBundleDisplayName, incl. localizations).
#      Safe because String+EncryptAES.swift now pins its key to "Easydict" instead of CFBundleName.
#   3. Own bundle ID / URL scheme (com.ymtranslate.app, ymtranslate://), so it does not clash
#      with the official Easydict. Updates come from YMtranslate's own GitHub releases (Sparkle,
#      EdDSA-signed appcast); there is no crash reporting or analytics.
#   4. Strips debug symbols and drops Intel code (Apple Silicon only): ~280 MB -> ~80 MB.
#   5. Moves the previous /Applications/YMtranslate.app to the Trash and installs the new one.
set -euo pipefail

INSTALL=1
MAKE_DMG=0
case "${1:-}" in
  --no-install) INSTALL=0 ;;
  --dmg) INSTALL=0; MAKE_DMG=1 ;;
esac

SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DERIVED="${YM_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/YMtranslate}"
DEST="/Applications/YMtranslate.app"
BUNDLE_ID="com.ymtranslate.app"
STAGE="$(mktemp -d /tmp/ymtranslate-stage.XXXXXX)"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
PB=/usr/libexec/PlistBuddy

echo "==> Building (Release)..."
cd "$SRC_DIR"
xcodebuild -workspace Easydict.xcworkspace -scheme Easydict -configuration Release \
  -jobs "${YM_BUILD_JOBS:-3}" \
  -derivedDataPath "$DERIVED" build \
  DEVELOPMENT_TEAM= CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual CODE_SIGN_ENTITLEMENTS= \
  "OTHER_SWIFT_FLAGS=\$(inherited) -file-prefix-map $HOME=~" "OTHER_CFLAGS=\$(inherited) -ffile-prefix-map=$HOME=~" \
  ASSETCATALOG_COMPILER_APPICON_NAME=AppIcon-YM "EXCLUDED_SOURCE_FILE_NAMES=Easydict-26.icon Easydict-27.icon" \
  > "$STAGE/build.log" 2>&1 || { grep -E "error:" "$STAGE/build.log" | sort -u | head -20; echo "Build failed, full log: $STAGE/build.log"; exit 1; }

echo "==> Packaging as YMtranslate..."
APP="$STAGE/YMtranslate.app"
ditto "$DERIVED/Build/Products/Release/Easydict.app" "$APP"
# Incremental builds can retain the upstream icons in the product directory.
rm -f "$APP/Contents/Resources/Easydict-26.icns" "$APP/Contents/Resources/Easydict-27.icns"
PLIST="$APP/Contents/Info.plist"
$PB -c "Set :CFBundleName YMtranslate" "$PLIST"
$PB -c "Set :CFBundleDisplayName YMtranslate" "$PLIST"
$PB -c "Set :CFBundleIdentifier $BUNDLE_ID" "$PLIST"
$PB -c "Set :CFBundleURLTypes:0:CFBundleURLName $BUNDLE_ID" "$PLIST"
$PB -c "Set :CFBundleURLTypes:0:CFBundleURLSchemes:0 ymtranslate" "$PLIST"
# Permission prompts in Info.plist itself (used when no localization overrides them).
/usr/bin/python3 -I - "$PLIST" <<'PY'
import plistlib, sys
path = sys.argv[1]
with open(path, "rb") as f:
    info = plistlib.load(f)
for key, value in info.items():
    if key.endswith("UsageDescription") and isinstance(value, str):
        info[key] = value.replace("Easydict", "YMtranslate")
with open(path, "wb") as f:
    plistlib.dump(info, f)
PY
for strings in "$APP"/Contents/Resources/*.lproj/InfoPlist.strings; do
  if plutil -convert xml1 -o - "$strings" 2>/dev/null | grep -q "CFBundle\(Display\)\{0,1\}Name"; then
    plutil -convert xml1 "$strings"
    for key in CFBundleName CFBundleDisplayName; do
      $PB -c "Set :$key YMtranslate" "$strings" 2>/dev/null || true
    done
  fi
done
# Interface texts and permission prompts say "Easydict" (e.g. "enable Easydict in System Settings");
# rename them in the packaged translations only. Values are changed, lookup keys are left alone.
/usr/bin/python3 -I - "$APP/Contents/Resources" <<'PY'
import pathlib, plistlib, subprocess, sys
for path in pathlib.Path(sys.argv[1]).glob("*.lproj/*.strings"):
    if path.name not in ("Localizable.strings", "InfoPlist.strings"):
        continue
    xml = subprocess.run(["plutil", "-convert", "xml1", "-o", "-", str(path)], capture_output=True)
    if xml.returncode != 0:
        continue
    table = plistlib.loads(xml.stdout)
    # Attribution must keep naming the original project.
    keep = {"NSHumanReadableCopyright", "setting.about.license_notice"}
    changed = {k: (v if k in keep else v.replace("Easydict", "YMtranslate")) for k, v in table.items() if isinstance(v, str)}
    if changed != {k: v for k, v in table.items() if isinstance(v, str)}:
        table.update(changed)
        path.write_bytes(plistlib.dumps(table, fmt=plistlib.FMT_XML))
PY

echo "==> Bundling ONNX Runtime (local OCR models)..."
ORT_VERSION="1.32.0"
if [ -z "${ORT_DIR:-}" ]; then
  ORT_DIR="$SRC_DIR/vendor/onnxruntime-$ORT_VERSION"
  # Also accept a vendor/ folder next to the repository.
  [ -d "$ORT_DIR" ] || ORT_DIR="$SRC_DIR/../vendor/onnxruntime-$ORT_VERSION"
fi
ORT_DYLIB="$ORT_DIR/runtimes/osx-arm64/native/libonnxruntime.dylib"
if [ -f "$ORT_DYLIB" ]; then
  mkdir -p "$APP/Contents/Frameworks"
  cp "$ORT_DYLIB" "$APP/Contents/Frameworks/libonnxruntime.dylib"
  # MIT license notices of the bundled runtime.
  cp "$SRC_DIR/ThirdPartyLicenses/onnxruntime/LICENSE" "$APP/Contents/Resources/onnxruntime-LICENSE.txt"
  cp "$SRC_DIR/ThirdPartyLicenses/onnxruntime/ThirdPartyNotices.txt" "$APP/Contents/Resources/onnxruntime-ThirdPartyNotices.txt"
else
  echo "    warning: $ORT_DYLIB missing, local OCR models will be unavailable"
fi

echo "==> Bundling the general OCR model (PP-OCRv5 mobile rec)..."
# The default OCR service is the local general model, so it ships inside the app and works offline
# right after install. Downloaded once into a git-ignored cache (vendor/ocr-models, or set
# YM_OCR_MODEL_CACHE); URLs and SHA-256 match LocalOCRModel.general in LocalOCRModelStore.swift.
OCR_MODEL_BASE="https://huggingface.co/PaddlePaddle/PP-OCRv5_mobile_rec_onnx/resolve/ed152b8b495f84de93cda5709d768548a9127622"
if [ -z "${YM_OCR_MODEL_CACHE:-}" ]; then
  # Same vendor/ folder as ONNX Runtime (in or next to the repository).
  VENDOR_DIR="$SRC_DIR/vendor"
  [ -d "$VENDOR_DIR" ] || [ ! -d "$SRC_DIR/../vendor" ] || VENDOR_DIR="$SRC_DIR/../vendor"
  YM_OCR_MODEL_CACHE="$VENDOR_DIR/ocr-models/paddle-general"
fi
OCR_MODEL_CACHE="$YM_OCR_MODEL_CACHE"
# A copy the app downloaded earlier saves the download.
OCR_MODEL_LOCAL="$HOME/Library/Application Support/$BUNDLE_ID/LocalOCRModels/paddle-general"
OCR_MODEL_DEST="$APP/Contents/Resources/LocalOCRModels/paddle-general"
mkdir -p "$OCR_MODEL_CACHE" "$OCR_MODEL_DEST"
for entry in \
  "inference.onnx da72dc72ca4dc220df0dfde68c1dedc31c58d3e76a25871122e5056227d50092" \
  "inference.yml 5dfeb2777f6d0db8177d8128a8acfcf6e6276dc4ac73ea3bf0dc06d6a5e85d8e"; do
  name="${entry%% *}"
  sha="${entry##* }"
  cached="$OCR_MODEL_CACHE/$name"
  if [ ! -f "$cached" ] && [ -f "$OCR_MODEL_LOCAL/$name" ] \
    && [ "$(shasum -a 256 "$OCR_MODEL_LOCAL/$name" | cut -d' ' -f1)" = "$sha" ]; then
    cp "$OCR_MODEL_LOCAL/$name" "$cached"
  fi
  if [ ! -f "$cached" ] || [ "$(shasum -a 256 "$cached" | cut -d' ' -f1)" != "$sha" ]; then
    echo "    downloading $name"
    curl -fL --retry 3 --silent --show-error -o "$cached.part" "$OCR_MODEL_BASE/$name" \
      || { rm -f "$cached.part"; echo "error: could not download $name"; exit 1; }
    [ "$(shasum -a 256 "$cached.part" | cut -d' ' -f1)" = "$sha" ] \
      || { rm -f "$cached.part"; echo "error: checksum mismatch for $name"; exit 1; }
    mv "$cached.part" "$cached"
  fi
  # Readable by every user (a copy from Application Support is owner-only).
  install -m 644 "$cached" "$OCR_MODEL_DEST/$name"
done

# Text detection: the same upstream PP-OCRv5 mobile det model the Windows build ships, kept in the
# repository (windows/models/ppocrv5-mobile/det.onnx = upstream inference.onnx).
DET_SRC="$SRC_DIR/windows/models/ppocrv5-mobile/det.onnx"
DET_SHA="a431985659dc921974177a95adcfbb90fd9e51989a5e04d70d0b75f597b6e61d"
[ -f "$DET_SRC" ] && [ "$(shasum -a 256 "$DET_SRC" | cut -d' ' -f1)" = "$DET_SHA" ] \
  || { echo "error: $DET_SRC is missing or does not match the pinned checksum"; exit 1; }
install -m 644 "$DET_SRC" "$OCR_MODEL_DEST/det.onnx"

echo "==> Slimming (strip symbols, Apple Silicon only)..."
BIN="$APP/Contents/MacOS/Easydict"
lipo "$BIN" -thin arm64 -output "$BIN.arm64" && mv "$BIN.arm64" "$BIN"
strip -x "$BIN" 2>/dev/null || true
while IFS= read -r -d '' f; do
  if lipo -info "$f" 2>/dev/null | grep -q x86_64; then lipo "$f" -thin arm64 -output "$f.thin" && mv "$f.thin" "$f"; fi
done < <(find "$APP/Contents/Frameworks" -type f -print0)
# Also strip the frameworks built here (CocoaPods): their symbol tables list object files by
# absolute build path, which would put the builder's home folder into a published app.
while IFS= read -r -d '' f; do
  if file "$f" | grep -q "Mach-O"; then strip -S -x "$f" 2>/dev/null || true; fi
done < <(find "$APP/Contents/Frameworks" -path "*.framework/*" -type f -print0)
echo "==> Signing..."
# Sign with a stable certificate so macOS keeps Accessibility / Screen Recording permissions
# across reinstalls. Ad-hoc signatures are identified by a per-build hash (cdhash), so every
# rebuild would look like a new app. Uses the first valid "Apple Development" identity in the
# keychain (an expired one may sit next to it, so pick by hash); falls back to ad-hoc.
SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development/ {print $2; exit}')"
if [ "$MAKE_DMG" -eq 1 ]; then
  # A development certificate is not trusted on other Macs anyway, and its name shows in the app.
  SIGN_ID="-"
elif [ -z "$SIGN_ID" ]; then
  echo "    warning: no valid Apple Development certificate, signing ad-hoc (permissions reset on reinstall)"
  SIGN_ID="-"
fi
if [ "$MAKE_DMG" -eq 1 ]; then
  # Sign afresh: re-signing over Xcode's ad-hoc signature leaves the renamed Info.plist unsealed,
  # so drop the old signature first. The app has no entitlements, so nothing needs preserving.
  for fw in "$APP"/Contents/Frameworks/*; do
    # e.g. ONNX Runtime ships with a timestamped Microsoft signature that ad-hoc --force refuses.
    codesign --remove-signature "$fw"
    codesign --force --deep --sign - --timestamp=none "$fw" >/dev/null
  done
  codesign --remove-signature "$APP"
  codesign --force --sign - --timestamp=none "$APP" >/dev/null
else
  for fw in "$APP"/Contents/Frameworks/*; do
    codesign --force --deep --sign "$SIGN_ID" --timestamp=none \
      --preserve-metadata=identifier,entitlements,flags,runtime "$fw" >/dev/null
  done
  codesign --force --sign "$SIGN_ID" --timestamp=none \
    --preserve-metadata=entitlements,flags,runtime "$APP" >/dev/null
fi
codesign --verify --deep --strict "$APP"

# Build paths (e.g. the home folder) must not end up in a published binary.
if strings "$APP/Contents/MacOS/Easydict" | grep -q "$HOME"; then
  echo "    warning: the binary still contains $HOME paths"
fi

if [ "$MAKE_DMG" -eq 1 ]; then
  VERSION="$($PB -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")"
  DMG_DIR="$SRC_DIR/build"
  DMG="$DMG_DIR/YMtranslate-$VERSION.dmg"
  mkdir -p "$DMG_DIR"
  DMG_ROOT="$STAGE/dmg"
  mkdir -p "$DMG_ROOT"
  ditto "$APP" "$DMG_ROOT/YMtranslate.app"
  ln -s /Applications "$DMG_ROOT/Applications"
  rm -f "$DMG"
  hdiutil create -volname "YMtranslate $VERSION" -srcfolder "$DMG_ROOT" -ov -format UDZO "$DMG" >/dev/null
  hdiutil verify "$DMG" >/dev/null
  echo "==> Done: $DMG"
  shasum -a 256 "$DMG"
  exit 0
fi

if [ "$INSTALL" -eq 0 ]; then
  echo "==> Done (not installed): $APP"
  exit 0
fi

echo "==> Installing to $DEST ..."
osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
sleep 2
pkill -f "$DEST/Contents/MacOS/" 2>/dev/null || true
if [ -e "$DEST" ]; then
  # Move the old copy to the Trash (recoverable). Fall back to moving it there directly.
  osascript -e "tell application \"Finder\" to delete POSIX file \"$DEST\"" >/dev/null 2>&1 \
    || mv "$DEST" "$HOME/.Trash/YMtranslate $(date +%Y%m%d-%H%M%S).app"
  for _ in 1 2 3 4 5 6 7 8 9 10; do [ -e "$DEST" ] || break; sleep 0.5; done
fi
if ! ditto "$APP" "$DEST"; then
  echo "Install failed. The new build is still at: $APP"
  echo "The previous version is in the Trash (Put Back restores it)."
  exit 1
fi
# ditto keeps the build product's old folder dates; Finder keys its icon cache on them, so it would
# keep showing an earlier icon. Fresh dates make Finder and the Dock read the current icon.
touch "$DEST" "$DEST/Contents" "$DEST/Contents/Info.plist"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST"

# Clean up settings of the removed crash reporting and analytics features. Sparkle's own keys
# (SUEnableAutomaticChecks, SULastCheckTime, ...) belong to the in-app updater again and stay.
for key in EZConfiguration_kAllowCrashLogKey EZConfiguration_kAllowAnalyticsKey EZConfiguration_kIncludeBetaUpdatesKey; do
  defaults delete "$BUNDLE_ID" "$key" >/dev/null 2>&1 || true
done

# Refresh the Spotlight / launcher index so the new name shows up.
mdimport "$DEST" 2>/dev/null || true

open "$DEST"
echo "==> Done: $(du -sh "$DEST" | cut -f1) installed at $DEST (staging dir: $STAGE)"
