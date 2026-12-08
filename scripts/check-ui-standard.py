#!/usr/bin/env python3
"""Checks buttons against docs/design-docs/ui-standard.md (section 7).

Flags, in the files the standard covers:
- Windows renderer stylesheets and the manga reader overlays: button rules that hard-code a size or
  corner radius instead of the standard (--btn-* tokens, a 999px capsule or a 50% circle), and
  gradient button backgrounds;
- Mac settings pages and the iOS app: in-page buttons with the system .bordered,
  .borderedProminent or .borderless styles instead of the standard components;
- the iOS app: RoundedRectangle corner radii written as numbers instead of AppMetrics.Radius.

A line ending in a comment with "ui-standard: allow <reason>" is exempt. Exits 1 on violations.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ALLOW = "ui-standard: allow"

# Stylesheets: (path glob, whether every rule is button-related).
STYLE_SOURCES = [
    "windows/src/renderer/**/*.css",
    "Easydict/Swift/Feature/MangaDex/MangaDexReader.js",
    "windows/manga-extension/reader.js",
    "iOS/Resources/MangaDexReader.js",
    "iOS/Resources/MangaReaderMobile.css",
]
# Component definitions: the one place where the standard sizes are written as numbers.
STYLE_EXEMPT = {"windows/src/renderer/common/theme.css"}

SWIFT_STYLE_SOURCES = [
    "Easydict/Swift/View/SettingView/Tabs/**/*.swift",
    "iOS/Sources/App/**/*.swift",
    "iOS/Sources/Reader/**/*.swift",
]
SWIFT_RADIUS_SOURCES = ["iOS/Sources/App/**/*.swift", "iOS/Sources/Reader/**/*.swift"]
SWIFT_EXEMPT = {"iOS/Sources/App/DesignSystem.swift"}

BUTTON_SELECTOR = re.compile(r"(^|[\s,>+~(])(button\b|\.[\w-]*-btn\b|\.btn\b|\.pill\b|\.icon-button\b)")
RULE = re.compile(r"([^{}]+)\{([^{}]*)\}")
SIZE_DECL = re.compile(r"(?<![\w-])(height|min-height|border-radius)\s*:\s*([^;}]+)")
# The standard sizes themselves (desktop 24/28/36, iOS 36/44/50) are fine where no tokens exist.
ALLOWED_VALUE = re.compile(r"^\s*(var\(--btn-[\w-]+\)|calc\(var\(--btn-[\w-]+\)[^;]*\)|999px|50%|100%|inherit|auto|0|none"
                           r"|(24|28|36|44|50)px)\s*(!important)?\s*$")
SYSTEM_STYLE = re.compile(r"\.buttonStyle\(\s*\.(bordered|borderedProminent|borderless)\s*\)")
LITERAL_RADIUS = re.compile(r"RoundedRectangle\(\s*cornerRadius:\s*[0-9]")


def files(patterns: list[str]) -> list[Path]:
    found: list[Path] = []
    for pattern in patterns:
        found.extend(sorted(ROOT.glob(pattern)))
    return found


def line_of(text: str, offset: int) -> int:
    return text.count("\n", 0, offset) + 1


def check_styles(path: Path, problems: list[str]) -> None:
    rel = path.relative_to(ROOT).as_posix()
    if rel in STYLE_EXEMPT:
        return
    text = path.read_text(encoding="utf-8")
    lines = text.split("\n")
    for rule in RULE.finditer(text):
        selector = rule.group(1).strip().split("\n")[-1]
        if not BUTTON_SELECTOR.search(selector):
            continue
        # Only the size of the button itself counts: rules for an icon or text inside it do not.
        if re.search(r"(button|-btn|\.btn|\.pill|\.icon-button)[^,{]*\s+(svg|span|img|\.[\w-]*(icon|glyph|badge|chev|tri|label|dot)[\w-]*)\b", selector):
            continue
        if re.search(r"::?(before|after)\b", selector):
            continue
        body_start = rule.start(2)
        for decl in SIZE_DECL.finditer(rule.group(2)):
            value = decl.group(2)
            number = line_of(text, body_start + decl.start())
            if ALLOW in lines[number - 1] or ALLOWED_VALUE.match(value):
                continue
            problems.append(f"{rel}:{number}: button {decl.group(1)} `{value.strip()}` is not a standard size "
                            "(use the --btn-* tokens, a 999px capsule or a 50% circle)")
        for gradient in re.finditer(r"background(-image)?\s*:[^;}]*linear-gradient", rule.group(2)):
            number = line_of(text, body_start + gradient.start())
            if ALLOW not in lines[number - 1]:
                problems.append(f"{rel}:{number}: gradient button background (the standard uses solid fills)")


def check_swift(path: Path, problems: list[str], radii: bool) -> None:
    rel = path.relative_to(ROOT).as_posix()
    if rel in SWIFT_EXEMPT:
        return
    for number, line in enumerate(path.read_text(encoding="utf-8").split("\n"), start=1):
        if ALLOW in line or line.lstrip().startswith("//"):
            continue
        if SYSTEM_STYLE.search(line):
            problems.append(f"{rel}:{number}: system button style; use SettingActionButton / SettingIconButton "
                            "(Mac) or AppButtonStyle / appIconButton (iOS)")
        if radii and LITERAL_RADIUS.search(line):
            problems.append(f"{rel}:{number}: literal corner radius; use AppMetrics.Radius")


def main() -> int:
    problems: list[str] = []
    for path in files(STYLE_SOURCES):
        check_styles(path, problems)
    radius_files = set(files(SWIFT_RADIUS_SOURCES))
    for path in files(SWIFT_STYLE_SOURCES):
        check_swift(path, problems, radii=path in radius_files)
    for path in radius_files - set(files(SWIFT_STYLE_SOURCES)):
        check_swift(path, problems, radii=True)
    for problem in problems:
        print(problem)
    print(f"ui-standard: {len(problems)} problem(s)" if problems else "ui-standard: ok")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
