import ContentPacks
import Core
import Foundation
import PrayerTimes
import Testing

@testable import Features

/// Texts that a translation gives for several verses together, as the screens show them.
@Suite struct SharedTranslationScreenTests {
    static let contentProvider: PackRegistry = {
        let url = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "App/Resources/Paketler")
        return try! PackRegistry(folders: [url])
    }()

    var contentProvider: PackRegistry { Self.contentProvider }

    @Test func references() {
        #expect(verseReference(27, 21, nil) == "27:21")
        #expect(verseReference(27, 21, 20...21) == "27:20–21")
    }

    /// The Arabic of the daily verse always covers exactly what the translation covers – for all days and
    /// every translation.
    @Test func dailyVerseIsNeverHalf() throws {
        let start = Date(timeIntervalSince1970: 1_798_156_800)
        for pack in contentProvider.translations() {
            for i in 0..<VerseOfTheDay.list.count {
                let day = Day(start.addingTimeInterval(Double(i) * 86400), timeZoneIdentifier: .gmt)
                let v = try #require(VerseOfTheDay(day, contentProvider, pack: pack))
                let m = try #require(contentProvider.translation(VerseOfTheDay.key(day), pack: pack.id))
                #expect(v.translation.contains(m.text))
                let numbers = v.numbers.split(separator: "–").compactMap { Int($0) }
                let shown = try #require(numbers.first)...(try #require(numbers.last))
                #expect(
                    m.shared.map { shown.contains($0.lowerBound) && shown.contains($0.upperBound) } ?? true)
                for n in shown {
                    let text = try #require(contentProvider.verse(.verse(surah: v.surah, verse: n))).text
                    #expect(v.arabic.contains(text))
                }
            }
        }
    }

    @Test func pageListShowsAJointTextOnce() {
        let verses = contentProvider.verses(.surah(27))
        let list = sharedOnce(verses, contentProvider, pack: "meal-tr-diyanet")
        let texts = list.compactMap { $0.translation?.text }
        #expect(texts.count < verses.count && zip(texts, texts.dropFirst()).allSatisfy { $0 != $1 })
        #expect(sharedOnce(verses, contentProvider, pack: "meal-tr-ozek").count == verses.count)
    }
}
