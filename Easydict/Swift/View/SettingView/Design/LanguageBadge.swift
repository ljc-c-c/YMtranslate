//
//  LanguageBadge.swift
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

import AppKit
import CoreText

// MARK: - LanguageBadge

/// A language drawn as a small tile holding a character of its own script. Used instead of country
/// flags, which stand for places rather than languages.
struct LanguageBadge {
    // MARK: Lifecycle

    /// - Parameter code: BCP-47 code of the language, as `Language.code` reports it.
    init(code: String) {
        let style = Self.styles[code] ?? (String(code.prefix(2)).capitalized, .slate)
        self.text = style.0
        self.tint = style.1
    }

    // MARK: Internal

    let text: String
    let tint: SettingTint

    /// Resolution independent: AppKit calls the drawing handler at the scale it needs.
    func makeImage() -> NSImage {
        let text = text
        let colors = tint.nsColors
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }

            let tile = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 5.5, yRadius: 5.5)
            NSGradient(starting: colors.start, ending: colors.end)?.draw(in: tile, angle: -60)

            // Automatic detection stands for every language: a globe instead of a letter. Drawn as
            // paths rather than an SF Symbol, whose padding pushes it off center at this size.
            if text == Self.autoText {
                Self.drawGlobe(in: rect)
                return true
            }

            let isWide = text.unicodeScalars.count > 1
            let base = NSFont.systemFont(ofSize: isWide ? 10 : 12, weight: .bold)
            let font = base.fontDescriptor.withDesign(.rounded).flatMap {
                NSFont(descriptor: $0, size: base.pointSize)
            } ?? base
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                .font: font,
                NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
            ]))
            // Center on the ink, so scripts with tall or hanging letters sit in the middle too.
            let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            guard ink.width > 0, ink.height > 0 else { return true }
            let scale = min(1, (rect.width - 5) / ink.width, (rect.height - 5) / ink.height)

            context.saveGState()
            context.translateBy(x: rect.midX, y: rect.midY)
            context.scaleBy(x: scale, y: scale)
            context.setFillColor(NSColor.white.cgColor)
            context.textPosition = CGPoint(x: -ink.midX, y: -ink.midY)
            CTLineDraw(line, context)
            context.restoreGState()
            return true
        }
        image.isTemplate = false
        return image
    }

    // MARK: Private

    private static let autoText = "\u{1F310}"

    private static let styles: [String: (String, SettingTint)] = [
        "und": (autoText, .slate),
        "zh-Hans": ("简", .blue),
        "zh-Hant": ("繁", .purple),
        "lzh": ("文", .cocoa),
        "en": ("En", .indigo),
        "ja": ("あ", .pink),
        "ko": ("한", .teal),
        "fr": ("Fr", .blue),
        "es": ("Ñ", .peach),
        "ca": ("Ç", .amber),
        "pt": ("Pt", .green),
        "pt-BR": ("BR", .teal),
        "it": ("It", .green),
        "de": ("ß", .amber),
        "ru": ("Я", .red),
        "ar": ("ع", .green),
        "sv": ("Å", .cyan),
        "ro": ("Ă", .indigo),
        "th": ("ก", .purple),
        "sk": ("Ŕ", .blue),
        "nl": ("Ĳ", .peach),
        "hu": ("Ő", .red),
        "el": ("Ω", .cyan),
        "da": ("Ø", .red),
        "fi": ("Ä", .blue),
        "pl": ("Ł", .pink),
        "cs": ("Č", .indigo),
        "tr": ("Ğ", .red),
        "lt": ("Ė", .amber),
        "lv": ("Ā", .cocoa),
        "uk": ("Ї", .cyan),
        "bg": ("Ъ", .green),
        "id": ("Id", .red),
        "ms": ("Ms", .indigo),
        "sl": ("Ž", .teal),
        "et": ("Õ", .blue),
        "vi": ("Ệ", .peach),
        "fa": ("پ", .teal),
        "hi": ("अ", .peach),
        "te": ("అ", .purple),
        "ta": ("அ", .cocoa),
        "ur": ("ٹ", .green),
        "fil": ("Fil", .cyan),
        "km": ("ក", .indigo),
        "lo": ("ກ", .pink),
        "bn": ("অ", .teal),
        "my": ("က", .amber),
        "nb": ("No", .slate),
        "sr-Cyrl": ("Ђ", .purple),
        "hr": ("Đ", .blue),
        "mn-Mong": ("Ө", .cocoa),
        "he": ("א", .cyan),
        "ka": ("ქ", .red),
        "ug": ("ئۇ", .slate),
    ]

    private static func drawGlobe(in rect: NSRect) {
        let radius = min(rect.width, rect.height) * 0.31
        let center = NSPoint(x: rect.midX, y: rect.midY)
        let lineWidth = max(1.1, radius * 0.22)
        let disc = NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        NSColor.white.setStroke()

        let grid = NSBezierPath(ovalIn: disc.insetBy(dx: radius * 0.55, dy: 0))
        grid.move(to: NSPoint(x: disc.minX, y: center.y))
        grid.line(to: NSPoint(x: disc.maxX, y: center.y))
        grid.move(to: NSPoint(x: center.x, y: disc.minY))
        grid.line(to: NSPoint(x: center.x, y: disc.maxY))
        for offset in [-radius * 0.52, radius * 0.52] {
            let half = (radius * radius - offset * offset).squareRoot()
            grid.move(to: NSPoint(x: center.x - half, y: center.y + offset))
            grid.line(to: NSPoint(x: center.x + half, y: center.y + offset))
        }
        grid.lineWidth = lineWidth * 0.8
        grid.lineCapStyle = .round
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(ovalIn: disc).addClip()
        grid.stroke()
        NSGraphicsContext.restoreGraphicsState()

        let outline = NSBezierPath(ovalIn: disc)
        outline.lineWidth = lineWidth
        outline.stroke()
    }
}

// MARK: - LanguageBadgeImages

/// Menu images are shared by every language picker and built once per language. Main thread only.
@objc(EZLanguageBadgeImages)
final class LanguageBadgeImages: NSObject {
    // MARK: Internal

    @objc static let shared = LanguageBadgeImages()

    @objc(imageForCode:)
    func image(forCode code: String) -> NSImage {
        if let image = images[code] {
            return image
        }
        let image = LanguageBadge(code: code).makeImage()
        images[code] = image
        return image
    }

    // MARK: Private

    private var images: [String: NSImage] = [:]
}
