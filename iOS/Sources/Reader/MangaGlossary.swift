//
//  MangaGlossary.swift
//  YMtranslate (iOS), same as the Mac app
//
//  Names and terms a manga's translations have used, kept per series and target language, and the
//  page-aware prompt that carries them to a language model and reads new ones back.
//

import Foundation

// MARK: - MangaGlossary

/// How a manga's names and special terms were translated ("Nanami = 七海"), so later pages, chapters
/// and days translate them the same way. The first translation of a name stays; a series keeps its
/// most recently used entries.
@MainActor
final class MangaGlossary {
    // MARK: Lifecycle

    private init(file: URL? = nil) {
        self.file = file ?? Self.defaultFile
        if let data = try? Data(contentsOf: self.file),
           let stored = try? JSONDecoder().decode([String: [Entry]].self, from: data) {
            self.books = stored
        }
    }

    // MARK: Internal

    struct Entry: Codable, Equatable {
        var source: String
        var target: String
        var used: Date
    }

    static let shared = MangaGlossary()

    /// Entries a series keeps per target language.
    static let limit = 150

    var isEmpty: Bool {
        books.values.allSatisfy(\.isEmpty)
    }

    /// The series' entries whose source name appears in `texts` (a page's bubbles), most used first.
    func entries(series: String, target: String, in texts: [String]) -> [Entry] {
        let key = Self.key(series, target)
        guard var book = books[key], !book.isEmpty else { return [] }
        let page = texts.joined(separator: "\n")
        let now = Date()
        var found: [Entry] = []
        for index in book.indices where Self.mentions(page, book[index].source) {
            book[index].used = now
            found.append(book[index])
            if found.count == 40 { break }
        }
        if !found.isEmpty { books[key] = book }
        return found
    }

    /// Adds names the model listed; a name already in the series keeps its first translation.
    func remember(_ pairs: [(source: String, target: String)], series: String, target: String) {
        guard !pairs.isEmpty else { return }
        let key = Self.key(series, target)
        var book = books[key] ?? []
        let now = Date()
        var changed = false
        for pair in pairs {
            if let index = book.firstIndex(where: { $0.source.caseInsensitiveCompare(pair.source) == .orderedSame }) {
                book[index].used = now
            } else {
                book.append(Entry(source: pair.source, target: pair.target, used: now))
                changed = true
            }
        }
        if book.count > Self.limit {
            book = Array(book.sorted { $0.used > $1.used }.prefix(Self.limit))
        }
        books[key] = book
        if changed { save() }
    }

    func clear() {
        books = [:]
        try? FileManager.default.removeItem(at: file)
    }

    // MARK: Private

    private static var defaultFile: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "YMtranslate")
            .appendingPathComponent("MangaGlossary.json")
    }

    private let file: URL
    private var books: [String: [Entry]] = [:]

    private static func key(_ series: String, _ target: String) -> String {
        "\(series)|\(target)"
    }

    /// Whether `name` occurs in `text`: as a whole word for Latin names ("Al" is not in "ALL").
    private static func mentions(_ text: String, _ name: String) -> Bool {
        let latin = name.unicodeScalars.allSatisfy { $0.isASCII }
        guard latin else { return text.range(of: name, options: [.caseInsensitive]) != nil }
        let pattern = "(?<![A-Za-z])" + NSRegularExpression.escapedPattern(for: name) + "(?![A-Za-z])"
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(books) else { return }
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? data.write(to: file, options: .atomic)
    }
}

// MARK: - MangaPagePrompt

/// Numbered requests to a language model: the bubbles to translate, the page's other bubbles as
/// context, the series' glossary, and a closing "Names:" line the reply adds to it.
enum MangaPagePrompt {
    // MARK: Internal

    static let rule = """
    The text holds numbered speech bubbles from one manga page, in reading order. Translate each bubble on its own, \
    using the others only as context. Lines under "Page:" are the page's other bubbles, for context only: do not \
    translate them. Lines under "Glossary:" give how this manga's names and terms were translated before: use those \
    translations exactly. Reply with exactly one line per numbered bubble that starts with its number and a period, \
    such as "1. ...". If a bubble has only symbols or unrecognizable text with nothing to translate, write only "-" \
    after its number (for example, "2. -"). Then add one last line that starts with "Names:" and lists the character \
    names, nicknames, places and special terms in the numbered bubbles with your translations, as \
    "source = translation" separated by ";", or "Names: -" if there are none. Write nothing else.
    """

