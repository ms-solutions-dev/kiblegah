import Core
import Foundation
import Testing

@testable import ContentPacks

/// No verse may silently carry the text of another (Neml 27:20–21, 25.12.2026).
@Suite struct SharedTranslationTests {
    var contentProvider: PackRegistry { ContentProviderTests.contentProvider }

    /// In every translation: the same text at two neighbours is marked as one joint translation, and a
    /// marked range really has one text.
    @Test func equalNeighboursAreAlwaysMarked() {
        for pack in contentProvider.translations() {
            for s in contentProvider.surahs() {
                var last: TranslationText?
                for n in 1...s.verseCount {
                    let m = contentProvider.translation(.verse(surah: s.number, verse: n), pack: pack.id)
                    #expect(m?.rawText.isEmpty == false, "\(pack.id) \(s.number):\(n)")
                    if let last, let m {
                        let same = last.rawText == m.rawText
                        #expect(
                            same == (m.shared != nil && m.shared == last.shared),
                            "\(pack.id) \(s.number):\(n)")
                    }
                    if let r = m?.shared { #expect(r.contains(n) && r.count > 1) }
                    last = m
                }
            }
        }
    }

    @Test func namlNamesBothVerses() throws {
        guard contentProvider.translations().contains(where: { $0.id == "meal-tr-diyanet" }) else { return }
        for n in 20...21 {
            let m = try #require(
                contentProvider.translation(.verse(surah: 27, verse: n), pack: "meal-tr-diyanet"))
            #expect(m.shared == 20...21)
        }
        #expect(
            contentProvider.translation(.verse(surah: 27, verse: 20), pack: "meal-tr-ozek")?.shared == nil)
    }

    @Test func searchShowsAJointTextOnce() {
        let hits = contentProvider.search("hüdhüd", preferred: ["meal-tr-diyanet"], limit: 60)
            .filter { $0.pack == "meal-tr-diyanet" && $0.kind == .translation }
        #expect(Set(hits.map(\.text)).count == hits.count)
        let meaning = contentProvider.searchMeaning("sabır ve namaz", pack: "meal-tr-diyanet", limit: 12)
        #expect(Set(meaning.map(\.text)).count == meaning.count)
    }

    @Test func joinedRangeNamesItsReach() throws {
        guard contentProvider.translations().contains(where: { $0.id == "meal-tr-diyanet" }) else { return }
        let all = try #require(
            contentProvider.joinedTranslation(surah: 27, verses: 20...21, pack: "meal-tr-diyanet"))
        #expect(all.reach == nil)
        #expect(
            all.text
                == contentProvider.translation(.verse(surah: 27, verse: 20), pack: "meal-tr-diyanet")?.text)
        let half = try #require(
            contentProvider.joinedTranslation(surah: 27, verses: 21...21, pack: "meal-tr-diyanet"))
        #expect(half.reach == 20...21)
        let single = try #require(
            contentProvider.joinedTranslation(surah: 27, verses: 20...21, pack: "meal-tr-ozek"))
        #expect(single.reach == nil && single.text.contains("Hüdhüd"))
    }

    /// „Which surah?“ needs one right answer in every default translation.
    @Test func quizVersesReadDifferentlyInEverySurah() {
        let topics = QuizTests.pool.topics(.translationSurah).compactMap { ContentKey(text: $0.key) }
        #expect(topics.count > 1000)
        for pack in ["meal-tr-diyanet", "meal-tr-ozek", "meal-de-bubenheim", "meal-en-saheeh"] {
            var surahs: [String: Set<Int>] = [:]
            for s in contentProvider.surahs() {
                for n in 1...s.verseCount {
                    guard let m = contentProvider.translation(.verse(surah: s.number, verse: n), pack: pack)
                    else { continue }
                    surahs[m.text, default: []].insert(s.number)
                }
            }
            for key in topics {
                guard let m = contentProvider.translation(key, pack: pack) else { continue }
                #expect(surahs[m.text]?.count == 1, "\(pack) \(key.text)")
            }
        }
    }
}
