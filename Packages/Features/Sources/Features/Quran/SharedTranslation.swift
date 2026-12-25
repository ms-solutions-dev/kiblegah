import ContentPacks
import Core
import DesignSystem
import SwiftUI

/// „20–21. ayetlerin ortak meali“: some translations render neighbouring verses in one sentence.
///
/// Such a text never stands at a single verse without this line; otherwise it looks as if two verses had
/// the same meaning.
func sharedTranslationLabel(_ r: ClosedRange<Int>) -> String {
    localized("kuran.meal.ortak \(r.lowerBound) \(r.upperBound)")
}

/// Source line of a translation: its title, and the range if it covers more than the verse shown.
func translationSource(_ title: String, _ shared: ClosedRange<Int>?) -> String {
    ([title] + (shared.map { [sharedTranslationLabel($0)] } ?? [])).filter { !$0.isEmpty }
        .joined(separator: " · ")
}

/// „27:20“ or „27:20–21“ for a text that belongs to several verses.
func verseReference(_ surah: Int, _ verse: Int, _ shared: ClosedRange<Int>?) -> String {
    shared.map { "\(surah):\($0.lowerBound)–\($0.upperBound)" } ?? "\(surah):\(verse)"
}

/// The verses of a list with their translation, those translated together only once.
func sharedOnce(
    _ verses: [Verse], _ contentProvider: any ContentProvider, pack: String
) -> [(verse: Verse, translation: TranslationText?)] {
    var last: (surah: Int, range: ClosedRange<Int>)?
    return verses.compactMap { v in
        let m = contentProvider.translation(v.key, pack: pack)
        if let last, let r = m?.shared, last.surah == v.surah, last.range == r { return nil }
        last = m?.shared.map { (v.surah, $0) }
        return (v, m)
    }
}

/// The range as a small line above the text; nothing for a translation of one verse.
struct SharedTranslationNote: View {
    @Environment(\.theme) private var theme
    let shared: ClosedRange<Int>?

    var body: some View {
        if let shared {
            Label {
                Text(verbatim: sharedTranslationLabel(shared))
            } icon: {
                Image(systemName: "link").accessibilityHidden(true)
            }
            .labelIconToTitleSpacing(5)
            .typography(.footnote).foregroundStyle(theme.colors.label)
        }
    }
}

/// A translation inside a list of consecutive verses: a joint text stands at the first verse of its range,
/// the others point there and unfold it on request.
struct ListedTranslation<Content: View>: View {
    @Environment(\.theme) private var theme
    let verse: Int
    let shared: ClosedRange<Int>?
    @ViewBuilder let content: Content
    @State private var unfolded = false

    var body: some View {
        if let shared, verse != shared.lowerBound {
            Button {
                unfolded.toggle()
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(
                        app:
                            "kuran.meal.ortak.bak \(shared.lowerBound) \(shared.lowerBound) \(shared.upperBound)"
                    )
                    .multilineTextAlignment(.leading)
                    Image(systemName: unfolded ? "chevron.up" : "chevron.down").accessibilityHidden(true)
                }
                .typography(.secondary).foregroundStyle(theme.colors.text2)
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(localized(unfolded ? "kuran.meal.acik" : "kuran.meal.kapali"))
            if unfolded { content }
        } else {
            SharedTranslationNote(shared: shared)
            content
        }
    }
}
