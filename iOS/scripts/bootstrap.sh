#!/bin/bash
# Fetch what the iOS app needs but the repository does not store, then generate the Xcode project:
#   - ONNX Runtime 1.32.0 for iOS (from the official NuGet package, same version as the Mac app)
#   - the text and bubble detectors (copied from the Mac app's sources in this repository)
#   - the on-device OCR models (pinned Hugging Face revisions, checked by SHA-256)
# Requires: curl, unzip, shasum, xcodegen (brew install xcodegen).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
HERE="$(pwd)"
MANGA="$HERE/../Easydict/Swift/Feature/MangaDex"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

ORT_VERSION="1.32.0"
if [ ! -d Vendor/onnxruntime.xcframework ]; then
  echo "==> ONNX Runtime $ORT_VERSION for iOS"
  curl -fL --progress-bar -o "$TMP/ort.nupkg" \
    "https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/$ORT_VERSION/microsoft.ml.onnxruntime.$ORT_VERSION.nupkg"
  unzip -q -o "$TMP/ort.nupkg" 'runtimes/ios/native/onnxruntime.xcframework.zip' -d "$TMP"
  mkdir -p Vendor
  unzip -q -o "$TMP/runtimes/ios/native/onnxruntime.xcframework.zip" -d Vendor
  rm -rf Vendor/onnxruntime.xcframework/ios-arm64_x86_64-maccatalyst
fi

echo "==> Detection models"
mkdir -p Resources/Models/paddle-general Resources/Models/manga
cp "$MANGA/ComicTextDetector.onnx" "$MANGA/BubblePop.onnx" Resources/Models/
cp "$MANGA/ComicTextDetector-NOTICE.txt" "$MANGA/BubblePop-LICENSE.txt" Resources/Licenses/

fetch() { # url destination sha256
  if [ -f "$2" ] && [ "$(shasum -a 256 "$2" | cut -d' ' -f1)" = "$3" ]; then return; fi
  echo "    $(basename "$2")"
  curl -fL --progress-bar -o "$2.part" "$1"
  [ "$(shasum -a 256 "$2.part" | cut -d' ' -f1)" = "$3" ] || { echo "SHA-256 mismatch: $2"; rm -f "$2.part"; exit 1; }
  mv "$2.part" "$2"
}

echo "==> OCR models"
P=https://huggingface.co/PaddlePaddle/PP-OCRv5_mobile_rec_onnx/resolve/ed152b8b495f84de93cda5709d768548a9127622
fetch "$P/inference.onnx" Resources/Models/paddle-general/inference.onnx da72dc72ca4dc220df0dfde68c1dedc31c58d3e76a25871122e5056227d50092
fetch "$P/inference.yml" Resources/Models/paddle-general/inference.yml 5dfeb2777f6d0db8177d8128a8acfcf6e6276dc4ac73ea3bf0dc06d6a5e85d8e
M=https://huggingface.co/muscgab/manga-ocr-charspot-small/resolve/72ca29202673880ca9c67b1c02c107535be4472b
fetch "$M/model.onnx" Resources/Models/manga/model.onnx 05fb79760f8e3dbc989b61f23a34c46b511818a2166573ce7e41d994f4403843
fetch "$M/vocab.json" Resources/Models/manga/vocab.json 9f72fc7852b1432bcb61b3b94b2e4cd8abef52b01e9051550a6a3070e2b314d5
fetch "$M/config.json" Resources/Models/manga/config.json fbab49bfbfee9e9fee22e74288202a7928e268e9b03de185aa9e206614b0a65c

echo "==> Xcode project"
xcodegen generate -q
echo "Done. Open YMtranslate.xcodeproj, or run scripts/build-ipa.sh."
