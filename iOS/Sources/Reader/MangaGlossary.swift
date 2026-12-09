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
            } else if book.contains(where: { $0.target == pair.target }) {
                // Two names, one translation ("Kaori = 菜菜美" beside "Nanami = 菜菜美"): the model mixed
                // them up; the first stays.
                continue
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
    after its number (for example, "2. -"). Write nothing else.
    """

    /// Asked of the first request of each page only, which shows the whole page: the list costs a reply
    /// as long again.
    static let namesRule = """
    After the numbered lines, add one last line that starts with "Names:" and lists the character names, \
    nicknames, places, organizations and named skills or items on this page (in the numbered bubbles and under \
    "Page:") with your translations, as "source = translation" separated by ";", or "Names: -" if there are none. \
    Only proper names: no ordinary words, phrases or sentences.
    """

    /// The request text: glossary and page context when there are any, then the numbered bubbles.
    /// The page's bubbles around `own` (by reading order), three on each side: the whole page cost a
    /// reply half as long again.
    static func around(_ own: Set<Int>, in page: [Int: String]) -> [String] {
        let others = page.keys.filter { !own.contains($0) }.sorted()
        let before = others.filter { $0 < (own.min() ?? 0) }.suffix(3)
        let after = others.filter { $0 > (own.max() ?? 0) }.prefix(3)
        return (before + after).compactMap { page[$0] }
    }

    /// What a request for the bubbles `own` shows of their page: the first request of a page shows all
    /// of it and lists its names (not one of a word or two, which shows none of it); the rest show the
    /// bubbles around theirs.
    /// `page`: the page's number, recorded in `asked` once a request lists its names; `complete`:
    /// whether all of the page is read (names are asked of the whole page only).
    static func context(
        for own: Set<Int>, bubbles: [String], in texts: [Int: String], page: Int, complete: Bool,
        asked: inout Set<Int>
    )
        -> (page: [String], asksNames: Bool) {
        let whole = texts.filter { !own.contains($0.key) }.sorted { $0.key < $1.key }.map(\.value)
        guard complete, !asked.contains(page), shows(whole, to: bubbles) else { return (around(own, in: texts), false) }
        asked.insert(page)
        return (whole, true)
    }

    /// Whether the three bubbles after `index` on its page (`pages`: each bubble's page) are read, so
    /// a request for it can show them.
    static func read(after index: Int, of pages: [Int], _ read: Set<Int>) -> Bool {
        (index + 1 ... index + 3).allSatisfy { $0 >= pages.count || pages[$0] != pages[index] || read.contains($0) }
    }

    /// Whether a request for these bubbles shows their page (or they are the whole page).
    static func shows(_ page: [String], to bubbles: [String]) -> Bool {
        page.isEmpty || !context(page, for: bubbles).isEmpty
    }

    /// Page context for these bubbles: none for a word or two ("Nanami" on a chat screen), which the
    /// model would rather answer with a line of the context than translate on its own.
    static func context(_ page: [String], for bubbles: [String]) -> [String] {
        let words = bubbles.joined(separator: " ").split { $0.isWhitespace }.count
        return words <= 2 ? [] : page
    }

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
    /// `names`: the text a listed name must occur in (the page the request showed).
    static func reply(_ reply: String, sources: [String], names known: [String]? = nil) -> (lines: [String]?, names: [(
        source: String,
        target: String
    )]) {
        var names: [(source: String, target: String)] = []
        var body: [String] = []
        for raw in reply.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "*").union(.whitespaces))
            if let match = namesLine?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let list = Range(match.range(at: 1), in: line) {
                names += parse(String(line[list]), sources: known ?? sources)
            } else {
                body.append(raw)
            }
        }
        let text = body.joined(separator: "\n")
        if let lines = numberedLines(text, count: sources.count) { return (lines, names) }
        // One bubble answered without its number.
        // (Not a reply that numbered other lines: the model translated the page's context as well.)
        let bare = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let numbered = bare.components(separatedBy: .newlines).contains { line in
            numberedLine?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
        }
        if sources.count == 1, !bare.isEmpty, !numbered {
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
        let pairs: [(source: String, target: String)] = list.components(separatedBy: CharacterSet(charactersIn: ";；"))
            .compactMap { item in
                let sides = item.components(separatedBy: CharacterSet(charactersIn: "=＝→")).map {
                    $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”‘’「」*").union(.whitespaces))
                }
                guard sides.count == 2, isName(sides[0]), (1 ... 40).contains(sides[1].count), sides[1] != "-",
                      sides[1].caseInsensitiveCompare(sides[0]) != .orderedSame,
                      text.range(of: sides[0], options: .caseInsensitive) != nil else { return nil }
                return (sides[0], sides[1])
            }
        // Two names given one translation in the same reply: the model mixed them up.
        return pairs.filter { pair in
            !pairs
                .contains { $0.target == pair.target && $0.source.caseInsensitiveCompare(pair.source) != .orderedSame }
        }
    }

    /// A name or term as lettering spells it: letters (a capital among Latin ones), spaces, "-", "'" and
    /// ".", up to 40 characters; not a scrap of misread text ("ori", "S★").
    private static func isName(_ text: String) -> Bool {
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard (2 ... 40).contains(text.count), letters.count >= 2, text.split(separator: " ").count <= 4,
              text.unicodeScalars
                  .allSatisfy({ CharacterSet.letters.contains($0) || " -'.’".unicodeScalars.contains($0) })
        else { return false }
        let latin = letters.filter(\.isASCII)
        return latin.isEmpty || latin.count >= 3 && latin.contains { CharacterSet.uppercaseLetters.contains($0) }
    }
}
