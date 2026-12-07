#!/usr/bin/env python3
"""Writes the iOS software source (全能签 / 轻松签, also readable by AltStore-style clients).

Usage: make-ios-source.py <version> <ipa> <notes.md> <output.json>

The file lists the unsigned IPA of the given GitHub release. Subscribed clients see each new
version as an update and sign it with the user's own certificate. Field names cover both formats
in use (downUrl / downloadURL, bundleId / bundleIdentifier, icon / iconURL).
"""
import json
import os
import re
import sys
from datetime import datetime, timedelta, timezone

REPO = "ljc-c-c/YMtranslate"
BUNDLE_ID = "com.ymtranslate.ios"
MIN_IOS = "17.0"
ICON = f"https://raw.githubusercontent.com/{REPO}/dev/windows/assets/app-icon.png"


def main() -> None:
    version, ipa, notes_path, out = sys.argv[1:5]
    notes = open(notes_path, encoding="utf-8").read().strip()
    # The release notes start with a "## YMtranslate x.y.z" title and end with download links.
    notes = re.sub(r"^#+ YMtranslate [^\n]*\n+", "", notes)
    notes = re.split(r"\n#+ 下载\n", notes)[0].strip()
    url = f"https://github.com/{REPO}/releases/download/v{version}/YMtranslate-iOS-{version}-unsigned.ipa"
    date = datetime.now(timezone(timedelta(hours=8))).replace(microsecond=0).isoformat()
    size = os.path.getsize(ipa)
    app = {
        "name": "YMtranslate",
        "type": "4",
        "version": version,
        "versionDate": date,
        "versionDescription": notes,
        "bundleId": BUNDLE_ID,
        "bundleIdentifier": BUNDLE_ID,
        "identifier": BUNDLE_ID,
        "downUrl": url,
        "downloadURL": url,
        "size": str(size),
        "icon": ICON,
        "iconURL": ICON,
        "tintColor": "#C96442",
        "minIos": MIN_IOS,
    }
    source = {
        "name": "YMtranslate",
        "identifier": f"https://github.com/{REPO}",
        "sourceURL": f"https://github.com/{REPO}",
        "sourceicon": ICON,
        "message": "YMtranslate 未签名 IPA，用全能签 / 轻松签添加本源后，用自己的证书签名安装；有新版会在源里显示更新。",
        "apps": [app],
    }
    with open(out, "w", encoding="utf-8") as handle:
        json.dump(source, handle, ensure_ascii=False, indent=2)
        handle.write("\n")


if __name__ == "__main__":
    main()