    /// The request text: glossary and page context when there are any, then the numbered bubbles.
    static func text(bubbles: [String], page: [String], glossary: [MangaGlossary.Entry]) -> String {
        let flat = { (text: String) in
            text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }.joined(separator: " ")
        }
        var parts: [String] = []
        if !glossary.isEmpty {
            parts.append("Glossary:\n" + glossary.map { "\($0.source) = \($0.target)" }.joined(separator: "\n"))
        }
        if !page.isEmpty {
            parts.append("Page:\n" + page.map { "- " + flat($0) }.joined(separator: "\n"))
        }
        let numbered = bubbles.enumerated().map { "\($0.offset + 1). \(flat($0.element))" }.joined(separator: "\n")
        parts.append(parts.isEmpty ? numbered : "Bubbles:\n" + numbered)
        return parts.joined(separator: "\n\n")
    }

    /// The translations, in order (nil when a bubble is missing), and the names the reply listed that
    /// really occur in `sources`.
    static func reply(_ reply: String, sources: [String]) -> (lines: [String]?, names: [(
        source: String,
        target: String
    )]) {
        var names: [(source: String, target: String)] = []
        var body: [String] = []
        for raw in reply.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "*").union(.whitespaces))
            if let match = namesLine?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let list = Range(match.range(at: 1), in: line) {
                names += parse(String(line[list]), sources: sources)
            } else {
                body.append(raw)
            }
        }
        let text = body.joined(separator: "\n")
        if let lines = numberedLines(text, count: sources.count) { return (lines, names) }
        // One bubble answered without its number.
        let bare = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if sources.count == 1, !bare.isEmpty, numberedLine?.firstMatch(
            in: bare, range: NSRange(bare.startIndex..., in: bare)
        ) == nil {
            return ([bare], names)
        }
        return (nil, names)
    }

    static func numberedLines(_ reply: String, count: Int) -> [String]? {
        var lines: [Int: String] = [:]
        var current: Int?
        for raw in reply.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let range = NSRange(line.startIndex..., in: line)
            if let match = numberedLine?.firstMatch(in: line, range: range),
               let numberRange = Range(match.range(at: 1), in: line),
               let textRange = Range(match.range(at: 2), in: line),
               let number = Int(line[numberRange]) {
                current = number
                // Markdown bold around the number leaves stray asterisks.
                lines[number] = String(line[textRange])
                    .trimmingCharacters(in: CharacterSet(charactersIn: "*").union(.whitespaces))
            } else if let current {
                // A bubble whose translation wrapped onto another line.
                lines[current, default: ""] += "\n" + line
            }
        }
        guard lines.count == count, (1 ... count).allSatisfy({ !(lines[$0] ?? "").isEmpty }) else { return nil }
        return (1 ... count).compactMap { lines[$0] }
    }

    // MARK: Private

    private static let numberedLine = try? NSRegularExpression(pattern: #"^[*#\s]*(\d{1,2})[*\s]*[.)．、:：]\s*(.*)$"#)
    private static let namesLine = try? NSRegularExpression(
        pattern: #"^(?:names|名字|名称|人名)\s*[:：]\s*(.*)$"#,
        options: .caseInsensitive
    )

    /// "Nanami = 七海; Golden Wave = 黄金波": pairs whose source is in the bubbles and both sides short.
    private static func parse(_ list: String, sources: [String]) -> [(source: String, target: String)] {
        let text = sources.joined(separator: "\n")
        return list.components(separatedBy: CharacterSet(charactersIn: ";；")).compactMap { item in
            let sides = item.components(separatedBy: CharacterSet(charactersIn: "=＝→")).map {
                $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”‘’「」*").union(.whitespaces))
            }
            guard sides.count == 2, (2 ... 40).contains(sides[0].count), (1 ... 40).contains(sides[1].count),
                  sides[1] != "-", text.range(of: sides[0], options: .caseInsensitive) != nil else { return nil }
            return (sides[0], sides[1])
        }
    }
}
