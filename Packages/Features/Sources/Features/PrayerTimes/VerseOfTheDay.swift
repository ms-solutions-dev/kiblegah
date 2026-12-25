import ContentPacks
import Core
import DesignSystem
import PrayerTimes
import SwiftUI
import UserData

extension EnvironmentValues {
    /// The content interface; the app sets it at launch.
    @Entry public var contentProvider: (any ContentProvider)? = nil
}

/// The content language follows the app language (Ayarlar → Dil, otherwise iPhone).
public func translationLanguage() -> String { AppLanguage.code }

/// For German there is neither transliteration nor tafsir. Without its own choice the app takes Turkish
/// if it is among the device languages (German Turks), otherwise English.
func fallbackLanguage(_ selection: String) -> String {
    if !selection.isEmpty { return selection }
    let language = translationLanguage()
    if language != "de" { return language == "tr" ? "tr" : "en" }
    return Locale.preferredLanguages.contains { $0.hasPrefix("tr") } ? "tr" : "en"
}

@MainActor func transliterationLanguage(_ a: AppSettings) -> String {
    fallbackLanguage(a.transliterationLanguage)
}

@MainActor func tafsirLanguage(_ a: AppSettings) -> String {
    translationLanguage() == "de" ? fallbackLanguage(a.tafsirLanguage) : translationLanguage()
}

/// Günün ayeti: a short, encouraging verse per day from a fixed list.
///
/// The list contains only keys; the text comes unchanged from the translation bundles.
/// Short verses were chosen that cannot be misunderstood without context.
struct VerseOfTheDay {
    let key: ContentKey
    let surah: Int
    /// First verse; the link and the favourites point here.
    let verse: Int
    let surahName: String
    /// „45“, or „45–46“ when the translation renders both together.
    let numbers: String
    /// The Arabic of exactly the verses the translation covers.
    let arabic: String
    let translation: String
    let pack: String

    var title: String { "\(surahName) \(numbers)" }
    var heading: String { localized("gunun_ayeti \(surahName) \(numbers)") }
    var source: String { "\(surahName) \(surah):\(numbers)" + (pack.isEmpty ? "" : " · \(pack)") }

    /// The verse of a day with the chosen translation. If that translation joins it with its neighbour
    /// (Diyanet 2:45–46), both verses stand there in Arabic too – never half a text under one number.
    init?(_ day: Day, _ contentProvider: any ContentProvider, pack: PackManifest?) {
        let a = Self.key(day)
        guard case .verse(let s, let n) = a, let su = contentProvider.surah(s) else { return nil }
        // A verse that ends mid-sentence comes with the next one (Bubenheim 2:45 stops at a comma).
        let asked = n...(Self.withNext.contains(a) ? n + 1 : n)
        let m = pack.flatMap { contentProvider.joinedTranslation(surah: s, verses: asked, pack: $0.id) }
        let range = m?.reach ?? asked
        let verses = contentProvider.verses(
            .verseRange(surah: s, first: range.lowerBound, end: range.upperBound))
        guard !verses.isEmpty else { return nil }
        key = .verse(surah: s, verse: range.lowerBound)
        surah = s
        verse = range.lowerBound
        surahName = su.name(language: translationLanguage())
        numbers = range.count > 1 ? "\(range.lowerBound)–\(range.upperBound)" : "\(n)"
        arabic =
            verses.count == 1
            ? verses[0].text : verses.map { "\($0.text) \(verseEnd($0.verse))" }.joined(separator: " ")
        translation = m?.text ?? ""
        self.pack = pack?.title ?? ""
    }

    nonisolated static let list: [ContentKey] = [
        .verse(surah: 94, verse: 5), .verse(surah: 94, verse: 6), .verse(surah: 13, verse: 28),
        .verse(surah: 2, verse: 152),
        .verse(surah: 39, verse: 53), .verse(surah: 2, verse: 186), .verse(surah: 3, verse: 139),
        .verse(surah: 2, verse: 153),
        .verse(surah: 49, verse: 13), .verse(surah: 17, verse: 23), .verse(surah: 3, verse: 159),
        .verse(surah: 93, verse: 5),
        .verse(surah: 2, verse: 45), .verse(surah: 16, verse: 97), .verse(surah: 33, verse: 41),
        .verse(surah: 2, verse: 286),
    ]

    private static let withNext: Set<ContentKey> = [.verse(surah: 2, verse: 45)]

    nonisolated static func key(_ g: Day) -> ContentKey {
        let dayNumber = Int(g.start(.gmt).timeIntervalSince1970 / 86400)
        return list[dayNumber % list.count]
    }
}

extension Surah {
    /// Surah name in the language of the UI package: Turkish according to Diyanet, otherwise the transliteration;
    /// German without the English long vowels („Al-Faatiha“ → „Al-Fatiha“).
    public func name(language: String) -> String {
        switch language {
        case "tr": nameTurkish
        case "de":
            nameLatin.replacingOccurrences(of: "aa", with: "a").replacingOccurrences(of: "ee", with: "i")
                .replacingOccurrences(of: "oo", with: "u")
        default: nameLatin
        }
    }
}
