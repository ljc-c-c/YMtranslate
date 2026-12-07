#!/bin/bash
# Build a YMtranslate release for macOS, Windows and iOS; the Mac and Windows in-app updaters find it.
#
# Usage:  bash scripts/release-ymtranslate.sh <version> [--notes notes.md] [--publish]
#           <version>   e.g. 1.5.1; written to every app (Mac and iOS build numbers are bumped by one).
#           --notes     Markdown release notes, shown by both updaters and on GitHub.
#           --publish   create GitHub release v<version> in ljc-c-c/YMtranslate and upload the files.
#                       Without it, everything is only staged in build/release/v<version>/.
#
# Both updaters read the *latest* GitHub release:
#   macOS   Sparkle  → https://github.com/ljc-c-c/YMtranslate/releases/latest/download/appcast.xml
#   Windows electron-updater → latest.yml in the latest release (one file lists x64 and arm64).
# The Sparkle EdDSA private key lives in this Mac's Keychain (account "ymtranslate"). Back it up
# once with: generate_keys --account ymtranslate -x ymtranslate-sparkle-private-key.txt
set -euo pipefail

REPO="ljc-c-c/YMtranslate"
VERSION="${1:-}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "usage: $0 <x.y.z> [--notes file] [--publish]"; exit 1; }
shift
NOTES=""
PUBLISH=0
while [ $# -gt 0 ]; do
  case "$1" in
    --notes) NOTES="$2"; shift 2 ;;
    --publish) PUBLISH=1; shift ;;
    *) echo "unknown option $1"; exit 1 ;;
  esac
done

SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WIN_DIR="${YM_WINDOWS_DIR:-$SRC_DIR/windows}"
IOS_DIR="$SRC_DIR/iOS"
DERIVED="${YM_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/YMtranslate}"
SPARKLE_BIN="$DERIVED/SourcePackages/artifacts/sparkle/Sparkle/bin"
OUT="$SRC_DIR/build/release/v$VERSION"
TAG="v$VERSION"
BASE_URL="https://github.com/$REPO/releases/download/$TAG"
PBXPROJ="$SRC_DIR/Easydict.xcodeproj/project.pbxproj"

[ -d "$WIN_DIR" ] || { echo "Windows project not found: $WIN_DIR (set YM_WINDOWS_DIR)"; exit 1; }
mkdir -p "$OUT"

echo "==> Setting version $VERSION"
BUILD=$(grep -m1 -E 'CURRENT_PROJECT_VERSION = [0-9]{2,};' "$PBXPROJ" | grep -oE '[0-9]+')
BUILD=$((BUILD + 1))
/usr/bin/sed -i '' -E "s/MARKETING_VERSION = [0-9]+\.[0-9]+\.[0-9]+;/MARKETING_VERSION = $VERSION;/; s/CURRENT_PROJECT_VERSION = [0-9]{2,};/CURRENT_PROJECT_VERSION = $BUILD;/" "$PBXPROJ"
(cd "$WIN_DIR" && npm pkg set version="$VERSION" >/dev/null)
IOS_BUILD=$(grep -oE 'CURRENT_PROJECT_VERSION: "[0-9]+"' "$IOS_DIR/project.yml" | grep -oE '[0-9]+')
/usr/bin/sed -i '' -E "s/MARKETING_VERSION: \"[0-9.]+\"/MARKETING_VERSION: \"$VERSION\"/; s/CURRENT_PROJECT_VERSION: \"[0-9]+\"/CURRENT_PROJECT_VERSION: \"$((IOS_BUILD + 1))\"/" "$IOS_DIR/project.yml"

# Release notes: Markdown for GitHub, HTML for Sparkle, plain text for Windows (latest.yml).
NOTES_MD="$OUT/notes.md"
if [ -n "$NOTES" ]; then cp "$NOTES" "$NOTES_MD"; else printf 'YMtranslate %s\n' "$VERSION" > "$NOTES_MD"; fi

echo "==> Building macOS DMG"
bash "$SRC_DIR/scripts/build-ymtranslate.sh" --dmg
DMG="$SRC_DIR/build/YMtranslate-$VERSION.dmg"
[ -f "$DMG" ] || { echo "DMG missing: $DMG"; exit 1; }
cp "$DMG" "$OUT/"

