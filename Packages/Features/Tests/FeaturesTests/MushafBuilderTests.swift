import ContentPacks
import Core
import Foundation
import Testing

@testable import Features

/// Every word of the Mushaf must open and highlight its own verse.
@Suite struct MushafBuilderTests {
    var contentProvider: PackRegistry { SharedTranslationScreenTests.contentProvider }

    static let layouts = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "tools/mushaf")

    private func layout(_ page: Int, _ rows: [(Int, String, String)]) -> MushafPageLayout {
        MushafPageLayout(
            page: page, rows: rows.map { .init(number: $0.0, first: $0.1, end: $0.2, words: nil) })
    }

    /// QPC writes „إِلْ يَاسِينَ“ as one word, Tanzil as two.
    @Test func ilyasinIsTwoWords() {
        #expect(MushafBuilder.tanzil(37, 130, 1) == 1...1)
        #expect(MushafBuilder.tanzil(37, 130, 2) == 2...3)
        #expect(MushafBuilder.tanzil(37, 130, 3) == 4...4)
        #expect(MushafBuilder.tanzil(37, 129, 3) == 3...3)
    }

    /// Gaps before a new surah become its header and basmala; At-Tawba has none.
    @Test func gapsBecomeHeaders() {
        let tawba = MushafBuilder.rows(layout(187, [(2, "9:1:1", "9:1:8")]), contentProvider)
        #expect(tawba.count == 2)
        guard case .surahTitle(1, 9)? = tawba.first else { return #expect(Bool(false), "no header") }
        let nas = MushafBuilder.rows(layout(604, [(13, "114:1:1", "114:2:2")]), contentProvider)
        guard nas.count == 3, case .surahTitle(11, 114) = nas[0], case .basmala(12) = nas[1] else {
            return #expect(Bool(false), "header and basmala expected")
        }
    }

    /// A line across a surah boundary keeps the words of both.
    @Test func lineAcrossVerses() {
        let rows = MushafBuilder.rows(layout(604, [(1, "112:1:3", "112:2:1")]), contentProvider)
        guard case .words(_, let words)? = rows.first else { return #expect(Bool(false), "no words") }
        #expect(words.map(\.key.text) == ["w:112:1:3", "w:112:1:4", "w:112:2:1"])
    }

    /// All 604 pages of an edition: each of the 77,430 words exactly once and in order, and every glyph
    /// points to a word that exists. The layouts are not in Git, so only where they lie.
    @Test(arguments: ["v1", "v2", "v4"])
    func wholeMushafCoversEveryWordOnce(edition: String) throws {
        let file = Self.layouts.appending(path: "\(edition)/mushaf/\(edition)/duzen.json")
        guard let data = try? Data(contentsOf: file) else { return }
        let pages = try JSONDecoder().decode([MushafPageLayout].self, from: data).sorted { $0.page < $1.page }
        #expect(pages.count == 604)
        var shown: [ContentKey] = []
        var marked: [ContentKey: Int] = [:]
        for page in pages {
            for row in MushafBuilder.rows(page, contentProvider) {
                if case .words(_, let words) = row { shown += words.map(\.key) }
            }
            for row in MushafBuilder.rows(page, contentProvider, withGlyphs: true) {
                guard case .glyphs(_, let glyphs) = row else { continue }
                for g in glyphs where !g.end {
                    for w in MushafBuilder.tanzil(g.surah, g.verse, g.word) {
                        marked[.word(surah: g.surah, verse: g.verse, index: w), default: 0] += 1
                    }
                }
            }
        }
        let all = contentProvider.surahs().flatMap { contentProvider.words(.surah($0.number)) }.map(\.key)
        #expect(all.count == 77_430)
        #expect(shown == all, "words by line")
        let missing = all.filter { marked[$0] == nil }
        let foreign = Set(marked.keys).subtracting(all)
        #expect(missing.isEmpty, "\(missing.prefix(5).map(\.text))")
        #expect(foreign.isEmpty, "\(foreign.prefix(5).map(\.text))")
        // Only the words that this edition splits have two glyphs.
        let twice = Set(marked.filter { $0.value > 1 }.keys.map(\.text))
        #expect(twice == ["w:2:181:3", "w:8:6:4", "w:13:37:8"])
    }
}
