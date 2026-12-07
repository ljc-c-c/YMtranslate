#!/bin/bash
# Copy the parts shared with YMtranslate for Mac into this project:
# the reader script, the detection code and the OCR engine. Run it after the Mac app changes them,
# then rebuild. iPhone-only changes live in MangaReaderMobile.js/.css and are not touched.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MAC="${MAC_SRC:-$HERE/../Easydict}"
M="$MAC/Swift/Feature/MangaDex"
cp "$M/MangaDexReader.js" "$HERE/Resources/"
# WebKit on iOS 18 has no Navigation API: follow page turns with the shim in MangaReaderTouch.js.
sed -i '' "s/    window.navigation?.addEventListener('currententrychange'/    (window.navigation ?? window.__ymNavigation)?.addEventListener('currententrychange'/" \
  "$HERE/Resources/MangaDexReader.js"
grep -q "window.__ymNavigation" "$HERE/Resources/MangaDexReader.js" || echo "WARNING: re-apply the __ymNavigation line in MangaDexReader.js by hand"
for f in MangaBubbleDetector MangaTextDetector MangaTextEraser; do cp "$M/$f.swift" "$HERE/Sources/Detection/"; done
echo "Copied MangaDexReader.js, MangaBubbleDetector, MangaTextDetector, MangaTextEraser."
echo "Compare by hand (they carry iOS changes): ComicTextDetector.swift, BubblePop.swift, LocalOCREngine.swift,"
echo "MangaDexTranslation.swift, MangaReaderTab.swift."