echo "==> Signing the DMG for Sparkle"
[ -x "$SPARKLE_BIN/sign_update" ] || { echo "Sparkle tools not found in $SPARKLE_BIN (build once with Xcode)"; exit 1; }
SIGNATURE=$("$SPARKLE_BIN/sign_update" --account ymtranslate "$OUT/YMtranslate-$VERSION.dmg")
MOUNT=$(mktemp -d /tmp/ym-dmg.XXXXXX)
hdiutil attach -nobrowse -readonly -mountpoint "$MOUNT" "$DMG" >/dev/null
INFO="$MOUNT/YMtranslate.app/Contents/Info.plist"
BUNDLE_VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$INFO")
MIN_OS=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$INFO" 2>/dev/null || echo "13.0")
# The default OCR service is the bundled general model; a DMG without it would fall back to Apple OCR.
OCR_MODEL="$MOUNT/YMtranslate.app/Contents/Resources/LocalOCRModels/paddle-general"
HAS_OCR_MODEL=0
[ -f "$OCR_MODEL/inference.onnx" ] && [ -f "$OCR_MODEL/inference.yml" ] && [ -f "$OCR_MODEL/det.onnx" ] && HAS_OCR_MODEL=1
hdiutil detach "$MOUNT" >/dev/null
[ "$HAS_OCR_MODEL" -eq 1 ] || { echo "The DMG's app lacks the bundled general OCR model"; exit 1; }
NOTES_HTML=$(/usr/bin/python3 -I - "$NOTES_MD" <<'PY'
import html, re, sys
out, in_list = [], False
for line in open(sys.argv[1], encoding="utf-8").read().splitlines():
    m = re.match(r"^\s*[-*]\s+(.*)", line)
    if m:
        if not in_list: out.append("<ul>"); in_list = True
        out.append(f"<li>{html.escape(m.group(1))}</li>"); continue
    if in_list: out.append("</ul>"); in_list = False
    h = re.match(r"^(#{1,3})\s+(.*)", line)
    if h: out.append(f"<h{len(h.group(1)) + 1}>{html.escape(h.group(2))}</h{len(h.group(1)) + 1}>")
    elif line.strip(): out.append(f"<p>{html.escape(line)}</p>")
if in_list: out.append("</ul>")
print("\n".join(out))
PY
)
cat > "$OUT/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>YMtranslate</title>
    <link>https://github.com/$REPO</link>
    <language>zh-CN</language>
    <item>
      <title>YMtranslate $VERSION</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$BUNDLE_VERSION</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MIN_OS</sparkle:minimumSystemVersion>
      <description><![CDATA[
$NOTES_HTML
      ]]></description>
      <enclosure url="$BASE_URL/YMtranslate-$VERSION.dmg" $SIGNATURE type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML

echo "==> Building Windows x64 and arm64"
(cd "$WIN_DIR" && rm -rf dist && npm run dist >/dev/null && cp dist/latest.yml dist/latest-x64.yml && npm run dist:arm64 >/dev/null && cp dist/latest.yml dist/latest-arm64.yml)
# One latest.yml for both architectures: electron-updater picks the file whose name contains
# process.arch (x64 / arm64). Top-level path and sha512 stay on x64 for older clients.
/usr/bin/python3 -I - "$WIN_DIR/dist" "$NOTES_MD" "$OUT/latest.yml" <<'PY'
import re, sys
dist, notes, out = sys.argv[1:4]
def parse(path):
    text = open(path, encoding="utf-8").read()
    files = re.findall(r"  - url: (.+)\n    sha512: (.+)\n    size: (\d+)(?:\n    blockMapSize: (\d+))?", text)
    head = dict(re.findall(r"^(version|path|sha512|releaseDate): (.+)$", text, re.M))
    return head, files
x64, fx = parse(f"{dist}/latest-x64.yml")
_, fa = parse(f"{dist}/latest-arm64.yml")
lines = [f"version: {x64['version']}", "files:"]
for url, sha, size, bm in fx + fa:
    lines += [f"  - url: {url}", f"    sha512: {sha}", f"    size: {size}"] + ([f"    blockMapSize: {bm}"] if bm else [])
note = open(notes, encoding="utf-8").read().strip().splitlines() or [""]
lines += [f"path: {x64['path']}", f"sha512: {x64['sha512']}", f"releaseDate: {x64['releaseDate']}", "releaseNotes: |-"]
lines += [f"  {line}" for line in note]
open(out, "w", encoding="utf-8").write("\n".join(lines) + "\n")
PY
cp "$WIN_DIR"/dist/YMtranslate-"$VERSION"-{x64,arm64}.exe "$WIN_DIR"/dist/YMtranslate-"$VERSION"-{x64,arm64}.exe.blockmap "$WIN_DIR"/dist/YMtranslate-"$VERSION"-{x64,arm64}.zip "$OUT/"

echo "==> Building the unsigned iOS IPA"
IPA=$(bash "$IOS_DIR/scripts/build-ipa.sh" | tail -1)
cp "$IPA" "$OUT/YMtranslate-iOS-$VERSION-unsigned.ipa"
# Software source for 全能签 / 轻松签: a copy in the repository keeps one subscription address
# (raw.githubusercontent.com or jsDelivr), and the release carries it too.
/usr/bin/python3 -I "$SRC_DIR/scripts/make-ios-source.py" "$VERSION" "$OUT/YMtranslate-iOS-$VERSION-unsigned.ipa" \
  "$NOTES_MD" "$OUT/ymtranslate-ios-source.json"
cp "$OUT/ymtranslate-ios-source.json" "$IOS_DIR/source.json"

echo "==> Staged in $OUT"
ls -la "$OUT"

if [ "$PUBLISH" -eq 1 ]; then
  echo "==> Publishing $TAG to $REPO"
  gh release create "$TAG" --repo "$REPO" --title "YMtranslate $VERSION" --notes-file "$NOTES_MD" \
    "$OUT/YMtranslate-$VERSION.dmg" "$OUT/appcast.xml" "$OUT/latest.yml" \
    "$OUT"/YMtranslate-"$VERSION"-{x64,arm64}.exe "$OUT"/YMtranslate-"$VERSION"-{x64,arm64}.exe.blockmap \
    "$OUT"/YMtranslate-"$VERSION"-{x64,arm64}.zip "$OUT/YMtranslate-iOS-$VERSION-unsigned.ipa" \
    "$OUT/ymtranslate-ios-source.json"
  echo "==> Done: https://github.com/$REPO/releases/tag/$TAG"
else
  echo "Not published. Re-run with --publish to create the GitHub release."
fi
