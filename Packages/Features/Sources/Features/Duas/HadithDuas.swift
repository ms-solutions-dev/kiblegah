import ContentPacks
import Core
import DesignSystem
import SwiftUI

/// Duas and dhikr from the Sunnah: the matching categories of the hadith encyclopedia, with source,
/// grade and explanation. The names here are our own short ones (`dua.hadis.<number>`); the texts
/// behind them stay unchanged.
enum HadithDuas {
    /// HadeethEnc category numbers: occasions first, then what is said about dua and dhikr.
    static let occasions = [301, 465, 303, 306, 307, 308, 302, 313]
    static let teachings = [299, 300, 311, 312]
    /// „Dua ve Zikirler“ as a whole and the dhikr of the prayer.
    private static let all = [268, 465]

    static func search(_ text: String, _ contentProvider: any ContentProvider, language: String) -> [Hadith] {
        let words = TurkishText.searchForm(text).split(separator: " ")
        guard words.contains(where: { $0.count >= 2 }) else { return [] }
        var seen = Set<Int>()
        return all.flatMap { contentProvider.hadiths(category: $0, language: language) }.filter { h in
            let content = TurkishText.searchForm(h.title + " " + h.text)
            return words.allSatisfy { content.contains($0) } && seen.insert(h.identifier).inserted
        }
    }
}

struct HadithDuaSection: View {
    @Environment(\.contentProvider) private var contentProvider
    @Environment(\.theme) private var theme

    var body: some View {
        let language = translationLanguage()
        let counts = Dictionary(
            (HadithDuas.occasions + HadithDuas.teachings).map {
                ($0, contentProvider?.hadiths(category: $0, language: language).count ?? 0)
            }, uniquingKeysWith: { a, _ in a })
        let shown = { (l: [Int]) in l.filter { counts[$0, default: 0] > 0 } }
        if !shown(HadithDuas.occasions).isEmpty {
            Section {
                rows(shown(HadithDuas.occasions), counts)
            } header: {
                Text(app: "dua.hadis.baslik")
            }
            Section {
                rows(shown(HadithDuas.teachings), counts)
            } header: {
                Text(app: "dua.hadis.bilgi")
            } footer: {
                Text(app: "hadis.kaynak")
            }
        }
    }

    private func rows(_ categories: [Int], _ counts: [Int: Int]) -> some View {
        ForEach(categories, id: \.self) { k in
            let name = localized(key: "dua.hadis.\(k)")
            NavigationLink(value: Goal.hadithCategory(k, name)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name).typography(.emphasized)
                    Text(app: "hadis.ara.sonuc \(counts[k, default: 0])").typography(.footnote)
                        .foregroundStyle(theme.colors.text2)
                }
            }
            .padRowSelection(.hadithCategory(k, name))
        }
    }
}
